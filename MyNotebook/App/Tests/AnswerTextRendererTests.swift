import XCTest
@testable import MyNotebook_macOS

final class AnswerTextRendererTests: XCTestCase {
    func testPlainTextIsSingleSegment() {
        let segs = AnswerTextRenderer.segments("Không có trích dẫn ở đây.")
        XCTAssertEqual(segs, [.text("Không có trích dẫn ở đây.")])
    }

    func testSplitsAroundCitationMarker() {
        let segs = AnswerTextRenderer.segments("Câu trả lời [1] tiếp tục.")
        XCTAssertEqual(segs, [
            .text("Câu trả lời "),
            .citation(display: "[1]", numbers: [1]),
            .text(" tiếp tục."),
        ])
    }

    func testMultipleAndMultiIndexMarkers() {
        let segs = AnswerTextRenderer.segments("A [1] B [2, 3] C")
        XCTAssertEqual(segs, [
            .text("A "),
            .citation(display: "[1]", numbers: [1]),
            .text(" B "),
            .citation(display: "[2, 3]", numbers: [2, 3]),
            .text(" C"),
        ])
    }

    func testMarkerAtStartAndEnd() {
        let segs = AnswerTextRenderer.segments("[1] giữa [2]")
        XCTAssertEqual(segs.first, .citation(display: "[1]", numbers: [1]))
        XCTAssertEqual(segs.last, .citation(display: "[2]", numbers: [2]))
    }
}
