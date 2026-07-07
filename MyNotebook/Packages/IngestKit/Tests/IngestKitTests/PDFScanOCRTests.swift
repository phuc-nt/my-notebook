import Foundation
import Testing
@testable import IngestKit
#if canImport(PDFKit)
import PDFKit
#endif
#if canImport(AppKit)
import AppKit
#endif

/// Per-page OCR decisions: empty layers OCR, healthy VN layers don't, TCVN3-style mojibake does.
/// End-to-end: an IMAGE-ONLY PDF (VN text drawn into a bitmap page, built in-test — no binary
/// fixture in repo) extracts readable text via the Vision path.
struct PDFScanOCRTests {

    @Test func pageNeedsOCRDecisions() {
        // Empty / whitespace layer → OCR.
        #expect(PDFTextExtractor.pageNeedsOCR(""))
        #expect(PDFTextExtractor.pageNeedsOCR("   \n  "))
        // Healthy VN text → NO OCR.
        let healthy = String(repeating: "Quyết định về việc ban hành quy chế làm việc của cơ quan. ", count: 4)
        #expect(!PDFTextExtractor.pageNeedsOCR(healthy))
        // TCVN3-style mojibake: dense extended-Latin that is NOT Vietnamese → OCR.
        let mojibake = String(repeating: "QuyÕt ®Þnh vÒ viÖc ban hµnh quy chÕ lµm viÖc cña c¬ quan. ", count: 4)
        #expect(PDFTextExtractor.pageNeedsOCR(mojibake), "TCVN3 mojibake not detected")
        // Short strings can't be judged for mojibake (no false OCR on titles).
        #expect(!PDFTextExtractor.pageNeedsOCR("Trang bìa"))
    }

    #if canImport(AppKit)
    @Test func scannedPDFExtractsViaOCR() throws {
        // Build an image-only PDF: draw VN text into a bitmap, wrap it in a PDF page.
        let text = "CONG HOA XA HOI CHU NGHIA VIET NAM"
        let size = CGSize(width: 1200, height: 300)
        let img = NSImage(size: size)
        img.lockFocus()
        NSColor.white.setFill(); NSRect(origin: .zero, size: size).fill()
        (text as NSString).draw(at: NSPoint(x: 40, y: 120),
                                withAttributes: [.font: NSFont.systemFont(ofSize: 48),
                                                 .foregroundColor: NSColor.black])
        img.unlockFocus()
        guard let page = PDFPage(image: img) else { throw TestSkip() }
        let pdf = PDFDocument(); pdf.insert(page, at: 0)
        let url = URL.temporaryDirectory.appendingPathComponent("scan-\(UUID().uuidString).pdf")
        pdf.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        final class Counter: @unchecked Sendable { var n = 0 }
        let counter = Counter()
        let r = try PDFTextExtractor().extractSmart(at: url, onPage: { _, _ in counter.n += 1 })
        #expect(r.ocrPageCount == 1, "image-only page was not OCR'd")
        #expect(counter.n == 1, "onPage progress not reported")
        // Vision should read the large clean text (ASCII on purpose — font rendering is exact).
        #expect(r.document.fullText.uppercased().contains("VIET NAM"),
                "OCR text missing: \(r.document.fullText.prefix(120))")
    }

    struct TestSkip: Error {}
    #endif
}
