import Foundation
import Testing
@testable import IngestKit

/// pptx: rels-mapped slide ORDER (reordered deck!), <a:t> runs, speaker notes.
/// xlsx: rels-mapped sheet NAMES, sharedStrings + inline strings, r=-ref column alignment with
/// a missing middle cell, cached formula <v>.
/// Fixtures are minimal OOXML zips built in-test by a STORED-entry zip writer (no binaries).
struct OfficeFormatExtractorTests {

    // MARK: - minimal STORED zip writer (little-endian, no compression)

    static func makeZip(_ entries: [(name: String, content: String)]) -> Data {
        var out = Data(); var central = Data(); var offsets: [Int] = []
        func u16(_ v: Int) -> Data { withUnsafeBytes(of: UInt16(v).littleEndian) { Data($0) } }
        func u32(_ v: Int) -> Data { withUnsafeBytes(of: UInt32(v).littleEndian) { Data($0) } }
        for (name, content) in entries {
            let nameD = Data(name.utf8), body = Data(content.utf8)
            let crc = crc32(body)
            offsets.append(out.count)
            var lh = Data([0x50,0x4b,0x03,0x04])
            for part in [u16(20), u16(0), u16(0), u16(0), u16(0)] { lh.append(part) }
            for part in [u32(Int(crc)), u32(body.count), u32(body.count)] { lh.append(part) }
            for part in [u16(nameD.count), u16(0)] { lh.append(part) }
            lh.append(nameD); lh.append(body)
            out.append(lh)
        }
        for (i, (name, content)) in entries.enumerated() {
            let nameD = Data(name.utf8), body = Data(content.utf8)
            let crc = crc32(body)
            var cd = Data([0x50,0x4b,0x01,0x02])
            for part in [u16(20), u16(20), u16(0), u16(0), u16(0), u16(0)] { cd.append(part) }
            for part in [u32(Int(crc)), u32(body.count), u32(body.count)] { cd.append(part) }
            for part in [u16(nameD.count), u16(0), u16(0), u16(0), u16(0)] { cd.append(part) }
            for part in [u32(0), u32(offsets[i])] { cd.append(part) }
            cd.append(nameD)
            central.append(cd)
        }
        let cdOffset = out.count
        out.append(central)
        var eocd = Data([0x50,0x4b,0x05,0x06])
        for part in [u16(0), u16(0), u16(entries.count), u16(entries.count)] { eocd.append(part) }
        for part in [u32(central.count), u32(cdOffset)] { eocd.append(part) }
        eocd.append(u16(0))
        out.append(eocd)
        return out
    }

