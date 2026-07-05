import Foundation
import MLX
import MLXLMCommon
import MLXEmbedders
import MLXHuggingFace
import HuggingFace
import Tokenizers

/// Concrete `EmbeddingProvider` (the protocol lives in RetrievalKit) backed by MLXEmbedders.
/// Lives in LLMKit because it owns the MLX dependency; RetrievalKit stays MLX-free. Follows the
/// documented MLXEmbedders flow: batch-tokenize → pad + attention mask → forward → pool →
/// normalized Float vectors. MLX Metal runs only from the app target (Spike A).
///
/// Conforms structurally to RetrievalKit's `EmbeddingProvider` without importing it — the app
/// layer adapts this to that protocol (keeps the two packages decoupled). Exposed API mirrors it.
public actor MLXEmbeddingProvider {
    private let container: EmbedderModelContainer
    public nonisolated let embedderID: String
    public nonisolated let dims: Int

    /// Load an embedder by catalog entry. `dims` is recorded so retrieval can tag vectors and
    /// exclude mismatched ones; pass the known dimensionality for the model.
    public init(container: EmbedderModelContainer, embedderID: String, dims: Int) {
        self.container = container
        self.embedderID = embedderID
        self.dims = dims
    }

    /// Convenience loader via the default HF downloader + tokenizer loader (no embedder-specific
    /// load macro exists, so wire the factory with the default hub components explicitly).
    public static func load(configuration: ModelConfiguration, embedderID: String, dims: Int) async throws -> MLXEmbeddingProvider {
        let container = try await EmbedderModelFactory.shared.loadContainer(
            from: #hubDownloader(),
            using: #huggingFaceTokenizerLoader(),
            configuration: configuration
        )
        return MLXEmbeddingProvider(container: container, embedderID: embedderID, dims: dims)
    }

    /// The MVP default Vietnamese-capable embedder (multilingual-e5-small, 384-dim). Callers use
    /// this so they never import MLXEmbedders directly. Spike B may swap the winner here.
    public static func loadDefaultVietnamese() async throws -> MLXEmbeddingProvider {
        try await load(configuration: EmbedderRegistry.multilingual_e5_small,
                       embedderID: "multilingual-e5-small", dims: 384)
    }

    /// Embed a batch of texts → one normalized vector each (mean/CLS pool per the model's config).
    public func embed(_ texts: [String]) async throws -> [[Float]] {
        guard !texts.isEmpty else { return [] }
        return await container.perform { (model, tokenizer, pooling) in
            // Tokenize each text (with special tokens), then pad to the batch max length.
            let encoded = texts.map { tokenizer.encode(text: $0, addSpecialTokens: true) }
            let maxLen = encoded.map(\.count).max() ?? 0
            let padID = tokenizer.eosTokenId ?? 0

            var idRows: [[Int32]] = []
            var maskRows: [[Int32]] = []
            idRows.reserveCapacity(encoded.count)
            maskRows.reserveCapacity(encoded.count)
            for tokens in encoded {
                let pad = maxLen - tokens.count
                idRows.append(tokens.map(Int32.init) + Array(repeating: Int32(padID), count: pad))
                maskRows.append(Array(repeating: Int32(1), count: tokens.count) + Array(repeating: Int32(0), count: pad))
            }

            let inputIDs = MLXArray(idRows.flatMap { $0 }, [idRows.count, maxLen])
            let mask = MLXArray(maskRows.flatMap { $0 }, [maskRows.count, maxLen])
            let tokenTypes = MLXArray.zeros([idRows.count, maxLen], dtype: .int32)

            let output = model(inputIDs, positionIds: nil, tokenTypeIds: tokenTypes, attentionMask: mask)
            let pooled = pooling(output, normalize: true, applyLayerNorm: true)
            pooled.eval()
            return pooled.map { $0.asArray(Float.self) }
        }
    }
}
