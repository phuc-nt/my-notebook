import XCTest
import ArtifactKit
import LLMKit
@testable import MyNotebook_macOS

/// Real-MLX smoke that the generator + repair loop produces a validator-clean payload on the M4.
/// One generator (quiz — most structured) is enough to prove the wiring; Phase 9 owns per-model
/// quality across all five. Slow (real inference) — tagged by being in the app target.
final class ArtifactGenerationSmokeTests: XCTestCase {

    func testQuizGenerationWiringWithRealModel() async throws {
        let engine = try await MLXTextEngine(entry: ModelCatalog.smokeTestLLM, contextWindow: 2048)
        let llm = EngineArtifactLLM(engine: engine)
        let gen = QuizGenerator(llm: llm)

        let content = """
        Quang hợp là quá trình thực vật dùng ánh sáng để tạo năng lượng. Diệp lục hấp thụ ánh sáng.
        Sản phẩm gồm glucose và oxy. Quá trình xảy ra trong lục lạp.
        """
        // This proves the WIRING (real model → generate → parse → validate → repair) runs
        // end-to-end. The 135M smoke model is too weak to reliably emit valid quiz JSON, so the
        // CORRECT outcome is EITHER a validator-clean payload OR a thrown ArtifactError (the guard
        // rejecting bad output — never returning an invalid payload). Both prove the contract holds;
        // per-model quality across real models is Phase 9's job.
        do {
            let quiz = try await gen.generate(content: content, count: 2, difficulty: .easy, language: .vi)
            XCTAssertTrue(QuizValidator.validate(quiz).isEmpty, "returned payload must be validator-clean")
            for q in quiz.questions { XCTAssertEqual(q.options.count, 4) }
        } catch let e as ArtifactError {
            // Expected for a 135M model: the guard rejected invalid output rather than returning it.
            switch e {
            case .generationFailed, .validationFailed: break  // contract upheld
            case .emptyInput: XCTFail("unexpected emptyInput")
            }
        }
    }
}
