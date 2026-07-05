import Foundation
import MLXLLM
import MLXLMCommon
import MLXHuggingFace
import HuggingFace
import Tokenizers
import FoundationModels

// Spike A: prove the REAL on-device inference path on this Mac Mini M4.
// Verdict-driving checks (see phase-01 report):
//   1. MLX raw generate (streaming) via mlx-swift-lm ChatSession — PRIMARY engine
//   2. Apple SystemLanguageModel + @Generable — OPTIONAL zero-download backend
// The plan's assumed `MLXLanguageModel`/`LanguageModel` FM protocol DOES NOT EXIST in SDK 26.5.

@Generable
struct QuizQ {
    @Guide(description: "the question")
    var prompt: String
    @Guide(description: "exactly four options")
    var options: [String]
    @Guide(description: "index 0-3 of the correct option")
    var correctIndex: Int
}

func checkAppleFM() async {
    print("== CHECK: Apple SystemLanguageModel availability ==")
    let model = SystemLanguageModel.default
    switch model.availability {
    case .available:
        print("Apple FM: AVAILABLE")
        do {
            let session = LanguageModelSession(model: model)
            let q = try await session.respond(to: "Viết một câu chào bằng tiếng Việt.")
            print("Apple FM VI reply: \(q.content.prefix(120))")
            let quiz = try await session.respond(to: "Make one quiz question about photosynthesis.", generating: QuizQ.self)
            print("Apple FM @Generable: prompt=\(quiz.content.prompt) correct=\(quiz.content.correctIndex) opts=\(quiz.content.options.count)")
        } catch {
            print("Apple FM call error: \(error)")
        }
    case .unavailable(let reason):
        print("Apple FM: UNAVAILABLE (\(reason))")
    }
}

func checkMLX() async {
    print("== CHECK: MLX raw engine (mlx-swift-lm) ==")
    do {
        let t0 = Date()
        let model = try await #huggingFaceLoadModelContainer(
            configuration: LLMRegistry.smolLM_135M_4bit
        )
        print("MLX load: \(String(format: "%.1f", Date().timeIntervalSince(t0)))s")
        let session = ChatSession(model)
        let t1 = Date()
        var out = ""
        for try await chunk in session.streamResponse(to: "Name two colors.") {
            out += chunk
        }
        let dt = Date().timeIntervalSince(t1)
        print("MLX stream ok, chars=\(out.count), \(String(format: "%.1f", dt))s")
        print("MLX reply: \(out.prefix(120))")
    } catch {
        print("MLX error: \(error)")
    }
}

await checkAppleFM()
await checkMLX()
print("== SPIKE A DONE ==")
