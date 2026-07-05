import Foundation
#if canImport(PDFKit)
import PDFKit
#endif

/// Extracts text from a PDF via PDFKit. If the text layer is empty or looks like garbage (scanned
/// PDF), the caller should fall back to `VisionOCRExtractor` on rendered pages. `textLayerQuality`
/// exposes the heuristic so the ingestor can decide.
public struct PDFTextExtractor: Sendable {
    public init() {}

    public struct Result: Sendable {
        public let document: ExtractedDocument
        /// 0...1 fraction of printable/letter characters — low means likely scanned → use OCR.
        public let textLayerQuality: Double
        public let pageCount: Int
    }

    public func extract(at url: URL) throws -> Result {
        #if canImport(PDFKit)
        guard let pdf = PDFDocument(url: url) else {
            throw IngestError.unreadableFile(reason: "không mở được PDF")
        }
        var pieces: [String] = []
        for i in 0..<pdf.pageCount {
            if let page = pdf.page(at: i), let s = page.string { pieces.append(s) }
        }
        let text = PlainTextExtractor.normalize(pieces.joined(separator: "\n\n"))
        let quality = Self.textQuality(text)

        var meta = DocumentMetadata(sourceURL: url.absoluteString)
        if let attrs = pdf.documentAttributes {
            meta.title = attrs[PDFDocumentAttribute.titleAttribute] as? String
                ?? url.deletingPathExtension().lastPathComponent
            meta.author = attrs[PDFDocumentAttribute.authorAttribute] as? String
        } else {
            meta.title = url.deletingPathExtension().lastPathComponent
        }

        return Result(
            document: ExtractedDocument(fullText: text, metadata: meta),
            textLayerQuality: quality,
            pageCount: pdf.pageCount
        )
        #else
        throw IngestError.unsupportedFormat("PDFKit không khả dụng")
        #endif
    }

    /// Fraction of characters that are letters/digits/common punctuation. Scanned PDFs with a
    /// broken text layer score low (lots of replacement chars / whitespace / gibberish symbols).
    static func textQuality(_ text: String) -> Double {
        let stripped = text.replacingOccurrences(of: "\\s", with: "", options: .regularExpression)
        guard !stripped.isEmpty else { return 0 }
        let good = stripped.unicodeScalars.filter {
            CharacterSet.alphanumerics.contains($0)
                || CharacterSet.punctuationCharacters.contains($0)
        }.count
        return Double(good) / Double(stripped.unicodeScalars.count)
    }
}
