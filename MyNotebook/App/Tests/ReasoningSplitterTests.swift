import XCTest
@testable import MyNotebook_macOS

final class ReasoningSplitterTests: XCTestCase {
    func testSplitsThinkFromBody() {
        let raw = "<think>\nI should say hi. Section [1] maybe.\n</think>\n\nXin chào bạn. [1]"
        XCTAssertEqual(ReasoningSplitter.answerBody(raw), "Xin chào bạn. [1]")
        XCTAssertEqual(ReasoningSplitter.reasoning(raw), "I should say hi. Section [1] maybe.")
    }
    func testNoThinkPassesThrough() {
        XCTAssertEqual(ReasoningSplitter.answerBody("Câu trả lời thường."), "Câu trả lời thường.")
        XCTAssertNil(ReasoningSplitter.reasoning("Câu trả lời thường."))
    }
    func testUnclosedThinkHidesTail() {
        // Streaming: <think> opened, not yet closed → body empty (reasoning still going).
        XCTAssertEqual(ReasoningSplitter.answerBody("<think>đang nghĩ chưa xong"), "")
    }
}
