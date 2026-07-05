import Foundation
import Testing
@testable import RetrievalKit

struct HybridMemoryIndexTests {

    private func entry(_ id: String, _ text: String, _ vec: [Float]?, embedder: String? = "e5") -> IndexEntry {
        IndexEntry(chunkID: id, text: text, embedding: vec, embedderID: embedder)
    }

    @Test func bm25OnlyWhenNoQueryVector() {
        var idx = HybridMemoryIndex()
        idx.add([
            entry("c1", "thủ tục hành chính công", nil),
            entry("c2", "công thức nấu phở bò", nil),
        ], sourceID: "s1")
        let hits = idx.search(queryText: "hành chính", queryVector: nil, queryEmbedderID: nil)
        #expect(hits.first?.chunkID == "c1")
    }

    @Test func hybridFusesDenseAndSparse() {
        var idx = HybridMemoryIndex()
        // c1 wins on text; c2 wins on vector. Fusion should surface both near the top.
        idx.add([
            entry("c1", "quy trình phê duyệt hồ sơ", [1, 0, 0]),
            entry("c2", "không liên quan gì cả", [0, 1, 0]),
            entry("c3", "chủ đề khác biệt", [0, 0, 1]),
        ], sourceID: "s1")
        let hits = idx.search(queryText: "phê duyệt hồ sơ", queryVector: [0, 1, 0], queryEmbedderID: "e5", limit: 3)
        let ids = hits.map(\.chunkID)
        #expect(ids.contains("c1"))  // sparse match
        #expect(ids.contains("c2"))  // dense match
    }

    @Test func mixedEmbedderVectorsExcludedFromDense() {
        var idx = HybridMemoryIndex()
        // c1 has a stale embedder id; query is "e5" → c1's vector is NOT dense-eligible.
        idx.add([
            entry("c1", "văn bản", [1, 0], embedder: "old-embedder"),
            entry("c2", "văn bản", [1, 0], embedder: "e5"),
        ], sourceID: "s1")
        let hits = idx.search(queryText: "xyz-không-khớp", queryVector: [1, 0], queryEmbedderID: "e5", limit: 5)
        // Only c2 can appear via the dense path (c1 excluded); BM25 finds neither (no term match).
        #expect(hits.map(\.chunkID) == ["c2"])
    }

    @Test func mismatchedDimVectorsExcluded() {
        var idx = HybridMemoryIndex()
        idx.add([
            entry("c1", "a", [1, 0, 0]),      // dim 3
            entry("c2", "a", [1, 0]),         // dim 2 (matches query)
        ], sourceID: "s1")
        let hits = idx.search(queryText: "zzz", queryVector: [1, 0], queryEmbedderID: "e5")
        #expect(hits.map(\.chunkID) == ["c2"])
    }

    @Test func removeSourceEvictsItsChunks() {
        var idx = HybridMemoryIndex()
        idx.add([entry("c1", "alpha", [1, 0])], sourceID: "s1")
        idx.add([entry("c2", "alpha", [1, 0])], sourceID: "s2")
        #expect(idx.count == 2)
        idx.remove(sourceID: "s1")
        #expect(idx.count == 1)
        let hits = idx.search(queryText: "alpha", queryVector: [1, 0], queryEmbedderID: "e5", limit: 5)
        #expect(!hits.map(\.chunkID).contains("c1"))  // deleted chunk never served
    }

    @Test func emptyIndexReturnsNothing() {
        let idx = HybridMemoryIndex()
        #expect(idx.search(queryText: "x", queryVector: [1], queryEmbedderID: "e5").isEmpty)
    }
}
