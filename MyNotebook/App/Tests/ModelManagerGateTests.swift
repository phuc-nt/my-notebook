import XCTest
import LLMKit
@testable import MyNotebook_macOS

/// Redesign p2 gates: (1) the model manager disables switching while a chat turn streams —
/// interactiveTurns is the gate (red team CRITICAL: EngineHost.load drains enrichment only, NOT
/// chat; a mid-stream swap would co-resident old+new weights and defeat the RAM guard);
/// (2) RAM-inadmissible models are identified (greyed WITH reason, not hidden).
@MainActor
final class ModelManagerGateTests: XCTestCase {

    func testInteractiveTurnRefcountGatesSwitching() {
        let host = EngineHost()
        XCTAssertEqual(host.interactiveTurns, 0)
        host.beginInteractiveTurn()
        host.beginInteractiveTurn()
        XCTAssertEqual(host.interactiveTurns, 2, "refcount must count nested turns")
        host.endInteractiveTurn()
        XCTAssertEqual(host.interactiveTurns, 1, "manager must still disable switching here")
        host.endInteractiveTurn()
        XCTAssertEqual(host.interactiveTurns, 0)
        host.endInteractiveTurn()
        XCTAssertEqual(host.interactiveTurns, 0, "refcount must not go negative")
    }

    func testLifecycleAdmitsGreysOutTooBigModels() {
        let host = EngineHost()
        // The smallest model always admits on any Apple Silicon Mac.
        let small = ModelCatalog.llms.first { $0.id == "qwen3-1.7b-4bit" }!
        XCTAssertTrue(host.lifecycleAdmits(small))
        // A fabricated model far exceeding this machine's RAM must be rejected (the guard works).
        let overSized = ModelEntry(id: "x", displayName: "X", hfRepo: "a/b", revision: "main",
                                   role: .llm, sizeGB: 999, minRAMGB: 999, tier: .mac)
        XCTAssertFalse(host.lifecycleAdmits(overSized), "over-RAM model admitted")
    }
}
