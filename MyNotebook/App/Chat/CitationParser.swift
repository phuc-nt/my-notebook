import Foundation
import RetrievalKit

/// A citation marker occurrence found in answer text: which source number(s) it references and
/// where in the text it sits (so the UI can make it tappable).
public struct ParsedMarker: Equatable, Sendable {
    public let numbers: [Int]        // e.g. [1] or [1,3]
    public let range: Range<String.Index>
}

/// Result of parsing an answer's `[N]` markers against the retrieval targets that were offered.
public struct CitationParseResult: Sendable {
    /// Valid marker→target bindings (number resolved to a real RetrievedTarget).
    public let citations: [(number: Int, target: RetrievedTarget, range: Range<String.Index>)]
    /// Markers referencing a number not in the offered set (rendered as plain text; logged for
    /// Phase 9 violation metrics — never invented).
    public let invalidNumbers: [Int]
}

/// Parses inline `[N]` / `[1, 3]` citation markers and binds them to retrieval targets. Mirrors
/// the StudentUtils contract: multi-index brackets `[1][3]` or `[1,3]`, single `[N]`. Tolerant —
/// out-of-range numbers are reported, never crash the answer.
public enum CitationParser {
    // StudentUtils regex family: a bracket of one or more comma/semicolon-separated integers.
    private static let pattern = #"\[\s*\d+(?:\s*[,;]\s*\d+)*\s*\]"#

    public static func parse(_ text: String, targets: [RetrievedTarget]) -> CitationParseResult {
        let byNumber = Dictionary(uniqueKeysWithValues: targets.map { ($0.number, $0) })
        guard let re = try? NSRegularExpression(pattern: pattern) else {
            return CitationParseResult(citations: [], invalidNumbers: [])
        }
        var citations: [(Int, RetrievedTarget, Range<String.Index>)] = []
        var invalid: [Int] = []

        let ns = text as NSString
        for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            guard let range = Range(m.range, in: text) else { continue }
            let inner = ns.substring(with: m.range)
                .trimmingCharacters(in: CharacterSet(charactersIn: "[] "))
            let numbers = inner.split(whereSeparator: { $0 == "," || $0 == ";" })
                .compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            for n in numbers {
                if let target = byNumber[n] {
                    citations.append((n, target, range))
                } else {
                    invalid.append(n)
                }
            }
        }
        return CitationParseResult(
            citations: citations.map { (number: $0.0, target: $0.1, range: $0.2) },
            invalidNumbers: invalid
        )
    }

    /// Lower-level marker scan (numbers + ranges) without target binding — used by the renderer to
    /// locate marker spans for making them tappable.
    public static func markers(in text: String) -> [ParsedMarker] {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = text as NSString
        return re.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            guard let range = Range(m.range, in: text) else { return nil }
            let inner = ns.substring(with: m.range).trimmingCharacters(in: CharacterSet(charactersIn: "[] "))
            let numbers = inner.split(whereSeparator: { $0 == "," || $0 == ";" })
                .compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            return numbers.isEmpty ? nil : ParsedMarker(numbers: numbers, range: range)
        }
    }
}
