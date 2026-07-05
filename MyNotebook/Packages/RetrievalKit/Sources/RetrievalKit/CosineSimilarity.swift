import Foundation
import Accelerate

/// Dense similarity helpers over Float vectors, using Accelerate for the dot products.
public enum CosineSimilarity {

    /// Cosine similarity of two equal-length vectors. Returns 0 for mismatched/zero vectors.
    public static func score(_ a: [Float], _ b: [Float]) -> Float {
        guard a.count == b.count, !a.isEmpty else { return 0 }
        var dot: Float = 0
        vDSP_dotpr(a, 1, b, 1, &dot, vDSP_Length(a.count))
        var na: Float = 0, nb: Float = 0
        vDSP_svesq(a, 1, &na, vDSP_Length(a.count))
        vDSP_svesq(b, 1, &nb, vDSP_Length(b.count))
        let denom = (na.squareRoot() * nb.squareRoot())
        return denom > 0 ? dot / denom : 0
    }

    /// Rank a corpus of vectors against a query vector. Vectors whose dimensionality differs from
    /// the query are skipped (mixed-embedder guard — never compare across embedding spaces).
    /// Returns (index, score) sorted desc.
    public static func rank(query: [Float], corpus: [[Float]], limit: Int = 10) -> [(index: Int, score: Float)] {
        var out: [(index: Int, score: Float)] = []
        out.reserveCapacity(corpus.count)
        for (i, v) in corpus.enumerated() where v.count == query.count {
            out.append((index: i, score: score(query, v)))
        }
        return out.sorted { $0.score > $1.score }.prefix(limit).map { $0 }
    }
}
