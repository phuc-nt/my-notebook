import Foundation
import Testing
@testable import IngestKit

private struct FakeLLM: EnrichmentLLM {
    let response: String
    func complete(system: String, user: String) async throws -> String { response }
}

struct ContextualPrefixerTests {
    @Test func producesTrimmedPrefixWithContext() async throws {
        let p = ContextualPrefixer(llm: FakeLLM(response: "  Đoạn này thuộc mục Quy trình.  \n"))
        let out = try await p.prefix(chunkText: "abc", documentTitle: "Quy định", sectionTitle: "Quy trình")
        #expect(out == "Đoạn này thuộc mục Quy trình.")
    }
}

struct SectionSummarizerTests {
    @Test func parsesValidContiguousGroups() {
        let raw = #"[{"title":"A","summary":"s1","startChunk":0,"endChunk":1},{"title":"B","summary":"s2","startChunk":2,"endChunk":3}]"#
        let g = SectionSummarizer.parse(raw)
        #expect(g?.count == 2)
        #expect(SectionSummarizer.validate(g!, chunkCount: 4))
    }

    @Test func stripsCodeFences() {
        let raw = "```json\n[{\"title\":\"A\",\"summary\":\"s\",\"startChunk\":0,\"endChunk\":0}]\n```"
        #expect(SectionSummarizer.parse(raw)?.count == 1)
    }

    @Test func validateRejectsGaps() {
        let g = [SectionGroup(title: "A", summary: "s", startChunk: 0, endChunk: 1),
                 SectionGroup(title: "B", summary: "s", startChunk: 3, endChunk: 4)]  // gap at 2
        #expect(!SectionSummarizer.validate(g, chunkCount: 5))
    }

    @Test func validateRejectsOverlap() {
        let g = [SectionGroup(title: "A", summary: "s", startChunk: 0, endChunk: 2),
                 SectionGroup(title: "B", summary: "s", startChunk: 2, endChunk: 3)]  // overlap at 2
        #expect(!SectionSummarizer.validate(g, chunkCount: 4))
    }

    @Test func repairPatchesRangesToFullCover() {
        // Model returned gappy ranges; repair should produce a valid contiguous cover.
        let g = [SectionGroup(title: "A", summary: "s", startChunk: 0, endChunk: 1),
                 SectionGroup(title: "B", summary: "s", startChunk: 5, endChunk: 9)]
        let fixed = SectionSummarizer.repair(g, chunkCount: 6)
        #expect(fixed != nil)
        #expect(SectionSummarizer.validate(fixed!, chunkCount: 6))
        #expect(fixed?.last?.endChunk == 5)
    }

    @Test func summarizeReturnsNilOnGarbage() async throws {
        let s = SectionSummarizer(llm: FakeLLM(response: "not json"))
        let out = try await s.summarize(chunkTexts: ["a", "b"])
        #expect(out == nil)
    }

    @Test func summarizeRepairsInvalidCoverage() async throws {
        // Valid JSON but endChunk overshoots → repair path yields a valid cover.
        let raw = #"[{"title":"A","summary":"s","startChunk":0,"endChunk":9}]"#
        let s = SectionSummarizer(llm: FakeLLM(response: raw))
        let out = try await s.summarize(chunkTexts: ["a", "b", "c"])
        #expect(out != nil)
        #expect(SectionSummarizer.validate(out!, chunkCount: 3))
    }
}
