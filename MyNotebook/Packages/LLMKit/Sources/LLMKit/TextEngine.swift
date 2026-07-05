import Foundation

/// A generation prompt: optional system instructions + the user text. Kept minimal; the RAG
/// system prompt + source block are assembled by callers (Phase 6) and passed as `system`.
public struct Prompt: Sendable {
    public var system: String?
    public var user: String
    public init(system: String? = nil, user: String) {
        self.system = system
        self.user = user
    }
}

/// Typed errors surfaced by the engine layer (mapped to VN messages in the app).
public enum TextEngineError: Error, Sendable {
    case modelNotLoaded
    case backendUnavailable(reason: String)
    case generationFailed(reason: String)
    case exceededContextWindow
    case structuredParseFailed(reason: String)
}

/// The engine facade. Callers (IngestKit, RetrievalKit, ArtifactKit, chat) never import MLX or
/// FoundationModels directly — they depend only on this protocol. Spike A verdict: two concrete
/// backends — `MLXTextEngine` (primary, mlx-swift-lm) and `AppleFMTextEngine` (optional,
/// SystemLanguageModel).
public protocol TextEngine: Sendable {
    /// Stream a text response token-by-token.
    func stream(_ prompt: Prompt) -> AsyncThrowingStream<String, Error>

    /// Full (non-streamed) response.
    func complete(_ prompt: Prompt) async throws -> String

    /// Token count for budgeting, from the model tokenizer (MLX) — FM has no such API, so the
    /// Apple backend approximates. Async because the MLX tokenizer lives behind actor isolation.
    func countTokens(_ text: String) async -> Int

    /// The model's context window in tokens (for the TokenBudgeter).
    var contextWindow: Int { get }
}

public extension TextEngine {
    /// Default full-completion built on top of streaming.
    func complete(_ prompt: Prompt) async throws -> String {
        var out = ""
        for try await chunk in stream(prompt) { out += chunk }
        return out
    }
}
