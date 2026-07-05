import Foundation
import Testing
@testable import LLMKit

struct EngineLifecycleTests {

    private func lifecycle(ramGB: Int, silicon: Bool = true) -> EngineLifecycle {
        EngineLifecycle(capabilities: DeviceCapabilities(physicalRAMGB: ramGB, isAppleSilicon: silicon),
                        ramBudgetFraction: 0.6)
    }

    private func entry(size: Double, minRAM: Int) -> ModelEntry {
        ModelEntry(id: "m", displayName: "M", hfRepo: "x/y", revision: "main",
                   role: .llm, sizeGB: size, minRAMGB: minRAM, tier: .mac)
    }

    @Test func rejectsNonAppleSilicon() {
        let a = lifecycle(ramGB: 64, silicon: false).admit(entry(size: 1, minRAM: 8))
        #expect(a == .rejectNotAppleSilicon)
    }

    @Test func admitsModelWithinBudget() {
        // 16GB * 0.6 = 9.6GB budget; a 2.3GB model with 16GB min fits.
        #expect(lifecycle(ramGB: 16).admit(entry(size: 2.3, minRAM: 16)) == .admit)
    }

    @Test func rejectsModelExceedingRAMBudget() {
        // 8GB * 0.6 = 4.8GB budget; a 4.5GB model needing 32GB min fails the min check.
        let a = lifecycle(ramGB: 8).admit(entry(size: 4.5, minRAM: 32))
        if case .rejectInsufficientRAM = a {} else { Issue.record("expected RAM rejection, got \(a)") }
    }

    @Test func budgetsChatPlusEmbedderSum() {
        // 8GB * 0.6 = 4.8GB. Chat 1.6GB + embedder 0.5GB = 2.1GB → fits alongside.
        let chat = entry(size: 1.6, minRAM: 8)
        let embedder = ModelEntry(id: "e", displayName: "E", hfRepo: "a/b", revision: "main",
                                  role: .embedder, sizeGB: 0.5, minRAMGB: 4, tier: .iphone)
        #expect(lifecycle(ramGB: 8).admit(chat, alongside: embedder) == .admit)

        // But a 4GB chat model alongside the embedder (4.5GB) exceeds the 4.8GB budget only
        // slightly — pick sizes that clearly exceed: 4.5GB chat + 0.5 embedder = 5.0 > 4.8.
        let bigChat = entry(size: 4.5, minRAM: 8)
        let a = lifecycle(ramGB: 8).admit(bigChat, alongside: embedder)
        if case .rejectInsufficientRAM = a {} else { Issue.record("expected combined-RAM rejection, got \(a)") }
    }

    @Test func defaultLLMMatchesTier() {
        #expect(lifecycle(ramGB: 6).defaultLLM().tier == .iphone)
        #expect(lifecycle(ramGB: 64).defaultLLM().id == "qwen3-8b-4bit")
    }
}
