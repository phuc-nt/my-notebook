import Foundation
import Testing
@testable import ArtifactKit

// MARK: - Validators / schemas

struct QuizValidatorTests {
    private func q(options: [String], correct: Int) -> QuizPayload {
        QuizPayload(title: "T", questions: [QuizQuestion(prompt: "P?", options: options, correctIndex: correct, explanation: "E")])
    }
    @Test func validQuizPasses() { #expect(QuizValidator.validate(q(options: ["a","b","c","d"], correct: 1)).isEmpty) }
    @Test func wrongOptionCountFails() { #expect(!QuizValidator.validate(q(options: ["a","b","c"], correct: 0)).isEmpty) }
    @Test func correctIndexOutOfRangeFails() { #expect(!QuizValidator.validate(q(options: ["a","b","c","d"], correct: 9)).isEmpty) }
    @Test func duplicateOptionsFail() { #expect(!QuizValidator.validate(q(options: ["a","a","c","d"], correct: 0)).isEmpty) }
    @Test func emptyQuestionsFail() { #expect(!QuizValidator.validate(QuizPayload(title: "T", questions: [])).isEmpty) }
}

struct MindmapParserTests {
    @Test func parsesRootAndBranches() {
        let md = "# Chủ đề chính\n- Nhánh 1\n  - Con 1.1\n  - Con 1.2\n- Nhánh 2"
        let node = MindmapParser.parse(md)
        #expect(node?.label == "Chủ đề chính")
        #expect(node?.children.count == 2)
        #expect(node?.children.first?.children.count == 2)
        #expect(node?.children.first?.children.first?.label == "Con 1.1")
    }
    @Test func stripsCodeFences() {
        let md = "```\n# Root\n- A\n- B\n```"
        #expect(MindmapParser.parse(md)?.children.count == 2)
    }
    @Test func validatorFlagsTooManyBranches() {
        let node = MindmapNode(label: "R", children: (0..<8).map { MindmapNode(label: "b\($0)") })
        #expect(!MindmapValidator.validate(node).isEmpty)
    }
    @Test func validatorFlagsNoBranches() {
        #expect(!MindmapValidator.validate(MindmapNode(label: "R")).isEmpty)
    }
}

struct InfographicTests {
    @Test func tolerantDecodeDropsUnknownSection() throws {
        let json = """
        {"title":"T","sections":[
          {"type":"hero","title":"H"},
          {"type":"bogus","foo":1},
          {"type":"stats","items":[{"value":"42","label":"L"}]}
        ]}
        """
        let p = try InfographicPayload.decodeTolerant(from: Data(json.utf8))
        #expect(p.sections.count == 2)  // bogus dropped
    }
    @Test func invalidSFSymbolNulled() throws {
        let json = """
        {"title":"T","sections":[
          {"type":"hero","title":"H"},
          {"type":"keypoints","items":[{"icon":"not.a.real.symbol","title":"K","body":"B"},{"icon":"star.fill","title":"K2","body":"B2"}]}
        ]}
        """
        let p = try InfographicPayload.decodeTolerant(from: Data(json.utf8))
        if case let .keypoints(_, items) = p.sections[1] {
            #expect(items[0].icon == nil)          // invalid symbol nulled
            #expect(items[1].icon == "star.fill")  // valid kept
        } else { Issue.record("expected keypoints") }
    }
    @Test func validatorFlagsHeroNotFirst() {
        let p = InfographicPayload(title: "T", sections: [
            .stats(heading: nil, items: []), .hero(title: "H", subtitle: nil, badge: nil)])
        #expect(InfographicValidator.validate(p).contains { $0.contains("hero") })
    }
    @Test func validatorFlagsComparisonColumnMismatch() {
        let p = InfographicPayload(title: "T", sections: [
            .hero(title: "H", subtitle: nil, badge: nil),
            .comparison(heading: nil, columnLabels: ["A","B"], rows: [ComparisonRow(attribute: "x", values: ["1"])])])
        #expect(InfographicValidator.validate(p).contains { $0.contains("row") })
    }
    @Test func validatorFlagsPieMultiSeries() {
        let p = InfographicPayload(title: "T", sections: [
            .hero(title: "H", subtitle: nil, badge: nil),
            .chart(heading: nil, chartType: .pie, xAxisLabel: nil, yAxisLabel: nil,
                   series: [ChartSeries(name: "a", points: [ChartPoint(x: "1", y: 1)]),
                            ChartSeries(name: "b", points: [ChartPoint(x: "1", y: 1)])])])
        #expect(InfographicValidator.validate(p).contains { $0.contains("pie") })
    }
}

// MARK: - Generation loop

private actor FakeLLM: ArtifactLLM {
    let contextWindow = 4096
    var responses: [String]
    private var i = 0
    init(_ responses: [String]) { self.responses = responses }
    func complete(system: String, user: String) async throws -> String {
        defer { i += 1 }
        return i < responses.count ? responses[i] : (responses.last ?? "")
    }
    func countTokens(_ text: String) async -> Int { text.count / 4 }
}

struct StructuredGeneratorTests {
    @Test func validFirstTryReturnsPayload() async throws {
        let good = #"{"cards":[{"question":"Q","answer":"A"}]}"#
        let gen = FlashcardsGenerator(llm: FakeLLM([good]))
        let p = try await gen.generate(content: "x")
        #expect(p.cards.count == 1)
    }

    @Test func repairsInvalidThenSucceeds() async throws {
        // First response invalid (empty cards), repair returns valid.
        let bad = #"{"cards":[]}"#
        let good = #"{"cards":[{"question":"Q","answer":"A"}]}"#
        let gen = FlashcardsGenerator(llm: FakeLLM([bad, good]))
        let p = try await gen.generate(content: "x")
        #expect(p.cards.count == 1)  // repair pass fixed it
    }

    @Test func throwsWhenRepairAlsoInvalid() async {
        let bad = #"{"cards":[]}"#
        let gen = FlashcardsGenerator(llm: FakeLLM([bad, bad]))
        await #expect(throws: ArtifactError.self) { _ = try await gen.generate(content: "x") }
    }

    @Test func quizGeneratesAndValidates() async throws {
        let good = #"{"title":"Kiểm tra","questions":[{"prompt":"1+1?","options":["1","2","3","4"],"correctIndex":1,"explanation":"E"}]}"#
        let gen = QuizGenerator(llm: FakeLLM([good]))
        let p = try await gen.generate(content: "x", count: 1)
        #expect(p.questions.first?.correctIndex == 1)
    }
}

struct DocumentCompressorTests {
    @Test func returnsInputWhenItFits() async throws {
        let comp = DocumentCompressor(llm: FakeLLM(["compressed"]))
        let out = try await comp.prepare(sections: ["short"])
        #expect(out == "short")  // fits budget → no compression call
    }

    @Test func compressesWhenOverBudget() async throws {
        // contextWindow 4096 * 0.5 = 2048 token budget; countTokens = chars/4. A ~12k-char section
        // = 3000 tokens > budget → triggers compression.
        let big = String(repeating: "x", count: 12_000)
        let comp = DocumentCompressor(llm: FakeLLM(["nén xong"]))
        let out = try await comp.prepare(sections: [big])
        #expect(out != big)  // compressed (or truncated), never the raw over-budget text
    }
}
