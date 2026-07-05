import Foundation
import Testing
@testable import IngestKit

struct DocxExtractorTests {
    private func fixtureURL(_ name: String) -> URL? {
        Bundle.module.url(forResource: "Fixtures/\(name)", withExtension: nil)
            ?? Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures")
    }

    @Test func extractsParagraphsFromRealDocx() throws {
        guard let url = fixtureURL("sample.docx") else {
            Issue.record("fixture sample.docx not found in bundle")
            return
        }
        let doc = try DocxExtractor().extract(at: url)
        #expect(doc.fullText.contains("Xin chào từ tài liệu DOCX."))
        #expect(doc.fullText.contains("Đoạn thứ hai có dấu tiếng Việt."))
        // Two paragraphs separated by a blank line.
        #expect(doc.fullText.contains("\n\n"))
    }

    @Test func paragraphParsingFromXML() {
        let xml = "<w:body><w:p><w:r><w:t>A</w:t></w:r></w:p><w:p><w:r><w:t>B&amp;C</w:t></w:r></w:p></w:body>"
        let text = DocxExtractor.paragraphsFromDocumentXML(xml)
        #expect(text == "A\n\nB&C")
    }
}
