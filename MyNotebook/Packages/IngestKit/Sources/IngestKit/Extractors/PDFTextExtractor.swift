import Foundation
#if canImport(PDFKit)
import PDFKit
#endif
#if canImport(AppKit)
import AppKit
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

    // MARK: - Per-page OCR (scanned + mojibake VN PDFs)

    public struct SmartResult: Sendable {
        public let document: ExtractedDocument
        public let pageCount: Int
        /// Pages that were OCR'd (empty text layer, garbage, or VN mojibake).
        public let ocrPageCount: Int
    }

    /// Hard cap: refuse monster scans (memory/time protection, VN error at the call site).
    public static let maxOCRPages = 200

    /// Per-page extraction with OCR fallback. The decision is PER PAGE, always — a doc-level
    /// quality gate misses mixed PDFs (mostly-good pages hide the scanned ones) and the classic
    /// VN failure: old TCVN3/VNI-font PDFs whose text layer extracts as dense Latin mojibake
    /// (high char count, passes naive checks). `onPage(done, total)` reports OCR progress.
    public func extractSmart(at url: URL,
                             onPage: (@Sendable (Int, Int) -> Void)? = nil) throws -> SmartResult {
        #if canImport(PDFKit)
        guard let pdf = PDFDocument(url: url) else {
            throw IngestError.unreadableFile(reason: "không mở được PDF")
        }
        guard pdf.pageCount <= Self.maxOCRPages else {
            throw IngestError.unsupportedFormat("PDF quá dài (\(pdf.pageCount) trang, tối đa \(Self.maxOCRPages)).")
        }
        let ocr = VisionOCRExtractor()
        var pieces: [String] = []
        var ocrCount = 0
        for i in 0..<pdf.pageCount {
            // Per-page autorelease pool (code review HIGH): the loop is synchronous — without a
            // drain, up to 200 rendered page bitmaps (8-30MB each) accumulate before any pool
            // empties → jetsam on iOS.
            autoreleasepool {
                guard let page = pdf.page(at: i) else { return }
                let layer = page.string ?? ""
                if Self.pageNeedsOCR(layer) {
                    onPage?(i + 1, pdf.pageCount)
                    if let cg = Self.render(page: page) {
                        let recognized = (try? ocr.recognize(cgImage: cg)) ?? ""
                        // Keep whichever is non-empty; OCR wins over a garbage layer.
                        pieces.append(recognized.isEmpty ? layer : recognized)
                        ocrCount += 1
                    } else {
                        pieces.append(layer)
                    }
                } else {
                    pieces.append(layer)
                }
            }
        }
        let text = PlainTextExtractor.normalize(pieces.joined(separator: "\n\n"))
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw IngestError.emptyExtraction
        }
        var meta = DocumentMetadata(sourceURL: url.absoluteString)
        if let attrs = pdf.documentAttributes {
            meta.title = attrs[PDFDocumentAttribute.titleAttribute] as? String
                ?? url.deletingPathExtension().lastPathComponent
            meta.author = attrs[PDFDocumentAttribute.authorAttribute] as? String
        } else {
            meta.title = url.deletingPathExtension().lastPathComponent
        }
        return SmartResult(document: ExtractedDocument(fullText: text, metadata: meta),
                           pageCount: pdf.pageCount, ocrPageCount: ocrCount)
        #else
        throw IngestError.unsupportedFormat("PDFKit không khả dụng")
        #endif
    }

    /// Should this page be OCR'd? TRUE when: (a) the layer is empty/whitespace, (b) generic
    /// quality is poor (symbols/replacement chars), or (c) VN-mojibake: substantial Latin text
    /// with a suspicious rate of Latin-1/extended letters that are NOT valid Vietnamese —
    /// the signature of TCVN3/VNI fonts decoded wrong (e.g. "®Þnh" for "định").
    static func pageNeedsOCR(_ layer: String) -> Bool {
        let stripped = layer.replacingOccurrences(of: "\\s", with: "", options: .regularExpression)
        if stripped.isEmpty { return true }
        if textQuality(layer) < 0.5 { return true }
        guard stripped.count > 80 else { return false }   // too short to judge mojibake
        var suspicious = 0, total = 0
        for u in stripped.unicodeScalars {
            let v = u.value
            guard (0x00C0...0x024F).contains(v) else { continue }   // extended-Latin band
            total += 1
            if !Self.vietnameseScalars.contains(u) { suspicious += 1 }
        }
        // Substantial extended-Latin usage where most of it is NOT Vietnamese → mojibake.
        return total >= 8 && Double(suspicious) / Double(total) > 0.5
    }

    /// All Vietnamese precomposed letters (both cases) — the legitimate extended-Latin set.
    static let vietnameseScalars: Set<Unicode.Scalar> = {
        let s = "àáảãạăằắẳẵặâầấẩẫậèéẻẽẹêềếểễệìíỉĩịòóỏõọôồốổỗộơờớởỡợùúủũụưừứửữựỳýỷỹỵđ"
            + "ÀÁẢÃẠĂẰẮẲẴẶÂẦẤẨẪẬÈÉẺẼẸÊỀẾỂỄỆÌÍỈĨỊÒÓỎÕỌÔỒỐỔỖỘƠỜỚỞỠỢÙÚỦŨỤƯỪỨỬỮỰỲÝỶỸỴĐ"
        return Set(s.unicodeScalars)
    }()

    /// Render a PDF page to a CGImage at 2x for OCR.
    static func render(page: PDFPage) -> CGImage? {
        #if canImport(PDFKit)
        let bounds = page.bounds(for: .mediaBox)
        let size = CGSize(width: bounds.width * 2, height: bounds.height * 2)
        let img = page.thumbnail(of: size, for: .mediaBox)
        #if canImport(AppKit)
        var rect = CGRect(origin: .zero, size: img.size)
        return img.cgImage(forProposedRect: &rect, context: nil, hints: nil)
        #else
        return img.cgImage
        #endif
        #else
        return nil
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
