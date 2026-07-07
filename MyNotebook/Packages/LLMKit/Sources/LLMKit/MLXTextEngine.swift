import Foundation
import MLXLLM
import MLXLMCommon
import MLXHuggingFace
import HuggingFace
import Tokenizers  // required: #huggingFaceLoadModelContainer macro expands to Tokenizers refs

/// Primary backend (Spike A verdict): raw mlx-swift-lm `ChatSession`. Loads a model container,
/// streams responses, counts tokens via the model tokenizer. MLX Metal shaders only build under
/// xcodebuild, so this runs from the app target — not `swift build`.
///
/// Actor-isolated: `ModelContainer` is not freely Sendable, so it stays inside the actor. Each
/// `stream` call creates a FRESH `ChatSession` (statelessness): a `ChatSession` accumulates a KV
/// cache across turns, so sharing one across unrelated one-shot callers (ingest, retrieval,
/// artifacts) would leak context between them and monotonically fill the window. One-shot is the
/// correct default here; a dedicated multi-turn chat path (Phase 6) manages its own session.
public actor MLXTextEngine: TextEngine {
    private let container: ModelContainer
    public nonisolated let contextWindow: Int

    /// Load a model by its `LLMRegistry` configuration via the default HF downloader.
    /// `onProgress` receives 0...1 download progress (first run only; cached loads jump to 1).
    public init(configuration: ModelConfiguration, contextWindow: Int = 8192,
                onProgress: (@Sendable (Double) -> Void)? = nil) async throws {
        let container: ModelContainer
        if let onProgress {
            container = try await #huggingFaceLoadModelContainer(configuration: configuration) { progress in
                onProgress(progress.fractionCompleted)
            }
        } else {
            container = try await #huggingFaceLoadModelContainer(configuration: configuration)
        }
        self.container = container
        self.contextWindow = contextWindow
    }

    /// Load from a catalog entry (callers/tests use this — no MLX types leak out of LLMKit).
    public init(entry: ModelEntry, contextWindow: Int = 8192,
                onProgress: (@Sendable (Double) -> Void)? = nil) async throws {
        let config = ModelConfiguration(id: entry.hfRepo, revision: entry.revision)
        try await self.init(configuration: config, contextWindow: contextWindow, onProgress: onProgress)
    }

    /// Whether a model's weights are already in the local hub cache (so loading needs NO network).
    /// swift-transformers stores snapshots under Documents/huggingface/models/<repo>. Used for
    /// launch autoload — only auto-load an already-downloaded model, never trigger a silent fetch.
    public static func isCached(_ entry: ModelEntry) -> Bool {
        guard let docs = try? FileManager.default.url(for: .documentDirectory, in: .userDomainMask,
                                                      appropriateFor: nil, create: false) else { return false }
        // swift-transformers stores snapshots at Documents/huggingface/<type>/<repo.id>. Check the
        // usual "models/" location, and a couple of fallbacks in case the type segment differs.
        let candidates = [
            docs.appendingPathComponent("huggingface/models/\(entry.hfRepo)", isDirectory: true),
            docs.appendingPathComponent("huggingface/\(entry.hfRepo)", isDirectory: true),
        ]
        for dir in candidates where hasWeights(at: dir) { return true }
        return false
    }

    private static func hasWeights(at dir: URL) -> Bool {
        // A real snapshot has safetensors + config; an empty/half dir must not count.
        guard let en = FileManager.default.enumerator(atPath: dir.path) else { return false }
        var hasConfig = false, hasWeights = false
        for case let f as String in en {
            if f.hasSuffix(".safetensors") { hasWeights = true }
            if f.hasSuffix("config.json") { hasConfig = true }
            if hasConfig && hasWeights { return true }
        }
        return hasConfig && hasWeights
    }

    public nonisolated func stream(_ prompt: Prompt) -> AsyncThrowingStream<String, Error> {
        let text: String
        if let system = prompt.system, !system.isEmpty {
            text = system + "\n\n" + prompt.user
        } else {
            text = prompt.user
        }
        return AsyncThrowingStream { continuation in
            // Retain the actor for the generation's duration: a stream that outlives its only
            // owner should still finish, not silently drop when the engine is deallocated. The
            // loaded model is app-lifetime; a strong capture here avoids a silent-empty result.
            let task = Task {
                do {
                    try await self.run(text: text, into: continuation)
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: TextEngineError.generationFailed(reason: "\(error)"))
                }
            }
            // Cooperative cancellation: draining stops → onTermination → task.cancel() → the
            // `for try await` below observes cancellation between chunks and stops generation.
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Actor-isolated generation loop. Fresh session per call = stateless one-shot generation.
    private func run(text: String, into continuation: AsyncThrowingStream<String, Error>.Continuation) async throws {
        let session = ChatSession(container)
        for try await chunk in session.streamResponse(to: text) {
            try Task.checkCancellation()
            continuation.yield(chunk)
        }
    }

    public func countTokens(_ text: String) async -> Int {
        await container.encode(text).count
    }
}
