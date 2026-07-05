import Foundation

/// SSRF / exfil guard for web ingest (red-team F11). Web fetch is the only outbound network use
/// besides model download and is a documented, consent-gated exception to the no-cloud posture.
/// This guard blocks the dangerous targets a poisoned link or social-engineering could aim at.
///
/// SCOPE / LIMITS (important — this is a pre-DNS string classifier):
///  - It CANNOT catch DNS rebinding or a public hostname that resolves to a private IP. The
///    fetcher MUST additionally validate the RESOLVED socket address before/at connect time
///    (and ideally pin that IP for the connection).
///  - On an HTTP redirect, the fetcher MUST re-run the FULL `check(_:)` on the absolute redirect
///    URL (not just `checkHost`) — a redirect can downgrade scheme (→ http/file/data) or change
///    host. `checkHost` alone does not re-enforce https.
/// Design: reject anything that even *looks* like a non-standard IP encoding. A literal host is
/// allowed only as a strict 4-dotted-decimal IPv4 (validated public) or a bracketed IPv6
/// (validated public); every other numeric/hex/dotless/mapped form is blocked rather than
/// guessed, because the OS resolver interprets them differently than a naive string parse.
public enum WebURLGuard {

    public enum Verdict: Equatable, Sendable {
        case allow
        case block(reason: String)
    }

    /// Validate a user-entered (or redirect) URL string. https-only + host safety.
    public static func check(_ urlString: String) -> Verdict {
        guard let url = URL(string: urlString), let scheme = url.scheme?.lowercased() else {
            return .block(reason: "URL không hợp lệ")
        }
        guard scheme == "https" else {
            return .block(reason: "Chỉ chấp nhận địa chỉ https")
        }
        guard let host = url.host?.lowercased(), !host.isEmpty else {
            return .block(reason: "URL thiếu tên miền")
        }
        return checkHost(host)
    }

    /// Host-level check. NOTE: for redirects, prefer re-running `check(_:)` on the full URL so the
    /// scheme is re-validated; `checkHost` only covers the host string.
    public static func checkHost(_ host: String) -> Verdict {
        var h = host.lowercased()

        // Strip a trailing FQDN dot ("127.0.0.1." / "evil.com.") — resolves the same as without.
        while h.hasSuffix(".") { h.removeLast() }
        guard !h.isEmpty else { return .block(reason: "URL thiếu tên miền") }

        // Localhost / mDNS names.
        if h == "localhost" || h.hasSuffix(".local") || h.hasSuffix(".localhost") {
            return .block(reason: "Chặn địa chỉ nội bộ")
        }

        // Bracketed or bare IPv6.
        if h.hasPrefix("[") && h.hasSuffix("]") {
            return checkIPv6(String(h.dropFirst().dropLast()))
        }
        if h.contains(":") {
            return checkIPv6(h)
        }

        // If it looks at all like a numeric IPv4 (any component is all digits or 0x-hex, or the
        // whole thing is a bare number), require a STRICT 4-dotted-decimal shape and validate it.
        if looksNumericIPv4(h) {
            return checkStrictIPv4(h)
        }

        // Otherwise a normal DNS hostname → allow (resolved-address check happens in the fetcher).
        return .allow
    }

    // MARK: - IPv4

    /// True if the host could be a numeric IPv4 encoding (dotless decimal, hex, octal, or dotted
    /// with any all-numeric/hex component). Used to force such hosts through strict validation.
    private static func looksNumericIPv4(_ h: String) -> Bool {
        if h.hasPrefix("0x") || h.hasPrefix("0X") { return true }
        // Bare integer (dotless decimal like 2130706433).
        if Int(h) != nil { return true }
        let parts = h.split(separator: ".", omittingEmptySubsequences: false)
        // Any hex component, or a non-4-part all-numeric dotted form (e.g. "127.1").
        let allNumericish = parts.allSatisfy { p in
            !p.isEmpty && (p.allSatisfy(\.isNumber) || p.hasPrefix("0x") || p.hasPrefix("0X"))
        }
        if allNumericish && !parts.isEmpty { return true }
        return false
    }

