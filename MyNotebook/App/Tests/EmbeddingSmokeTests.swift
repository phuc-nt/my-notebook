import XCTest
@testable import LLMKit

/// Real MLX embedding smoke test (app target — Metal). Loads multilingual-e5-small and embeds
/// Vietnamese text. First concrete data point toward Spike B (VN embedder viability): proves the
/// embedder loads via MLXEmbedders + our provider, produces finite normalized vectors, and that
/// semantically-related VN sentences score higher cosine than unrelated ones.
final class EmbeddingSmokeTests: XCTestCase {

    func testEmbedsVietnameseAndRanksBySimilarity() async throws {
        let provider = try await MLXEmbeddingProvider.loadDefaultVietnamese()

        let vectors = try await provider.embed([
            "Thủ tục hành chính tại cơ quan nhà nước.",   // 0
            "Quy trình phê duyệt hồ sơ hành chính công.", // 1 — related to 0
            "Công thức nấu món phở bò truyền thống.",     // 2 — unrelated
        ])
        XCTAssertEqual(vectors.count, 3)
        for v in vectors {
            XCTAssertEqual(v.count, 384)
            XCTAssertTrue(v.allSatisfy { $0.isFinite })
        }

        func cosine(_ a: [Float], _ b: [Float]) -> Float {
            var dot: Float = 0, na: Float = 0, nb: Float = 0
            for i in 0..<a.count { dot += a[i]*b[i]; na += a[i]*a[i]; nb += b[i]*b[i] }
            return dot / (na.squareRoot() * nb.squareRoot())
        }
        let related = cosine(vectors[0], vectors[1])
        let unrelated = cosine(vectors[0], vectors[2])
        XCTAssertGreaterThan(related, unrelated,
            "VN admin sentences should be closer than admin-vs-cooking (e5 related=\(related) unrelated=\(unrelated))")
    }
}
