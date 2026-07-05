import Foundation

/// One indexed chunk: its stable id, dense vector (+ embedder identity), and text for BM25.
public struct IndexEntry: Sendable {
    public let chunkID: String
    public let text: String          // enriched text (contextual prefix + chunk) for BM25
    public let embedding: [Float]?
    public let embedderID: String?

    public init(chunkID: String, text: String, embedding: [Float]?, embedderID: String?) {
        self.chunkID = chunkID
        self.text = text
        self.embedding = embedding
        self.embedderID = embedderID
    }
}

/// A retrieval hit: chunk id + fused rank position.
public struct Hit: Sendable, Equatable {
    public let chunkID: String
    public let rank: Int
    public init(chunkID: String, rank: Int) { self.chunkID = chunkID; self.rank = rank }
}

/// In-memory hybrid index (user-locked design): dense cosine + BM25 sparse, fused with RRF.
/// Loaded per-notebook at open, incremental `add` on new source, `remove(sourceID:)` on delete.
/// Mixed-embedder guard: only entries whose `embedderID` matches the query's are eligible for the
/// dense ranking; BM25 always applies. This is a value type rebuilt cheaply from SwiftData.
public struct HybridMemoryIndex: Sendable {
    private var entries: [IndexEntry] = []
    private var bm25: BM25Index
    /// Maps a chunkID to the source it belongs to, for remove(sourceID:).
    private var chunkToSource: [String: String] = [:]
    public let termStrategy: TermStrategy

    public init(termStrategy: TermStrategy = .unfolded) {
        self.termStrategy = termStrategy
        self.bm25 = BM25Index(strategy: termStrategy)
    }

    public var count: Int { entries.count }

    /// Add entries (rebuilds the BM25 index — cheap at MVP scale; call once per load/source-add).
    public mutating func add(_ newEntries: [IndexEntry], sourceID: String) {
        for e in newEntries { chunkToSource[e.chunkID] = sourceID }
        entries.append(contentsOf: newEntries)
        rebuildBM25()
    }

    /// Remove all entries belonging to a deleted source (red-team fix: index must not serve
    /// deleted chunks).
    public mutating func remove(sourceID: String) {
        let removedChunks = Set(chunkToSource.filter { $0.value == sourceID }.map(\.key))
        guard !removedChunks.isEmpty else { return }
        entries.removeAll { removedChunks.contains($0.chunkID) }
        for c in removedChunks { chunkToSource[c] = nil }
        rebuildBM25()
    }

    private mutating func rebuildBM25() {
        var idx = BM25Index(strategy: termStrategy)
        for e in entries { idx.add(e.text) }
        bm25 = idx
    }

    /// Hybrid search. `queryVector` may be nil (embedder unavailable) → BM25-only. `queryEmbedderID`
    /// gates which entries are dense-eligible (mixed-vector guard). Returns fused chunkIDs.
    public func search(queryText: String, queryVector: [Float]?, queryEmbedderID: String?,
                       limit: Int = 10, candidatePool: Int = 20) -> [Hit] {
        guard !entries.isEmpty else { return [] }

        // Sparse ranking (always available).
        let sparseRanked = bm25.search(queryText, limit: candidatePool).map { entries[$0.index].chunkID }

        // Dense ranking (only when we have a query vector + matching-embedder entries).
        var denseRanked: [String] = []
        if let queryVector, !queryVector.isEmpty {
            let eligible = entries.enumerated().filter { (_, e) in
                e.embedding != nil && e.embedding!.count == queryVector.count
                    && (queryEmbedderID == nil || e.embedderID == queryEmbedderID)
            }
            let scored = eligible.map { (i, e) in
                (chunkID: e.chunkID, score: CosineSimilarity.score(queryVector, e.embedding!))
            }
            denseRanked = scored.sorted { $0.score > $1.score }.prefix(candidatePool).map(\.chunkID)
        }

        // Fuse. If only one ranking exists, RRF over a single list = that order.
        let rankings = [denseRanked, sparseRanked].filter { !$0.isEmpty }
        let idOrder = rankings.isEmpty ? [] : RankFusion.rrfIDs(rankings, limit: limit)
        return idOrder.enumerated().map { Hit(chunkID: $0.element, rank: $0.offset) }
    }
}