    /// Allow ONLY a strict 4-part dotted decimal, each 0...255, and only if it's a public range.
    private static func checkStrictIPv4(_ h: String) -> Verdict {
        let parts = h.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else {
            // dotless / 2-part / hex / octal numeric forms → block (resolver-divergent).
            return .block(reason: "Chặn địa chỉ IP dạng không chuẩn")
        }
        var octets: [Int] = []
        for p in parts {
            // strict decimal, no hex/octal/leading-zero ambiguity beyond plain "0"
            guard p.allSatisfy(\.isNumber), let v = Int(p), (0...255).contains(v),
                  p == String(v) else {   // rejects "010", "0x7f", "00"
                return .block(reason: "Chặn địa chỉ IP dạng không chuẩn")
            }
            octets.append(v)
        }
        return isBlockedIPv4(octets)
            ? .block(reason: "Chặn địa chỉ IP nội bộ")
            : .allow
    }

    private static func isBlockedIPv4(_ o: [Int]) -> Bool {
        if o[0] == 0 { return true }                                   // 0.0.0.0/8 "this host"
        if o[0] == 127 { return true }                                // loopback
        if o[0] == 10 { return true }                                 // private
        if o[0] == 172 && (16...31).contains(o[1]) { return true }    // private
        if o[0] == 192 && o[1] == 168 { return true }                 // private
        if o[0] == 169 && o[1] == 254 { return true }                 // link-local + cloud metadata
        if o[0] == 100 && (64...127).contains(o[1]) { return true }   // CGNAT 100.64.0.0/10
        if o[0] >= 224 { return true }                                // multicast/reserved
        return false
    }

    // MARK: - IPv6

    private static func checkIPv6(_ addr: String) -> Verdict {
        var a = addr.lowercased()
        // Drop a zone id (fe80::1%en0).
        if let pct = a.firstIndex(of: "%") { a = String(a[a.startIndex..<pct]) }

        if a == "::1" { return .block(reason: "Chặn địa chỉ IPv6 loopback") }
        if a == "::" || a.isEmpty { return .block(reason: "Chặn địa chỉ IPv6 không xác định") }

        // Link-local fe80::/10 and unique-local fc00::/7.
        if a.hasPrefix("fe8") || a.hasPrefix("fe9") || a.hasPrefix("fea") || a.hasPrefix("feb") {
            return .block(reason: "Chặn địa chỉ IPv6 link-local")
        }
        if a.hasPrefix("fc") || a.hasPrefix("fd") {
            return .block(reason: "Chặn địa chỉ IPv6 nội bộ")
        }

        // IPv4-mapped/compatible/translated: ::ffff:a.b.c.d, ::ffff:0:a.b.c.d, 64:ff9b::a.b.c.d,
        // and hex forms ::ffff:7f00:1. Extract any embedded IPv4 and re-apply the v4 rule; block
        // NAT64 prefix outright.
        if a.hasPrefix("64:ff9b:") || a.hasPrefix("64:ff9b::") {
            return .block(reason: "Chặn địa chỉ NAT64")
        }
        if let mapped = embeddedIPv4(in: a) {
            return isBlockedIPv4(mapped) ? .block(reason: "Chặn địa chỉ IPv6-ánh xạ nội bộ") : .allow
        }
        // Any remaining ::ffff:/::-prefixed compatibility form with hex tail we can't decode →
        // block conservatively (rare, and resolver-divergent).
        if a.hasPrefix("::ffff:") || a.hasPrefix("::") {
            return .block(reason: "Chặn địa chỉ IPv6 tương thích không xác định")
        }
        return .allow  // public-looking IPv6
    }

    /// Pull a dotted-decimal IPv4 out of a mapped IPv6 like "::ffff:127.0.0.1".
    private static func embeddedIPv4(in a: String) -> [Int]? {
        guard let lastColon = a.lastIndex(of: ":") else { return nil }
        let tail = String(a[a.index(after: lastColon)...])
        let parts = tail.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        let octets = parts.compactMap { Int($0) }
        guard octets.count == 4, octets.allSatisfy({ (0...255).contains($0) }) else { return nil }
        return octets
    }
}
