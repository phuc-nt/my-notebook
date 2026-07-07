import Foundation
import Testing
@testable import IngestKit
#if canImport(AppKit)
import AppKit
#endif

/// RTF: styled VN text extracts clean (no control codes). CSV: quoted fields, `;` delimiter,
/// header labeling, CP1258 decode chain, row cap.
struct LightFormatExtractorTests {

    @Test func rtfExtractsStyledVietnamese() throws {
        // Build an RTF fixture in-test from an attributed string (no binary in repo).
        let source = NSAttributedString(string: "Quyết định số 15/QĐ-UBND về việc ban hành quy chế.")
        let data = try source.data(from: NSRange(location: 0, length: source.length),
                                   documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        let url = URL.temporaryDirectory.appendingPathComponent("t-\(UUID().uuidString).rtf")
        try data.write(to: url); defer { try? FileManager.default.removeItem(at: url) }

        let doc = try RTFTextExtractor().extract(at: url)
        #expect(doc.fullText.contains("Quyết định số 15/QĐ-UBND"))
        #expect(!doc.fullText.contains("\\rtf"), "control codes leaked")
    }

    @Test func csvSemicolonQuotedHeaderLabeled() throws {
        let csv = "Họ tên;Chức vụ;Ghi chú\n\"Nguyễn Văn A\";Trưởng phòng;\"Phụ trách; kiêm nhiệm\"\nTrần B;Chuyên viên;\n"
        let url = URL.temporaryDirectory.appendingPathComponent("t-\(UUID().uuidString).csv")
        try csv.data(using: .utf8)!.write(to: url); defer { try? FileManager.default.removeItem(at: url) }

        let doc = try CSVTextExtractor().extract(at: url)
        #expect(doc.fullText.contains("Họ tên: Nguyễn Văn A; Chức vụ: Trưởng phòng; Ghi chú: Phụ trách; kiêm nhiệm"))
        #expect(doc.fullText.contains("Họ tên: Trần B; Chức vụ: Chuyên viên"))
        #expect(!doc.fullText.contains("Ghi chú: \n"), "empty cells must be dropped, not emitted")
    }

    @Test func csvDecodesCP1258NotLatin1Garbage() throws {
        // Hand-crafted windows-1258 bytes for "Tên\nQuyết định" (the NSString CP1258 ENCODER is
        // lossy and useless for fixtures — it writes '?' for ế/ị; the decoder is what we test).
        // CP1258: ê=0xEA, combining-acute=0xEC, đ=0xF0, combining-dot-below=0xF2.
        let bytes = Data([0x54, 0xEA, 0x6E, 0x0A,                          // Tên\n
                          0x51, 0x75, 0x79, 0xEA, 0xEC, 0x74, 0x20,        // Quyết␠
                          0xF0, 0x69, 0xF2, 0x6E, 0x68])                   // định
        // These bytes are NOT valid UTF-8 (0xEA 0x6E…) → the chain must fall through to CP1258.
        let decoded = CSVTextExtractor.decode(bytes)
        #expect(decoded?.contains("Quyết định") == true, "CP1258 not decoded: \(decoded ?? "nil")")
    }

    @Test func csvRowCapEnforced() throws {
        var csv = "A,B\n"
        for i in 0...CSVTextExtractor.maxRows { csv += "\(i),x\n" }
        let url = URL.temporaryDirectory.appendingPathComponent("t-\(UUID().uuidString).csv")
        try csv.data(using: .utf8)!.write(to: url); defer { try? FileManager.default.removeItem(at: url) }
        #expect(throws: IngestError.self) { _ = try CSVTextExtractor().extract(at: url) }
    }
}
