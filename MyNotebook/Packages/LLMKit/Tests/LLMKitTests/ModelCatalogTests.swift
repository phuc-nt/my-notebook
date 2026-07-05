import Foundation
import Testing
@testable import LLMKit

struct ModelCatalogTests {
    @Test func defaultLLMScalesWithRAM() {
        #expect(ModelCatalog.defaultLLM(forRAMGB: 6).id == "qwen3-1.7b-4bit")
        #expect(ModelCatalog.defaultLLM(forRAMGB: 8).id == "gemma4-e2b-4bit")
        #expect(ModelCatalog.defaultLLM(forRAMGB: 16).id == "qwen3-4b-4bit")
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
