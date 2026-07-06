import XCTest
import LLMKit
@testable import MyNotebook_macOS

@MainActor
final class EngineHostTests: XCTestCase {
    func testStartsIdleWithARecommendedModel() {
        let host = EngineHost()
        XCTAssertEqual(host.state, .idle)
        XCTAssertFalse(host.isReady)
        // Recommends a real catalog model appropriate for this machine's RAM.
        XCTAssertTrue(ModelCatalog.llms.contains { $0.id == host.recommendedModel.id })
    }

    func testCapabilitiesReflectAppleSilicon() {
        // This M4 is Apple Silicon.
        XCTAssertTrue(EngineHost().capabilities.isAppleSilicon)
        XCTAssertGreaterThan(EngineHost().capabilities.physicalRAMGB, 0)
    }
}
