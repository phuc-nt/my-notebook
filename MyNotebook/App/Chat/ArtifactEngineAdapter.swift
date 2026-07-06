import Foundation
import ArtifactKit
import LLMKit

/// Adapts a `TextEngine` to ArtifactKit's `ArtifactLLM`, so the app can drive artifact generation
/// with the same MLX/Apple backend used for chat. Keeps ArtifactKit MLX-free.
public struct EngineArtifactLLM: ArtifactLLM {
    private let engine: any TextEngine
    public init(engine: any TextEngine) { self.engine = engine }

    public var contextWindow: Int { engine.contextWindow }

    public func complete(system: String, user: String) async throws -> String {
        try await engine.complete(Prompt(system: system, user: user))
    }

    public func countTokens(_ text: String) async -> Int {
        await engine.countTokens(text)
    }
}
