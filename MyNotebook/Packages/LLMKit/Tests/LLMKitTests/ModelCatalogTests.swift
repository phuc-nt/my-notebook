import Foundation
import Testing
@testable import LLMKit

struct ModelCatalogTests {
    @Test func defaultLLMScalesWithRAM() {
        // defaultLLM = largest model the RAM tier affords (Apple-Silicon-tuned minRAMGB).
        #expect(ModelCatalog.defaultLLM(forRAMGB: 6).id == "qwen3-1.7b-4bit")   // 6GB: only 1.7B
        #expect(ModelCatalog.defaultLLM(forRAMGB: 8).id == "qwen3-4b-4bit")     // 8GB iPad M4: 4B
        #expect(ModelCatalog.defaultLLM(forRAMGB: 16).id == "qwen3-8b-4bit")    // 16GB: 8B
        #expect(ModelCatalog.defaultLLM(forRAMGB: 64).id == "qwen3-8b-4bit")
    }

    @Test func lowRAMFallsBackToSmallest() {
        #expect(ModelCatalog.defaultLLM(forRAMGB: 2).id == "qwen3-1.7b-4bit")
    }

    @Test func embedderIsPresentAndRoleTagged() {
        #expect(ModelCatalog.defaultEmbedder.role == .embedder)
        #expect(ModelCatalog.llms.allSatisfy { $0.role == .llm })
    }

    @Test func iphoneTierModelExists() {
        #expect(ModelCatalog.llms.contains { $0.tier == .iphone })
    }
}
