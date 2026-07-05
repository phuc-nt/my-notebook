import Foundation

/// Converts raw HTML into readable plain text + harvests citation metadata. Deliberately simple
/// (static HTML only — JS-rendered pages are a documented MVP limitation): strips script/style,
/// drops tags, decodes entities, collapses whitespace, and pulls title/author/date/publisher
/// from standard meta tags (og:, citation_, dc., article:).
public struct HTMLTextExtractor: Sendable {
    public init() {}

    public func extract(_ html: String, sourceURL: String? = nil) throws -> ExtractedDocument {
        let meta = harvestMetadata(html, sourceURL: sourceURL)
        let text = Self.htmlToText(html)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw IngestError.emptyExtraction
        }
        return ExtractedDocument(fullText: text, metadata: meta)
    }

    // MARK: - HTML → text

    static func htmlToText(_ html: String) -> String {
        var s = html
        // Remove script/style/head blocks entirely.
        for tag in ["script", "style", "head", "noscript", "svg"] {
            s = s.replacingOccurrences(
                of: "<\(tag)[^>]*>.*?</\(tag)>",
                with: " ",
                options: [.regularExpression, .caseInsensitive]
            )
        }
        // Turn block-level closers into newlines so paragraphs survive.
        for tag in ["</p>", "</div>", "</h1>", "</h2>", "</h3>", "</h4>", "</li>", "<br>", "<br/>", "<br />"] {
            s = s.replacingOccurrences(of: tag, with: "\n", options: .caseInsensitive)
        }
        // Strip all remaining tags.
        s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        // Decode common entities.
        s = decodeEntities(s)
        // Collapse runs of spaces/tabs, and collapse 3+ newlines to 2.
        s = s.replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: "\n[ \\t]+", with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func decodeEntities(_ s: String) -> String {
        // Decode numeric refs FIRST (decimal &#233; and hex &#x2019;) into real code points — do
        // NOT delete them (that dropped Vietnamese/accented chars). Then named entities. Named
        // last so a literal "&amp;#233;" isn't double-decoded.
        var out = decodeNumericRefs(s)
        let map = ["&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&apos;": "'",
                   "&nbsp;": " ", "&mdash;": "—", "&ndash;": "–", "&amp;": "&"]
        for (k, v) in map { out = out.replacingOccurrences(of: k, with: v) }
        return out
    }

    private static func decodeNumericRefs(_ s: String) -> String {
        guard let re = try? NSRegularExpression(pattern: "&#(x?)([0-9a-fA-F]+);") else { return s }
        let ns = s as NSString
        var result = ""
        var last = 0
        for m in re.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            result += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            let isHex = ns.substring(with: m.range(at: 1)) == "x"
            let digits = ns.substring(with: m.range(at: 2))
            if let code = UInt32(digits, radix: isHex ? 16 : 10), let scalar = Unicode.Scalar(code) {
                result.append(Character(scalar))
            } else {
                result += ns.substring(with: m.range) // leave malformed ref as-is
            }
            last = m.range.location + m.range.length
        }
        result += ns.substring(from: last)
        return result
    }

    // MARK: - Metadata

    func harvestMetadata(_ html: String, sourceURL: String?) -> DocumentMetadata {
        var meta = DocumentMetadata(sourceURL: sourceURL)
        meta.title = metaContent(html, keys: ["og:title", "citation_title", "dc.title", "twitter:title"])
            ?? titleTag(html)
        meta.author = metaContent(html, keys: ["author", "citation_author", "dc.creator", "article:author"])
        meta.publisher = metaContent(html, keys: ["og:site_name", "citation_publisher", "dc.publisher"])
        meta.publishedDate = metaContent(html, keys: ["citation_date", "article:published_time",
                                                       "dc.date", "og:updated_time"])
        return meta
    }

    private func titleTag(_ html: String) -> String? {
        guard let r = html.range(of: "<title[^>]*>(.*?)</title>",
                                 options: [.regularExpression, .caseInsensitive]) else { return nil }
        let inner = html[r]
            .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        return Self.decodeEntities(inner).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Find `<meta name|property="key" content="...">` for the first matching key.
    private func metaContent(_ html: String, keys: [String]) -> String? {
        for key in keys {
            let patterns = [
                "<meta[^>]+(?:name|property)=[\"']\(NSRegularExpression.escapedPattern(for: key))[\"'][^>]*content=[\"']([^\"']*)[\"']",
                "<meta[^>]+content=[\"']([^\"']*)[\"'][^>]*(?:name|property)=[\"']\(NSRegularExpression.escapedPattern(for: key))[\"']"
            ]
            for pattern in patterns {
                if let match = firstCapture(html, pattern: pattern) {
                    let cleaned = Self.decodeEntities(match).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !cleaned.isEmpty { return cleaned }
                }
            }
        }
        return nil
    }

    private func firstCapture(_ text: String, pattern: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let m = re.firstMatch(in: text, options: [], range: range), m.numberOfRanges > 1,
              let r = Range(m.range(at: 1), in: text) else { return nil }
        return String(text[r])
    }
}
