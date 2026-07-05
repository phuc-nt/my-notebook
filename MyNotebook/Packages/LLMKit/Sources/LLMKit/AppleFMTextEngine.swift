import Foundation
import FoundationModels

/// Optional zero-download backend (Spike A verified working on this M4): Apple's on-device
/// `SystemLanguageModel` via `LanguageModelSession`. Available only on Apple-Intelligence-eligible
/// hardware; callers check `AppleFMTextEngine.isAvailable` before constructing. `@Generable`
/// structured generation works here (unlike the MLX backend, which uses strict-JSON+repair).
public struct AppleFMTextEngine: TextEngine {
    // Apple's system model context is fixed by the OS; expose a conservative budget.
    public let contextWindow: Int

    public init(contextWindow: Int = 4096) throws {
        guard Self.isAvailable else {
            throw TextEngineError.backendUnavailable(reason: "Apple Intelligence không khả dụng trên thiết bị này.")
        }
        self.contextWindow = contextWindow
    }

    public static var isAvailable: Bool {
        if case .available = SystemLanguageModel.default.availability { return true }
        return false
    }

    public func stream(_ prompt: Prompt) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let session = LanguageModelSession(
                        model: .default,
                        instructions: prompt.system.map { Instructions($0) }
                    )
                    // FM streams cumulative snapshots; emit deltas. Only slice when the new
                    // snapshot is a strict prefix-extension of the previous one; if the model
                    // revised earlier text (prefix no longer matches, or snapshot shrank), the
                    // append offset is invalid — re-emit the full snapshot instead of corrupting.
                    var previous = ""
                    for try await snapshot in session.streamResponse(to: prompt.user) {
                        let full = snapshot.content
                        if full.hasPrefix(previous), full.count >= previous.count {
                            let delta = String(full.dropFirst(previous.count))
                            if !delta.isEmpty { continuation.yield(delta) }
                        } else {
                            // Revision or shrink: yield the corrected full text so the consumer
                            // can reconcile (callers accumulate; the last full snapshot wins).
                            continuation.yield(full)
                        }
                        previous = full
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: TextEngineError.generationFailed(reason: "\(error)"))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// FM exposes no token-count API (Spike C). Approximate for budgeting (~4 chars/token).
    public func countTokens(_ text: String) async -> Int {
        max(1, Int((Double(text.count) / 4.0).rounded(.up)))
    }
}
