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
/// Actor-isolated: `ChatSession` and `ModelContainer` are not freely Sendable, so all use stays
/// inside the actor. `stream` bridges to an `AsyncThrowingStream` via an internal Task.
public actor MLXTextEngine: TextEngine {
    private let container: ModelContainer
    private let session: ChatSession
    public nonisolated let contextWindow: Int

    /// Load a model by its `LLMRegistry` configuration via the default HF downloader.
    public init(configuration: ModelConfiguration, contextWindow: Int = 8192) async throws {
        let container = try await #huggingFaceLoadModelContainer(configuration: configuration)
        self.container = container
        self.session = ChatSession(container)
        self.contextWindow = contextWindow
    }

    /// Load from a catalog entry (callers/tests use this — no MLX types leak out of LLMKit).
    public init(entry: ModelEntry, contextWindow: Int = 8192) async throws {
        let config = ModelConfiguration(id: entry.hfRepo, revision: entry.revision)
        try await self.init(configuration: config, contextWindow: contextWindow)
    }

    public nonisolated func stream(_ prompt: Prompt) -> AsyncThrowingStream<String, Error> {
        let text: String
        if let system = prompt.system, !system.isEmpty {
            text = system + "\n\n" + prompt.user
        } else {
            text = prompt.user
        }
        return AsyncThrowingStream { continuation in
            let task = Task { [weak self] in
                guard let self else { continuation.finish(); return }
                do {
                    try await self.run(text: text, into: continuation)
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: TextEngineError.generationFailed(reason: "\(error)"))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Actor-isolated generation loop — keeps the non-Sendable `session` inside the actor.
    private func run(text: String, into continuation: AsyncThrowingStream<String, Error>.Continuation) async throws {
        for try await chunk in session.streamResponse(to: text) {
            continuation.yield(chunk)
        }
    }

    public func countTokens(_ text: String) async -> Int {
        await container.encode(text).count
    }
}
