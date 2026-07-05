import Foundation

/// Produces dense embeddings. The concrete MLX-backed implementation lives in LLMKit (which owns
/// the MLX dependency); RetrievalKit depends only on this protocol so its logic stays testable
/// without the Metal/app-target constraint. Every provider reports a stable `embedderID` + `dims`
/// so vectors can be tagged and mixed-embedder vectors excluded from search.
public protocol EmbeddingProvider: Sendable {
    var embedderID: String { get }
    var dims: Int { get }
    func embed(_ texts: [String]) async throws -> [[Float]]
}

public extension EmbeddingProvider {
    func embed(_ text: String) async throws -> [Float] {
        try await embed([text]).first ?? []
    }
}
