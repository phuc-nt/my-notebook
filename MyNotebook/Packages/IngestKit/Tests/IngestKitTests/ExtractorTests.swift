import Foundation
import Testing
@testable import IngestKit

struct PlainTextExtractorTests {
    @Test func normalizesLineEndingsAndTrimsTrailingSpaces() throws {
        let doc = try PlainTextExtractor().extract("Dòng 1  \r\nDòng 2\r\n\r\nĐoạn mới")
        #expect(doc.fullText == "Dòng 1\nDòng 2\n\nĐoạn mới")
    }

    @Test func emptyThrows() {
        #expect(throws: IngestError.self) { try PlainTextExtractor().extract("   \n  ") }
    }
}

struct HTMLTextExtractorTests {
    @Test func stripsTagsAndScripts() throws {
        let html = """
        <html><head><title>Tiêu đề</title><style>.x{}</style></head>
        <body><script>alert(1)</script><h1>Chương 1</h1><p>Nội dung &amp; thêm.</p></body></html>
        """
        let doc = try HTMLTextExtractor().extract(html)
        #expect(doc.fullText.contains("Chương 1"))
        #expect(doc.fullText.contains("Nội dung & thêm."))
        #expect(!doc.fullText.contains("alert"))   // script removed
        #expect(!doc.fullText.contains("<"))        // no tags
    }

    @Test func harvestsMetadata() throws {
        let html = """
        <html><head>
        <meta property="og:title" content="Bài viết A">
        <meta name="author" content="Nguyễn Văn B">
        <meta name="citation_publisher" content="Báo C">
        </head><body><p>x</p></body></html>
        """
        let doc = try HTMLTextExtractor().extract(html, sourceURL: "https://example.com/a")
        #expect(doc.metadata.title == "Bài viết A")
        #expect(doc.metadata.author == "Nguyễn Văn B")
        #expect(doc.metadata.publisher == "Báo C")
        #expect(doc.metadata.sourceURL == "https://example.com/a")
    }
}

struct WebURLGuardTests {
    @Test func blocksNonHTTPS() {
        #expect(WebURLGuard.check("http://example.com") != .allow)
        #expect(WebURLGuard.check("file:///etc/passwd") != .allow)
        #expect(WebURLGuard.check("data:text/html,x") != .allow)
    }

    @Test func allowsPublicHTTPS() {
        #expect(WebURLGuard.check("https://vnexpress.net/bai-viet") == .allow)
    }

    @Test func blocksLoopbackAndPrivateIPs() {
        #expect(WebURLGuard.check("https://127.0.0.1/admin") != .allow)
        #expect(WebURLGuard.check("https://localhost/x") != .allow)
        #expect(WebURLGuard.check("https://10.0.0.5/x") != .allow)
        #expect(WebURLGuard.check("https://192.168.1.1/x") != .allow)
        #expect(WebURLGuard.check("https://172.16.0.1/x") != .allow)
    }

    @Test func blocksCloudMetadataEndpoint() {
        // 169.254.169.254 — the classic SSRF target.
        #expect(WebURLGuard.check("https://169.254.169.254/latest/meta-data") != .allow)
    }

    @Test func blocksIPv6LoopbackAndLinkLocal() {
        #expect(WebURLGuard.checkHost("::1") != .allow)
        #expect(WebURLGuard.checkHost("fe80::1") != .allow)
        #expect(WebURLGuard.checkHost("fd00::1") != .allow)
    }

    @Test func blocksDotLocal() {
        #expect(WebURLGuard.check("https://printer.local/x") != .allow)
    }
}

struct PDFQualityHeuristicTests {
    @Test func goodTextScoresHigh() {
        #expect(PDFTextExtractor.textQuality("Đây là văn bản tiếng Việt bình thường.") > 0.9)
    }

    @Test func gibberishScoresLow() {
        // Replacement chars / control-ish symbols dominate → low quality → OCR fallback.
        let junk = String(repeating: "\u{FFFD}\u{0001}\u{FFFD}", count: 20)
        #expect(PDFTextExtractor.textQuality(junk) < 0.3)
    }

    @Test func emptyScoresZero() {
        #expect(PDFTextExtractor.textQuality("   ") == 0)
    }
}
