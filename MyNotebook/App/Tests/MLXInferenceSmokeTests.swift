import XCTest
import SwiftData
@testable import LLMKit
import NotebookCore

/// The app-target test that proves MLX Metal inference actually runs (SwiftPM CLI cannot build
/// the Metal shaders — Spike A). Everything goes through LLMKit's facade — no MLX types imported
/// here (the plan's "callers never import MLX" boundary). Downloads a tiny model on first run.
final class MLXInferenceSmokeTests: XCTestCase {

    @MainActor
    func testDataLayerWorksUnderAppBuild() throws {
        let store = try NotebookStore(inMemory: true)
        let ctx = store.container.mainContext
        ctx.insert(Notebook(title: "Kiểm tra"))
        try ctx.save()
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Notebook>()), 1)
    }

    func testMLXStreamsRealTokens() async throws {
        // Tiny model to keep the download small; proves the metallib loads and generation runs.
        let engine = try await MLXTextEngine(entry: ModelCatalog.smokeTestLLM, contextWindow: 2048)
        var out = ""
        for try await chunk in engine.stream(Prompt(user: "Name two colors.")) {
            out += chunk
        }
        XCTAssertFalse(out.isEmpty, "MLX produced no tokens — metallib/Metal path failing")

        let n = await engine.countTokens("hello world")
        XCTAssertGreaterThan(n, 0)
    }

    func testAppleFMAvailabilityIsQueryable() {
        // Should not crash; on this M4 Apple Intelligence is enabled → available.
        _ = AppleFMTextEngine.isAvailable
    }
}