    static func crc32(_ data: Data) -> UInt32 {
        var table = [UInt32](repeating: 0, count: 256)
        for i in 0..<256 {
            var c = UInt32(i)
            for _ in 0..<8 { c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1) }
            table[i] = c
        }
        var crc: UInt32 = 0xFFFFFFFF
        for b in data { crc = table[Int((crc ^ UInt32(b)) & 0xFF)] ^ (crc >> 8) }
        return crc ^ 0xFFFFFFFF
    }

    private func write(_ data: Data, ext: String) throws -> URL {
        let url = URL.temporaryDirectory.appendingPathComponent("t-\(UUID().uuidString).\(ext)")
        try data.write(to: url)
        return url
    }

    // MARK: - pptx

    @Test func pptxRelsOrderBeatsFileNumbering() throws {
        // Deck REORDERED in PowerPoint: sldIdLst says slide2 FIRST, slide1 second.
        let zip = Self.makeZip([
            ("ppt/presentation.xml",
             #"<p:presentation><p:sldIdLst><p:sldId id="256" r:id="rId2"/><p:sldId id="257" r:id="rId1"/></p:sldIdLst></p:presentation>"#),
            ("ppt/_rels/presentation.xml.rels",
             #"<Relationships><Relationship Id="rId1" Target="slides/slide1.xml"/><Relationship Id="rId2" Target="slides/slide2.xml"/></Relationships>"#),
            ("ppt/slides/slide1.xml", #"<p:sld><a:t>Nội dung trang một</a:t></p:sld>"#),
            ("ppt/slides/slide2.xml", #"<p:sld><a:t>Trang mở đầu</a:t></p:sld>"#),
            ("ppt/slides/_rels/slide2.xml.rels",
             #"<Relationships><Relationship Id="rId9" Target="../notesSlides/notesSlide1.xml"/></Relationships>"#),
            ("ppt/notesSlides/notesSlide1.xml", #"<p:notes><a:t>Nhớ chào hội trường</a:t></p:notes>"#),
        ])
        let url = try write(zip, ext: "pptx"); defer { try? FileManager.default.removeItem(at: url) }
        let doc = try PptxExtractor().extract(at: url)
        // rels order: slide2 (Trang mở đầu) is Trang chiếu 1.
        #expect(doc.fullText.contains("— Trang chiếu 1 —\nTrang mở đầu"),
                "rels order ignored: \(doc.fullText.prefix(120))")
        #expect(doc.fullText.contains("— Trang chiếu 2 —\nNội dung trang một"))
        #expect(doc.fullText.contains("Ghi chú: Nhớ chào hội trường"))
    }

    // MARK: - xlsx

    @Test func xlsxRelsNamesInlineStringsAndSparseColumns() throws {
        let zip = Self.makeZip([
            ("xl/workbook.xml",
             #"<workbook><sheets><sheet name="Nhân sự" sheetId="1" r:id="rId1"/></sheets></workbook>"#),
            ("xl/_rels/workbook.xml.rels",
             #"<Relationships><Relationship Id="rId1" Target="worksheets/sheet1.xml"/></Relationships>"#),
            ("xl/sharedStrings.xml",
             #"<sst><si><t>Họ tên</t></si><si><t>Chức vụ</t></si><si><t>Lương</t></si><si><t>Nguyễn A</t></si></sst>"#),
            ("xl/worksheets/sheet1.xml",
             // Row2: B cell MISSING (sparse) — Lương=15 must align to C header, not shift to B.
             // C3 is a cached formula value.
             #"<worksheet><sheetData>"# +
             #"<row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1" t="s"><v>1</v></c><c r="C1" t="s"><v>2</v></c></row>"# +
             #"<row r="2"><c r="A2" t="s"><v>3</v></c><c r="C2"><v>15</v></c></row>"# +
             #"<row r="3"><c r="A3" t="inlineStr"><is><t>Trần B</t></is></c><c r="C3"><f>SUM(1)</f><v>20</v></c></row>"# +
             #"</sheetData></worksheet>"#),
        ])
        let url = try write(zip, ext: "xlsx"); defer { try? FileManager.default.removeItem(at: url) }
        let doc = try XlsxExtractor().extract(at: url)
        #expect(doc.fullText.contains("— Bảng: Nhân sự —"), "rels sheet name missing: \(doc.fullText)")
        #expect(doc.fullText.contains("Họ tên: Nguyễn A; Lương: 15"),
                "sparse column misaligned: \(doc.fullText)")
        #expect(!doc.fullText.contains("Chức vụ: 15"), "value shifted under wrong header")
        #expect(doc.fullText.contains("Họ tên: Trần B"), "inline string not resolved")
        #expect(doc.fullText.contains("Lương: 20"), "cached formula value missing")
        #expect(!doc.fullText.contains("SUM("), "formula TEXT leaked")
    }

    @Test func docxStillGreenViaSharedArchive() throws {
        // DocxExtractor moved onto OOXMLArchive — quick regression with a stored-zip docx.
        let zip = Self.makeZip([
            ("word/document.xml",
             #"<w:document><w:body><w:p><w:r><w:t>Điều 1. Phạm vi điều chỉnh</w:t></w:r></w:p></w:body></w:document>"#),
        ])
        let url = try write(zip, ext: "docx"); defer { try? FileManager.default.removeItem(at: url) }
        let doc = try DocxExtractor().extract(at: url)
        #expect(doc.fullText.contains("Điều 1. Phạm vi điều chỉnh"))
    }
}
