import Foundation
import Compression

/// Minimal DOCX extractor. A .docx is a ZIP; we locate `word/document.xml`, inflate it (raw
/// DEFLATE via the Compression framework), and pull paragraph text from `<w:t>` runs, treating
/// `<w:p>` as paragraph breaks. Scope (per plan): paragraphs + basic structure only; tables are
/// flattened to text; legacy `.doc` is rejected. No third-party zip dependency.
public struct DocxExtractor: Sendable {
    public init() {}

    public func extract(at url: URL) throws -> ExtractedDocument {
        let data: Data
        do { data = try Data(contentsOf: url) }
        catch { throw IngestError.unreadableFile(reason: "\(error)") }

        guard let zip = OOXMLArchive(data: data),
              let xml = try zip.text(named: "word/document.xml") else {
            throw IngestError.unsupportedFormat("không tìm thấy word/document.xml (có phải .doc cũ?)")
        }
        let text = Self.paragraphsFromDocumentXML(xml)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw IngestError.emptyExtraction
        }
        return ExtractedDocument(
            fullText: PlainTextExtractor.normalize(text),
            metadata: DocumentMetadata(title: url.deletingPathExtension().lastPathComponent,
                                       sourceURL: url.absoluteString)
        )
    }

    // MARK: - XML → text

    static func paragraphsFromDocumentXML(_ xml: String) -> String {
        // Split into paragraphs on <w:p ...> boundaries, then extract <w:t>…</w:t> text per para.
        let paras = xml.components(separatedBy: "<w:p ")
            .flatMap { $0.components(separatedBy: "<w:p>") }
        var out: [String] = []
        for para in paras {
            let runs = matches(in: para, pattern: "<w:t[^>]*>(.*?)</w:t>")
            let joined = runs.joined()
            let decoded = HTMLTextExtractor.decodeEntities(joined)
            let trimmed = decoded.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty { out.append(trimmed) }
        }
        return out.joined(separator: "\n\n")
    }

    private static func matches(in text: String, pattern: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return re.matches(in: text, options: [], range: range).compactMap {
            $0.numberOfRanges > 1 ? Range($0.range(at: 1), in: text).map { String(text[$0]) } : nil
        }
    }

}
