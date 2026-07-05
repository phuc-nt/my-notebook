import Foundation

/// Reciprocal Rank Fusion: combine a dense (vector) ranking and a sparse (BM25) ranking into one
/// ordering without needing comparable score scales. RRF score = sum over rankings of
/// 1 / (k + rank). Default k=60 (standard). Pure + deterministic.
public enum RankFusion {

    /// Each input is a list of doc indices in rank order (best first). Returns fused doc indices
    /// ordered best-first.
    public static func rrf(_ rankings: [[Int]], k: Int = 60, limit: Int = 10) -> [Int] {
        var score: [Int: Double] = [:]
        for ranking in rankings {
            for (rank, docID) in ranking.enumerated() {
                score[docID, default: 0] += 1.0 / Double(k + rank + 1)
            }
        }
        return score
            .sorted { lhs, rhs in
                if lhs.value == rhs.value { return lhs.key < rhs.key } // stable tiebreak by id
                return lhs.value > rhs.value
            }
            .prefix(limit)
            .map { $0.key }
    }

    /// String-id variant (chunk ids). Tiebreak is by first-appearance order across rankings so
    /// results are deterministic without imposing an arbitrary lexical order on opaque ids.
    public static func rrfIDs(_ rankings: [[String]], k: Int = 60, limit: Int = 10) -> [String] {
        var score: [String: Double] = [:]
        var firstSeen: [String: Int] = [:]
        var order = 0
        for ranking in rankings {
            for (rank, id) in ranking.enumerated() {
                score[id, default: 0] += 1.0 / Double(k + rank + 1)
                if firstSeen[id] == nil { firstSeen[id] = order; order += 1 }
            }
        }
        return score
            .sorted { lhs, rhs in
                if lhs.value == rhs.value { return (firstSeen[lhs.key] ?? 0) < (firstSeen[rhs.key] ?? 0) }
                return lhs.value > rhs.value
            }
            .prefix(limit)
            .map { $0.key }
    }
}
