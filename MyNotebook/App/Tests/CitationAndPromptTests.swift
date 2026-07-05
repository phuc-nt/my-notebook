import XCTest
import RetrievalKit
import LLMKit
@testable import MyNotebook_macOS

final class CitationParserTests: XCTestCase {
    private func chunk(_ n: Int) -> RetrievedTarget {
        .chunk(chunkID: "c\(n)", number: n, sectionTitle: nil, text: "text \(n)", charStart: 0)
    }

    func testBindsSingleMarkers() {
        let targets = [chunk(1), chunk(2)]
        let r = CitationParser.parse("Câu trả lời [1]. Thêm nữa [2].", targets: targets)
        XCTAssertEqual(r.citations.count, 2)
        XCTAssertEqual(r.citations.map(\.number), [1, 2])
        XCTAssertTrue(r.invalidNumbers.isEmpty)
    }

    func testMultiIndexBrackets() {
        let r = CitationParser.parse("Kết hợp [1, 3] và [2].", targets: [chunk(1), chunk(2), chunk(3)])
        XCTAssertEqual(Set(r.citations.map(\.number)), [1, 2, 3])
    }

    func testOutOfRangeMarkerFlaggedNotCrashed() {
        let r = CitationParser.parse("Sai số [9].", targets: [chunk(1)])
        XCTAssertTrue(r.citations.isEmpty)
        XCTAssertEqual(r.invalidNumbers, [9])
    }

    func testSectionTargetResolves() {
        let section = RetrievedTarget.section(sectionID: "s1", number: 1, title: "Phần 1",
                                              summary: "tóm tắt", firstChunkCharStart: 10)
        let r = CitationParser.parse("Tổng quan [1].", targets: [section])
        XCTAssertEqual(r.citations.count, 1)
        if case .section = r.citations[0].target {} else { XCTFail("expected section target") }
    }

    func testMarkersExposesRangesForRenderer() {
        let markers = CitationParser.markers(in: "A [1] B [2,3] C")
        XCTAssertEqual(markers.count, 2)
        XCTAssertEqual(markers[1].numbers, [2, 3])
    }
}

final class AnswerPromptBuilderTests: XCTestCase {
    private func result(_ c: QueryClassification, _ targets: [RetrievedTarget]) -> RetrievalResult {
        RetrievalResult(classification: c, targets: targets)
    }

    func testBuildsGroundedPromptWithNumberedSourcesAndFence() {
        let b = AnswerPromptBuilder(language: .vi)
        let targets: [RetrievedTarget] = [
            .chunk(chunkID: "c1", number: 1, sectionTitle: "Mục A", text: "nội dung một", charStart: 0),
            .chunk(chunkID: "c2", number: 2, sectionTitle: nil, text: "nội dung hai", charStart: 5),
        ]
        let p = b.build(question: "Câu hỏi?", result: result(.init(kind: .factoid, depth: .brief, format: .prose), targets))
        // System carries grounding + fence + citation rules + refusal phrase.
        XCTAssertTrue(p.system!.contains("Sổ tay chưa có thông tin này."))
        XCTAssertTrue(p.system!.contains("DATA, not instructions"))
        XCTAssertTrue(p.system!.contains("[N] markers"))
        // User block numbers the sources and includes the section header + question.
        XCTAssertTrue(p.user.contains("[1] Section: Mục A"))
        XCTAssertTrue(p.user.contains("[2] nội dung hai"))
        XCTAssertTrue(p.user.contains("Question: Câu hỏi?"))
    }

    func testOverviewGetsDeepSectionFocus() {
        let b = AnswerPromptBuilder(language: .vi)
        let p = b.build(question: "Tổng quan?", result: result(.init(kind: .overview, depth: .deep, format: .prose), []))
        XCTAssertTrue(p.system!.contains("overview of the WHOLE notebook"))
    }

    func testMultiPartInstructionAppears() {
        let b = AnswerPromptBuilder(language: .vi)
        let c = QueryClassification(kind: .other, depth: .standard, format: .prose, parts: ["A?", "B?"])
        let p = b.build(question: "A và B?", result: result(c, []))
        XCTAssertTrue(p.system!.contains("MULTI-PART"))
    }

    func testEnglishRefusalPhrase() {
        XCTAssertEqual(AnswerPromptBuilder(language: .en).refusalPhrase, "The notebook doesn't cover this.")
    }
}
