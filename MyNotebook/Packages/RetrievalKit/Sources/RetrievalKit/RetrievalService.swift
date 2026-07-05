import Foundation

/// LLM operations the retrieval pipeline needs, abstracted so RetrievalKit stays MLX-free and
/// unit-testable with fakes. The app wires these to a real TextEngine.
public protocol RetrievalLLM: Sendable {
    /// Classifier: returns the raw JSON string for QueryClassificationParser.
    func classify(question: String) async throws -> String
    /// Fused rewrite + HyDE: returns raw JSON for SearchExpansionParser.
    func expand(question: String, history: String?) async throws -> String
    /// Optional LLM reranker: given the question + candidate texts (numbered 0-based), returns the
    /// reordered indices (best first) as a raw JSON array string. Return nil to skip reranking.
    func rerank(question: String, candidates: [String]) async throws -> String?
}

/// Embeds query text for dense retrieval. Adapts an app-side embedder to RetrievalKit without a
/// hard dependency on any concrete implementation.
public protocol QueryEmbedder: Sendable {
    var embedderID: String { get }
    func embedQuery(_ text: String) async throws -> [Float]
}

/// Resolves a chunkID/sectionID to a `RetrievedTarget` (the app provides this from SwiftData).
public protocol TargetResolver: Sendable {
    func target(forChunkID id: String, number: Int) -> RetrievedTarget?
    func sectionTargets(number0: Int) -> [RetrievedTarget]   // overview path (section summaries)
}

/// Orchestrates the query-time pipeline (red-team single-classify-call design):
/// classify → rewrite+HyDE → embed → hybrid search → optional rerank → cap → RetrievalResult.
/// Every LLM stage degrades deterministically on failure — the pipeline never crashes/blocks.
public struct RetrievalService: Sendable {
    private let llm: RetrievalLLM
    private let embedder: QueryEmbedder?
    private let index: HybridMemoryIndex
    private let resolver: TargetResolver
    public let maxChunks: Int
    public let candidatePool: Int
    public let useReranker: Bool

    public init(llm: RetrievalLLM, embedder: QueryEmbedder?, index: HybridMemoryIndex,
                resolver: TargetResolver, maxChunks: Int = 3, candidatePool: Int = 10,
                useReranker: Bool = true) {
        self.llm = llm
        self.embedder = embedder
        self.index = index
        self.resolver = resolver
        self.maxChunks = maxChunks
        self.candidatePool = candidatePool
        self.useReranker = useReranker
    }

    public func retrieve(question: String, history: String? = nil) async -> RetrievalResult {
        // 1. Classify (fallback on any failure — never block).
        let classification: QueryClassification
        if let raw = try? await llm.classify(question: question) {
            classification = QueryClassificationParser.parse(raw)
        } else {
            classification = .fallback
        }

        // 2. Overview path → section summaries as numbered targets (no chunk retrieval).
        if classification.usesOverviewPath {
            let sections = resolver.sectionTargets(number0: 1)
            return RetrievalResult(classification: classification, targets: Array(sections.prefix(maxChunks)))
        }

        // 3. Rewrite + HyDE (fallback to raw question).
        var searchText = question
        var hyde = ""
        if let raw = try? await llm.expand(question: question, history: history) {
            let e = SearchExpansionParser.parse(raw, fallbackQuery: question)
            searchText = e.searchQuery
            hyde = e.hypothetical
        }

        // 4. Embed the query (HyDE-augmented if available). Nil embedder → BM25-only.
        var queryVector: [Float]? = nil
        var queryEmbedderID: String? = nil
        if let embedder {
            let embedText = hyde.isEmpty ? searchText : "\(searchText)\n\(hyde)"
            queryVector = try? await embedder.embedQuery(embedText)
            queryEmbedderID = embedder.embedderID
        }

        // 5. Hybrid search → candidate chunkIDs.
        let hits = index.search(queryText: searchText, queryVector: queryVector,
                                queryEmbedderID: queryEmbedderID, limit: candidatePool,
                                candidatePool: candidatePool)
        var candidateIDs = hits.map(\.chunkID)

        // 6. Optional LLM rerank over candidate texts; guard hallucinated indices.
        if useReranker, candidateIDs.count > 1 {
            let candidates = candidateIDs.enumerated().compactMap { (i, id) in
                resolver.target(forChunkID: id, number: i)?.promptText
            }
            if candidates.count == candidateIDs.count,
               let rawStr = (try? await llm.rerank(question: searchText, candidates: candidates)) ?? nil {
                let order = RerankParser.parse(rawStr, count: candidateIDs.count)
                if !order.isEmpty {
                    // Reorder by the ranked indices, then append any indices the model omitted
                    // (partial permutation) so the candidate pool isn't silently shrunk below cap.
                    let ranked = Set(order)
                    let tail = (0..<candidateIDs.count).filter { !ranked.contains($0) }
                    candidateIDs = (order + tail).map { candidateIDs[$0] }
                }
            }
        }

        // 7. Cap and resolve to numbered targets (1-based numbering for [N] markers).
        let capped = Array(candidateIDs.prefix(maxChunks))
        let targets = capped.enumerated().compactMap { (i, id) in
            resolver.target(forChunkID: id, number: i + 1)
        }
        return RetrievalResult(classification: classification, targets: targets)
    }
}

/// Parses an LLM reranker's JSON index array (e.g. "[2, 0, 1]"), dropping out-of-range indices.
public enum RerankParser {
    public static func parse(_ raw: String, count: Int) -> [Int] {
        let cleaned = QueryClassificationParser.stripCodeFences(raw)
        guard let start = cleaned.firstIndex(of: "["), let end = cleaned.lastIndex(of: "]"),
              start < end else { return [] }
        let inner = cleaned[cleaned.index(after: start)..<end]
        var seen = Set<Int>()
        var out: [Int] = []
        for tok in inner.split(whereSeparator: { $0 == "," || $0 == " " || $0 == "\n" }) {
            if let n = Int(tok.trimmingCharacters(in: .whitespaces)), (0..<count).contains(n), !seen.contains(n) {
                seen.insert(n); out.append(n)
            }
        }
        return out
    }
}
