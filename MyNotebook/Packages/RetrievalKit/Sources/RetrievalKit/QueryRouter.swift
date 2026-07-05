import Foundation

/// Classification of a user query (drives answer depth/format + retrieval strategy). Mirrors the
/// StudentUtils classifier contract (kind/depth/format/parts).
public struct QueryClassification: Equatable, Sendable, Codable {
    public enum Kind: String, Codable, Sendable {
        case definition, explanation, howto, comparison, enumeration, factoid, summary, reasoning, overview, other
    }
    public enum Depth: String, Codable, Sendable { case brief, standard, deep }
    public enum Format: String, Codable, Sendable { case prose, bullets, steps, table }

    public var kind: Kind
    public var depth: Depth
    public var format: Format
    public var parts: [String]

    public init(kind: Kind, depth: Depth, format: Format, parts: [String] = []) {
        self.kind = kind
        self.depth = depth
        self.format = format
        self.parts = parts
    }

    /// Overview queries route to section summaries, not raw chunks (retrieval-strategy selection).
    public var usesOverviewPath: Bool { kind == .overview }

    /// A safe default when the classifier LLM output can't be parsed (never block the answer).
    public static let fallback = QueryClassification(kind: .other, depth: .standard, format: .prose)
}

/// Parses the classifier LLM's JSON output into a `QueryClassification`. Tolerant: strips code
/// fences, ignores unknown fields, and returns `.fallback` on any failure (deterministic
/// degradation — the pipeline must never crash or block on a flaky small-model JSON response).
public enum QueryClassificationParser {
    public static func parse(_ raw: String) -> QueryClassification {
        let cleaned = stripCodeFences(raw)
        guard let data = extractJSONObject(cleaned)?.data(using: .utf8) else { return .fallback }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return .fallback }

        let kind = (obj["kind"] as? String).flatMap(QueryClassification.Kind.init) ?? .other
        var depth = (obj["depth"] as? String).flatMap(QueryClassification.Depth.init) ?? .standard
        let format = (obj["format"] as? String).flatMap(QueryClassification.Format.init) ?? .prose
        let parts = (obj["parts"] as? [String])?.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? []

        // Overview must be deep (StudentUtils contract) — it walks every section.
        if kind == .overview { depth = .deep }

        return QueryClassification(kind: kind, depth: depth, format: format, parts: parts)
    }

    static func stripCodeFences(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("```") {
            // Drop the first fence line and a trailing fence if present.
            if let firstNL = t.firstIndex(of: "\n") { t = String(t[t.index(after: firstNL)...]) }
            if let fence = t.range(of: "```", options: .backwards) { t = String(t[..<fence.lowerBound]) }
        }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Extract the first {...} balanced object (models sometimes add prose around the JSON).
    static func extractJSONObject(_ s: String) -> String? {
        guard let start = s.firstIndex(of: "{") else { return nil }
        var depth = 0
        var idx = start
        while idx < s.endIndex {
            let c = s[idx]
            if c == "{" { depth += 1 }
            else if c == "}" { depth -= 1; if depth == 0 { return String(s[start...idx]) } }
            idx = s.index(after: idx)
        }
        return nil
    }
}

/// The fused rewrite+HyDE output (StudentUtils §4b) — a standalone search query and a short
/// hypothetical answer used for retrieval embedding.
public struct SearchExpansion: Equatable, Sendable {
    public let searchQuery: String
    public let hypothetical: String
    public init(searchQuery: String, hypothetical: String) {
        self.searchQuery = searchQuery
        self.hypothetical = hypothetical
    }
}

public enum SearchExpansionParser {
    /// Parse the fused rewrite+HyDE JSON; fall back to using the raw question as the query with no
    /// hypothetical if parsing fails.
    public static func parse(_ raw: String, fallbackQuery: String) -> SearchExpansion {
        let cleaned = QueryClassificationParser.stripCodeFences(raw)
        guard let json = QueryClassificationParser.extractJSONObject(cleaned)?.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: json) as? [String: Any] else {
            return SearchExpansion(searchQuery: fallbackQuery, hypothetical: "")
        }
        let q = (obj["search_query"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let h = (obj["hypothetical"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return SearchExpansion(
            searchQuery: (q?.isEmpty == false ? q! : fallbackQuery),
            hypothetical: h ?? ""
        )
    }
}
