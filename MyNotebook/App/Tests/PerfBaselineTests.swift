import XCTest
import LLMKit
@testable import MyNotebook_macOS

/// R3 perf baselines on this M4: first-token latency, sustained tok/s, embed latency. Uses the
/// smoke model by default (fast); set GATE_MODEL env to a catalog id to baseline a real model.
/// Emits a markdown-ish table to the log; the numbers ground catalog tiers + honest perf claims.
final class PerfBaselineTests: XCTestCase {

    func testPerfBaseline() async throws {
        let modelID = ProcessInfo.processInfo.environment["GATE_MODEL"]
        let entry = modelID.flatMap { id in ModelCatalog.llms.first { $0.id == id } } ?? ModelCatalog.smokeTestLLM

        // Load + measure load time.
        let tLoad = Date()
        let engine = try await MLXTextEngine(entry: entry, contextWindow: 2048)
        let loadS = Date().timeIntervalSince(tLoad)

        // First-token latency: time to the first streamed chunk.
        let tFirst = Date()
        var firstTokenS: Double = 0
        var tokenCount = 0
        var genStart: Date?
        for try await chunk in engine.stream(Prompt(user: "Liệt kê ba màu sắc.")) {
            if firstTokenS == 0 { firstTokenS = Date().timeIntervalSince(tFirst); genStart = Date() }
            tokenCount += chunk.split(separator: " ").count
        }
        let genS = genStart.map { Date().timeIntervalSince($0) } ?? 0
        let tokPerSec = genS > 0 ? Double(tokenCount) / genS : 0

        // Embed latency (real embedder).
        let embedder = try await MLXEmbeddingProvider.loadDefaultVietnamese()
        let tEmbed = Date()
        _ = try await embedder.embed(["Một đoạn văn bản tiếng Việt để đo tốc độ nhúng."])
        let embedMs = Date().timeIntervalSince(tEmbed) * 1000

        print("=== PERF BASELINE (M4) — model: \(entry.id) ===")
        print("| metric | value |")
        print("| load | \(String(format: "%.1f", loadS))s |")
        print("| first-token | \(String(format: "%.2f", firstTokenS))s |")
        print("| tok/s (approx) | \(String(format: "%.1f", tokPerSec)) |")
        print("| embed | \(String(format: "%.0f", embedMs))ms |")

        // Sanity assertions — the run produced real measurements.
        XCTAssertGreaterThan(loadS, 0)
        XCTAssertGreaterThan(firstTokenS, 0, "no first token — generation produced nothing")
        XCTAssertGreaterThan(embedMs, 0)
    }
}
