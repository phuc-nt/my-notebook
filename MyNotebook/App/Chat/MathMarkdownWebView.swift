import SwiftUI
import WebKit

/// Offline WKWebView that renders markdown + LaTeX math (marked.js + KaTeX, vendored, no network).
/// Used for chat answer bubbles containing math/tables; plain answers keep the native renderer.
///
/// Security (Track A p3 red-team spec):
/// - Loads only from the bundled WebRenderer dir; a navigation delegate DENIES any non-file
///   navigation, and the page CSP sets `connect-src 'none'` — no fetch/XHR from injected content.
/// - Model text is passed as a JSON-encoded argument to `render(...)`, never interpolated into JS.
/// - A generation token drops STALE height callbacks from a superseded render (guards the height
///   update within a reused coordinator; each bubble gets its own coordinator so cross-bubble DOM
///   bleed cannot occur — the token is not an isolation/XSS control).
struct MathMarkdownWebView {
    let markdown: String
    @Binding var height: CGFloat
}

#if os(macOS)
extension MathMarkdownWebView: NSViewRepresentable {
    func makeNSView(context: Context) -> WKWebView { context.coordinator.makeWebView() }
    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.render(markdown, in: webView)
    }
    func makeCoordinator() -> Coordinator { Coordinator(height: $height) }
}
#else
extension MathMarkdownWebView: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView { context.coordinator.makeWebView() }
    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.render(markdown, in: webView)
    }
    func makeCoordinator() -> Coordinator { Coordinator(height: $height) }
}
#endif

extension MathMarkdownWebView {
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        private let height: Binding<CGFloat>
        /// Bumped on every render request; a late JS completion whose token differs is ignored.
        private var token = 0
        private(set) var loaded = false   // exposed for security tests
        private var pending: String?

        init(height: Binding<CGFloat>) { self.height = height }

        func makeWebView() -> WKWebView {
            let config = WKWebViewConfiguration()
            config.userContentController.add(self, name: "sizeChanged")
            let web = WKWebView(frame: .zero, configuration: config)
            web.navigationDelegate = self
            #if os(macOS)
            web.setValue(false, forKey: "drawsBackground")   // transparent, inherit bubble bg
            #else
            web.isOpaque = false; web.backgroundColor = .clear; web.scrollView.isScrollEnabled = false
            #endif
            guard let dir = Bundle.main.url(forResource: "WebRenderer", withExtension: nil) else { return web }
            rendererDir = dir.standardizedFileURL
            let index = dir.appendingPathComponent("index.html")
            web.loadFileURL(index, allowingReadAccessTo: dir)
            return web
        }

        /// The bundled renderer dir; navigation is allowed only to files under it.
        private(set) var rendererDir: URL?

        func render(_ markdown: String, in web: WKWebView) {
            token &+= 1
            let myToken = token
            guard loaded else { pending = markdown; return }
            inject(markdown, token: myToken, in: web)
        }

        private func inject(_ markdown: String, token myToken: Int, in web: WKWebView) {
            // JSON-encode the text so it is a safe JS string literal (no interpolation/injection).
            guard let data = try? JSONEncoder().encode(markdown),
                  let json = String(data: data, encoding: .utf8) else { return }
            web.evaluateJavaScript("render(\(json)); document.body.scrollHeight") { [weak self] result, _ in
                guard let self, myToken == self.token else { return }   // stale render → drop
                if let h = result as? CGFloat { self.height.wrappedValue = max(h, 1) }
                else if let n = result as? NSNumber { self.height.wrappedValue = max(CGFloat(n.doubleValue), 1) }
            }
        }

        // MARK: WKNavigationDelegate — allow ONLY file URLs under the bundled renderer dir; deny
        // everything else (remote loads AND any other local path). This is the offline guarantee.
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            decisionHandler(isAllowed(navigationAction.request.url) ? .allow : .cancel)
        }

        /// A URL is allowed iff it is a file under the renderer dir (prefix match on standardized
        /// paths, so `..` escapes are rejected). Exposed for tests.
        func isAllowed(_ url: URL?) -> Bool {
            guard let url, url.isFileURL, let dir = rendererDir else { return false }
            let path = url.standardizedFileURL.path
            let base = dir.path.hasSuffix("/") ? dir.path : dir.path + "/"
            return path == dir.path || path.hasPrefix(base)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            loaded = true
            if let pending { inject(pending, token: token, in: webView); self.pending = nil }
        }

        // MARK: WKScriptMessageHandler — height updates from the page.
        func userContentController(_ uc: WKUserContentController, didReceive message: WKScriptMessage) {
            if message.name == "sizeChanged", let h = message.body as? CGFloat {
                height.wrappedValue = max(h, 1)
            } else if message.name == "sizeChanged", let n = message.body as? NSNumber {
                height.wrappedValue = max(CGFloat(n.doubleValue), 1)
            }
        }
    }
}
