import Foundation

/// Fetches a web page for ingestion — the only outbound network use besides model download, and a
/// consent-gated exception to the no-cloud posture. Hardened per red-team review:
///  - STREAMING download with a hard byte cap enforced in the data callback (a Content-Length or
///    post-hoc `data.count` check is defeated by chunked / lying responses),
///  - every redirect hop re-runs the FULL `WebURLGuard.check` (scheme + host), not just host,
///  - redirect hop cap + request timeout,
///  - no cookies / credentials / cache.
public final class WebContentFetcher: NSObject, Sendable {
    public struct Config: Sendable {
        public var maxBytes: Int
        public var maxRedirects: Int
        public var timeout: TimeInterval
        public init(maxBytes: Int = 10 * 1024 * 1024, maxRedirects: Int = 10, timeout: TimeInterval = 30) {
            self.maxBytes = maxBytes
            self.maxRedirects = maxRedirects
            self.timeout = timeout
        }
    }

    private let config: Config
    public init(config: Config = Config()) { self.config = config }

    /// Fetch `urlString` and return the extracted document. Throws `IngestError.blockedURL` if the
    /// URL or any redirect target fails the guard, `.webFetchFailed` on network/size/hop errors.
    public func fetch(_ urlString: String) async throws -> ExtractedDocument {
        if case let .block(reason) = WebURLGuard.check(urlString) {
            throw IngestError.blockedURL(reason: reason)
        }
        guard let url = URL(string: urlString) else {
            throw IngestError.blockedURL(reason: "URL không hợp lệ")
        }

        let sessionConfig = URLSessionConfiguration.ephemeral
        sessionConfig.httpCookieStorage = nil
        sessionConfig.httpShouldSetCookies = false
        sessionConfig.urlCache = nil
        sessionConfig.timeoutIntervalForRequest = config.timeout
        sessionConfig.requestCachePolicy = .reloadIgnoringLocalCacheData

        let collector = ByteCollector(maxBytes: config.maxBytes)
        let delegate = FetchDelegate(maxRedirects: config.maxRedirects, collector: collector)
        let session = URLSession(configuration: sessionConfig, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        var request = URLRequest(url: url)
        request.setValue("MyNotebook/1.0", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await session.data(for: request)
            _ = response
            let html = String(decoding: data, as: UTF8.self)
            return try HTMLTextExtractor().extract(html, sourceURL: urlString)
        } catch let e as IngestError {
            throw e
        } catch {
            if let de = delegate.terminalError { throw de }
            throw IngestError.webFetchFailed(reason: "\(error)")
        }
    }
}

/// Thread-safe running byte counter (delegate callbacks may arrive off the main actor).
private final class ByteCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    let maxBytes: Int
    init(maxBytes: Int) { self.maxBytes = maxBytes }
    /// Returns false when the cap is exceeded (caller cancels the task).
    func add(_ n: Int) -> Bool {
        lock.lock(); defer { lock.unlock() }
        count += n
        return count <= maxBytes
    }
}

/// URLSession delegate enforcing the guard on redirects and the byte cap during streaming.
private final class FetchDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let maxRedirects: Int
    private let collector: ByteCollector
    private let lock = NSLock()
    private var redirectCount = 0
    private(set) var terminalError: IngestError?

    init(maxRedirects: Int, collector: ByteCollector) {
        self.maxRedirects = maxRedirects
        self.collector = collector
    }

    private func setError(_ e: IngestError) {
        lock.lock(); if terminalError == nil { terminalError = e }; lock.unlock()
    }

    // Redirect: re-run the FULL guard (scheme + host) on the absolute target; cap hops.
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        lock.lock(); redirectCount += 1; let n = redirectCount; lock.unlock()
        if n > maxRedirects {
            setError(.webFetchFailed(reason: "quá nhiều lần chuyển hướng"))
            completionHandler(nil); return
        }
        guard let target = request.url?.absoluteString,
              case .allow = WebURLGuard.check(target) else {
            setError(.blockedURL(reason: "chuyển hướng tới địa chỉ bị chặn"))
            completionHandler(nil); return
        }
        completionHandler(request)
    }

    // Streaming body: enforce the byte cap as data arrives.
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        if !collector.add(data.count) {
            setError(.webFetchFailed(reason: "nội dung vượt quá giới hạn kích thước"))
            dataTask.cancel()
        }
    }
}
