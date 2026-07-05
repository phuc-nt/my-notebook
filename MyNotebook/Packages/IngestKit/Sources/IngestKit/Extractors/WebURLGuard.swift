import Foundation

/// SSRF / exfil guard for web ingest (red-team F11). Web fetch is the only outbound network use
/// besides model download and is a documented, consent-gated exception to the no-cloud posture.
/// This guard blocks the dangerous targets a poisoned link or social-engineering could aim at.
public enum WebURLGuard {

    public enum Verdict: Equatable, Sendable {
        case allow
        case block(reason: String)
    }

    /// Validate a user-entered URL string. Enforces https-only and blocks loopback / private /
    /// link-local hosts and non-web schemes. Redirect targets must be re-checked at fetch time.
    public static func check(_ urlString: String) -> Verdict {
        guard let url = URL(string: urlString), let scheme = url.scheme?.lowercased() else {
            return .block(reason: "URL không hợp lệ")
        }
        // Only https (http is downgradeable/plaintext; file/data/custom are local-exfil vectors).
        guard scheme == "https" else {
            return .block(reason: "Chỉ chấp nhận địa chỉ https")
        }
        guard let host = url.host?.lowercased(), !host.isEmpty else {
            return .block(reason: "URL thiếu tên miền")
        }
        return checkHost(host)
    }

    /// Host-level check, reused for redirect hops (pass each redirect target's host here).
    public static func checkHost(_ host: String) -> Verdict {
        let h = host.lowercased()

        // .local (mDNS) and localhost names.
        if h == "localhost" || h.hasSuffix(".local") || h.hasSuffix(".localhost") {
            return .block(reason: "Chặn địa chỉ nội bộ")
        }

        // Literal IPs: block loopback, private (RFC1918), link-local, and unique-local IPv6.
        if let verdict = checkIPLiteral(h) { return verdict }

        return .allow
    }

    /// Returns a verdict if `host` is an IP literal that must be blocked; nil if not an IP (treat
    /// as a normal hostname → allow) or a public IP (allow).
    private static func checkIPLiteral(_ host: String) -> Verdict? {
        // Strip IPv6 brackets.
        let bare = host.hasPrefix("[") && host.hasSuffix("]")
            ? String(host.dropFirst().dropLast())
            : host

        // IPv4 dotted quad.
        let parts = bare.split(separator: ".", omittingEmptySubsequences: false)
        if parts.count == 4, let octets = parseIPv4(parts) {
            return isBlockedIPv4(octets) ? .block(reason: "Chặn địa chỉ IP nội bộ") : .allow
        }

        // IPv6: block loopback (::1), link-local (fe80::/10), unique-local (fc00::/7).
        if bare.contains(":") {
            let lower = bare.lowercased()
            if lower == "::1" { return .block(reason: "Chặn địa chỉ IPv6 loopback") }
            if lower.hasPrefix("fe8") || lower.hasPrefix("fe9") || lower.hasPrefix("fea") || lower.hasPrefix("feb") {
                return .block(reason: "Chặn địa chỉ IPv6 link-local")
            }
            if lower.hasPrefix("fc") || lower.hasPrefix("fd") {
                return .block(reason: "Chặn địa chỉ IPv6 nội bộ")
            }
            return .allow  // public-looking IPv6
        }

        return nil  // not an IP literal
    }

    private static func parseIPv4(_ parts: [Substring]) -> [Int]? {
        let octets = parts.compactMap { Int($0) }
        guard octets.count == 4, octets.allSatisfy({ (0...255).contains($0) }) else { return nil }
        return octets
    }

    private static func isBlockedIPv4(_ o: [Int]) -> Bool {
        // 127.0.0.0/8 loopback
        if o[0] == 127 { return true }
        // 10.0.0.0/8 private
        if o[0] == 10 { return true }
        // 172.16.0.0/12 private
        if o[0] == 172 && (16...31).contains(o[1]) { return true }
        // 192.168.0.0/16 private
        if o[0] == 192 && o[1] == 168 { return true }
        // 169.254.0.0/16 link-local (incl. cloud metadata 169.254.169.254)
        if o[0] == 169 && o[1] == 254 { return true }
        // 0.0.0.0/8 "this host"
        if o[0] == 0 { return true }
        return false
    }
}
