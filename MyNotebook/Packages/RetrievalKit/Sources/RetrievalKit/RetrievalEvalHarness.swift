import Foundation

/// A gold-labeled relevant passage: a character span in a specific document. Chunk-param changes
/// remap deterministically from spans, so labels survive re-chunking (red-team fix).
public struct GoldSpan: Codable, Equatable, Sendable {
    public let doc: String
    public let charStart: Int
    public let charEnd: Int
    public init(doc: String, charStart: Int, charEnd: Int) {
        self.doc = doc; self.charStart = charStart; self.charEnd = charEnd
    }
}

/// A labeled evaluation query.
public struct EvalQuery: Codable, Equatable, Sendable {
    public let id: String
    public let question: String
    public let language: String
    public let kind: String
    public let relevant: [GoldSpan]
    public let expectRefusal: Bool
    public init(id: String, question: String, language: String, kind: String,
                relevant: [GoldSpan], expectRefusal: Bool) {
        self.id = id; self.question = question; self.language = language; self.kind = kind
        self.relevant = relevant; self.expectRefusal = expectRefusal
    }
}

/// A retrieved candidate for eval scoring: which document + character span the chunk covers.
public struct RetrievedSpan: Equatable, Sendable {
    public let doc: String
    public let charStart: Int
    public let charEnd: Int
    public init(doc: String, charStart: Int, charEnd: Int) {
        self.doc = doc; self.charStart = charStart; self.charEnd = charEnd
    }
}

/// Recall@k / MRR eval with the red-team-defined HIT SEMANTICS: a retrieved chunk counts as a hit
/// for a gold span iff it is in the same document AND overlaps ≥ `overlapThreshold` of the gold
/// span (or the gold span lies fully inside the chunk). Deterministic; no LLM.
public enum RetrievalEvalHarness {
    public static let overlapThreshold = 0.5

    /// Does `chunk` hit `gold`?
    public static func isHit(_ chunk: RetrievedSpan, _ gold: GoldSpan) -> Bool {
        guard chunk.doc == gold.doc else { return false }
        let overlapStart = max(chunk.charStart, gold.charStart)
        let overlapEnd = min(chunk.charEnd, gold.charEnd)
        let overlap = max(0, overlapEnd - overlapStart)
        let goldLen = max(1, gold.charEnd - gold.charStart)
        // Full-inside: chunk fully contains the gold span.
        if chunk.charStart <= gold.charStart && chunk.charEnd >= gold.charEnd { return true }
        return Double(overlap) / Double(goldLen) >= overlapThreshold
    }

    /// Recall@k for one query: 1 if any of the top-k retrieved chunks hits any gold span.
    public static func recallAtK(_ retrieved: [RetrievedSpan], gold: [GoldSpan], k: Int) -> Double {
        guard !gold.isEmpty else { return 0 }
        let topK = retrieved.prefix(k)
        for chunk in topK where gold.contains(where: { isHit(chunk, $0) }) { return 1 }
        return 0
    }

    /// Reciprocal rank of the first hit (0 if none in the list).
    public static func reciprocalRank(_ retrieved: [RetrievedSpan], gold: [GoldSpan]) -> Double {
        for (i, chunk) in retrieved.enumerated() where gold.contains(where: { isHit(chunk, $0) }) {
            return 1.0 / Double(i + 1)
        }
        return 0
    }

    public struct Metrics: Codable, Equatable, Sendable {
        public var recallAt3: Double
        public var recallAt5: Double
        public var mrr: Double
        public var queryCount: Int
    }

    /// Aggregate metrics over answerable queries (refusal queries excluded from recall/MRR).
    /// `retrieveFor` returns the ranked retrieved spans for a query.
    public static func evaluate(_ queries: [EvalQuery],
                                retrieveFor: (EvalQuery) -> [RetrievedSpan]) -> Metrics {
        let answerable = queries.filter { !$0.expectRefusal }
        guard !answerable.isEmpty else { return Metrics(recallAt3: 0, recallAt5: 0, mrr: 0, queryCount: 0) }
        var r3 = 0.0, r5 = 0.0, mrr = 0.0
        for q in answerable {
            let ret = retrieveFor(q)
            r3 += recallAtK(ret, gold: q.relevant, k: 3)
            r5 += recallAtK(ret, gold: q.relevant, k: 5)
            mrr += reciprocalRank(ret, gold: q.relevant)
        }
        let n = Double(answerable.count)
        return Metrics(recallAt3: r3 / n, recallAt5: r5 / n, mrr: mrr / n, queryCount: answerable.count)
    }
}
