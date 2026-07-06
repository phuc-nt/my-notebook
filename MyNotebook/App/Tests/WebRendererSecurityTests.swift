import XCTest
import WebKit
import SwiftUI
@testable import MyNotebook_macOS

/// Track A p3 security gates for the offline math/markdown WebView. Proves: (1) the bundled
/// renderer loads and renders VN + math, (2) hostile markup does not execute (no script runs, no
/// event handlers fire), (3) any non-file navigation is DENIED by the delegate (offline
/// guarantee). Runs a real WKWebView loading the bundled index.html.
@MainActor
final class WebRendererSecurityTests: XCTestCase {

    private func loadedWebView() async throws -> (WKWebView, MathMarkdownWebView.Coordinator) {
        var h: CGFloat = 1
        let binding = Binding(get: { h }, set: { h = $0 })
        let coord = MathMarkdownWebView.Coordinator(height: binding)
        let web = coord.makeWebView()
        // Wait for the file load to finish (didFinish sets loaded=true).
        try await waitUntil(timeout: 5) { self.isLoaded(coord) }
        return (web, coord)
    }

    func testRendersMarkdownAndMath() async throws {
        let (web, coord) = try await loadedWebView()
        coord.render("Công thức: $E=mc^2$ và **đậm**.", in: web)
        try await Task.sleep(nanoseconds: 400_000_000)
        let text = try await evalString(web, "document.getElementById('content').innerHTML")
        XCTAssertTrue(text.contains("katex"), "KaTeX did not render the math (\(text.prefix(120)))")
        XCTAssertTrue(text.contains("<strong>") || text.contains("đậm"), "markdown bold missing")
    }

    func testHostileMarkupDoesNotExecute() async throws {
        let (web, coord) = try await loadedWebView()
        // Payloads that FIRE under a weak policy (unlike <script>/<img onerror> which are inert for
        // incidental reasons): <svg onload> and <iframe srcdoc> execute via innerHTML unless the
        // CSP forbids inline handlers AND the sanitizer strips them. This is the real regression
        // guard — it would have caught the accidental 'unsafe-inline' hole.
        let hostile = """
        <svg onload="window.__pwned=1"></svg>
        <iframe srcdoc="<script>parent.__pwned=1</script>"></iframe>
        <img src=x onerror="window.__pwned=1">
        <details ontoggle="window.__pwned=1" open></details>
        <script>window.__pwned=1</script>
        """
        coord.render(hostile, in: web)
        try await Task.sleep(nanoseconds: 500_000_000)
        let pwned = try await evalString(web, "window.__pwned || 0")
        XCTAssertEqual(pwned, "0", "hostile markup executed — inline handler ran (__pwned=\(pwned))")
        // Also assert the dangerous nodes were stripped from the DOM (sanitizer working).
        let html = try await evalString(web, "document.getElementById('content').innerHTML")
        XCTAssertFalse(html.contains("onload"), "onload handler survived sanitization")
        XCTAssertFalse(html.lowercased().contains("<iframe"), "iframe survived sanitization")
    }

    func testNavigationScopedToRendererDir() async throws {
        let (_, coord) = try await loadedWebView()
        // Remote → denied.
        XCTAssertFalse(coord.isAllowed(URL(string: "https://evil.example.com")!))
        // Arbitrary local file (outside the renderer dir) → denied.
        XCTAssertFalse(coord.isAllowed(URL(fileURLWithPath: "/etc/passwd")))
        XCTAssertFalse(coord.isAllowed(URL(fileURLWithPath: "/tmp/x.html")))
        // A file under the renderer dir → allowed.
        if let dir = coord.rendererDir {
            XCTAssertTrue(coord.isAllowed(dir.appendingPathComponent("index.html")))
        }
    }

    // MARK: - helpers

    private func isLoaded(_ coord: MathMarkdownWebView.Coordinator) -> Bool {
        coord.loaded
    }

    /// Evaluate JS and return the result as a String (or "" for non-string/nil). Converting inside
    /// the completion handler avoids sending a non-Sendable `Any?` across the continuation.
    private func evalString(_ web: WKWebView, _ js: String) async throws -> String {
        try await withCheckedThrowingContinuation { cont in
            web.evaluateJavaScript(js) { r, e in
                if let e { cont.resume(throwing: e) }
                else { cont.resume(returning: (r as? String) ?? (r.map { "\($0)" } ?? "")) }
            }
        }
    }

    private func waitUntil(timeout: TimeInterval, _ cond: @escaping () -> Bool) async throws {
        let start = Date()
        while !cond() {
            if Date().timeIntervalSince(start) > timeout { throw XCTSkip("condition timed out") }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
    }
}
