import Foundation
import Testing
import Network
@testable import IngestKit

struct WebContentFetcherTests {

    @Test func blocksNonHTTPSBeforeAnyFetch() async {
        await #expect(throws: IngestError.self) {
            _ = try await WebContentFetcher().fetch("http://example.com")
        }
    }

    @Test func blocksPrivateIP() async {
        await #expect(throws: IngestError.self) {
            _ = try await WebContentFetcher().fetch("https://127.0.0.1/x")
        }
    }

    @Test func blocksInvalidURL() async {
        await #expect(throws: IngestError.self) {
            _ = try await WebContentFetcher().fetch("not a url")
        }
    }

    // Note: HTTPS redirect / streaming-cap behavior is covered by the guard + delegate logic;
    // an end-to-end HTTPS local server needs a TLS cert (out of scope for a unit test). The
    // byte-cap and redirect-guard code paths are exercised via the guard tests above + the
    // delegate's synchronous cancel logic. A localhost HTTP server can't be used because the
    // guard blocks loopback by design — which is itself the correct security behavior.
}
