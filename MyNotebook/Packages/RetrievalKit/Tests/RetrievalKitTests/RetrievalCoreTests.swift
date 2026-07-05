import Foundation
import Testing
@testable import RetrievalKit

struct BM25Tests {
    @Test func retrievesTermMatchesInVietnamese() {
        var idx = BM25Index(strategy: .unfolded)
        idx.add("Quy trình phê duyệt hồ sơ hành chính công")   // 0
        idx.add("Công thức nấu ăn món phở bò truyền thống")     // 1
        idx.add("Thủ tục hành chính tại cơ quan nhà nước")      // 2
        let hits = idx.search("thủ tục hành chính", limit: 3)
        #expect(!hits.isEmpty)
        // Docs 2 and 0 (admin) should outrank doc 1 (cooking).
        let top = hits.first!.index
        #expect(top == 2 || top == 0)
        #expect(hits.first!.score > 0)
    }

    @Test func emptyIndexReturnsNothing() {
        let idx = BM25Index()
        #expect(idx.search("bất kỳ").isEmpty)
    }

    @Test func foldedVsUnfoldedProduceDifferentTerms() {
        let unfolded = VietnameseTokenizer(strategy: .unfolded).terms("Hành chính")
        let folded = VietnameseTokenizer(strategy: .folded).terms("Hành chính")
        #expect(unfolded != folded)  // folding changes the term set (tone collapse)
        #expect(folded.contains("hanh"))
    }

    @Test func bigramStrategyCombinesSyllables() {
        let terms = VietnameseTokenizer(strategy: .bigram).terms("thủ tục hành chính")
        #expect(terms.contains("thủ_tục"))
        #expect(terms.contains("hành_chính"))
    }
}

struct RankFusionTests {
    @Test func rrfRewardsAgreementAcrossRankings() {
        // doc 5 is top in both rankings → should win; doc 9 appears only once (weakest).
        let dense = [5, 1, 2, 9]
        let sparse = [5, 3, 4, 1]
        let fused = RankFusion.rrf([dense, sparse], k: 60, limit: 6)
        #expect(fused.first == 5)
        // doc 1 appears in both rankings → outranks any single-appearance doc (2, 3, 4, 9).
        let rank1 = fused.firstIndex(of: 1)
        let rank9 = fused.firstIndex(of: 9)
        #expect(rank1 != nil)
        if let r1 = rank1, let r9 = rank9 { #expect(r1 < r9) }
        else { #expect(rank9 == nil) }  // doc 9 dropped entirely = even stronger evidence
    }

    @Test func rrfStableTiebreakByID() {
        // Two docs with identical fusion score tiebreak by lower id.
        let fused = RankFusion.rrf([[7, 3], [3, 7]], k: 60, limit: 2)
        #expect(fused == [3, 7])
    }
}

struct CosineTests {
    @Test func identicalVectorsScoreOne() {
        let v: [Float] = [1, 2, 3, 4]
        #expect(abs(CosineSimilarity.score(v, v) - 1.0) < 1e-5)
    }

    @Test func orthogonalVectorsScoreZero() {
        #expect(abs(CosineSimilarity.score([1, 0], [0, 1])) < 1e-6)
    }

    @Test func mismatchedDimsSkippedInRanking() {
        // Query dim 2; corpus has one dim-2 and one dim-3 (different embedder) → only dim-2 ranked.
        let ranked = CosineSimilarity.rank(query: [1, 0], corpus: [[1, 0], [1, 0, 0]])
        #expect(ranked.count == 1)
        #expect(ranked[0].index == 0)
    }
}
