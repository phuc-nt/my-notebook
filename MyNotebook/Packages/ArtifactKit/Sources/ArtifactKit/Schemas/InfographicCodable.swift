import Foundation

/// Custom Codable for the §8 discriminated-union sections. Decoding is tolerant: a section with an
/// unknown `type` or missing required fields is skipped (dropped), never fatal — matching the
/// "anything else is dropped" contract. SF Symbols outside the allowlist are nulled.
extension InfographicSection: Codable {
    private enum CodingKeys: String, CodingKey {
        case type, title, subtitle, badge, heading, items, columnLabels, rows, prosLabel, consLabel
        case pros, cons, tone, body, chartType, xAxisLabel, yAxisLabel, series
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let type = try c.decode(String.self, forKey: .type)
        switch type {
        case "hero":
            self = .hero(title: try c.decode(String.self, forKey: .title),
                         subtitle: try? c.decode(String.self, forKey: .subtitle),
                         badge: try? c.decode(String.self, forKey: .badge))
        case "stats":
            self = .stats(heading: try? c.decode(String.self, forKey: .heading),
                          items: (try? c.decode([StatItem].self, forKey: .items)) ?? [])
        case "keypoints":
            var items = (try? c.decode([KeyPoint].self, forKey: .items)) ?? []
            items = items.map { KeyPoint(icon: $0.icon.flatMap { InfographicSymbols.allowed.contains($0) ? $0 : nil },
                                         title: $0.title, body: $0.body) }
            self = .keypoints(heading: try? c.decode(String.self, forKey: .heading), items: items)
        case "steps":
            self = .steps(heading: try? c.decode(String.self, forKey: .heading),
                          items: (try? c.decode([TitledBody].self, forKey: .items)) ?? [])
        case "timeline":
            self = .timeline(heading: try? c.decode(String.self, forKey: .heading),
                             items: (try? c.decode([TimelineItem].self, forKey: .items)) ?? [])
        case "comparison":
            self = .comparison(heading: try? c.decode(String.self, forKey: .heading),
                               columnLabels: (try? c.decode([String].self, forKey: .columnLabels)) ?? [],
                               rows: (try? c.decode([ComparisonRow].self, forKey: .rows)) ?? [])
        case "proscons":
            self = .proscons(heading: try? c.decode(String.self, forKey: .heading),
                             prosLabel: try? c.decode(String.self, forKey: .prosLabel),
                             consLabel: try? c.decode(String.self, forKey: .consLabel),
                             pros: (try? c.decode([String].self, forKey: .pros)) ?? [],
                             cons: (try? c.decode([String].self, forKey: .cons)) ?? [])
        case "definitions":
            self = .definitions(heading: try? c.decode(String.self, forKey: .heading),
                                items: (try? c.decode([Definition].self, forKey: .items)) ?? [])
        case "flashcards":
            self = .flashcards(heading: try? c.decode(String.self, forKey: .heading),
                               items: (try? c.decode([FlashItem].self, forKey: .items)) ?? [])
        case "callout":
            self = .callout(tone: (try? c.decode(CalloutTone.self, forKey: .tone)) ?? .info,
                            title: try? c.decode(String.self, forKey: .title),
                            body: try c.decode(String.self, forKey: .body))
        case "chart":
            self = .chart(heading: try? c.decode(String.self, forKey: .heading),
                          chartType: (try? c.decode(ChartType.self, forKey: .chartType)) ?? .bar,
                          xAxisLabel: try? c.decode(String.self, forKey: .xAxisLabel),
                          yAxisLabel: try? c.decode(String.self, forKey: .yAxisLabel),
                          series: (try? c.decode([ChartSeries].self, forKey: .series)) ?? [])
        default:
            throw DecodingError.dataCorruptedError(forKey: .type, in: c, debugDescription: "unknown section type \(type)")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .hero(title, subtitle, badge):
            try c.encode("hero", forKey: .type); try c.encode(title, forKey: .title)
            try c.encodeIfPresent(subtitle, forKey: .subtitle); try c.encodeIfPresent(badge, forKey: .badge)
        case let .stats(heading, items):
            try c.encode("stats", forKey: .type); try c.encodeIfPresent(heading, forKey: .heading); try c.encode(items, forKey: .items)
        case let .keypoints(heading, items):
            try c.encode("keypoints", forKey: .type); try c.encodeIfPresent(heading, forKey: .heading); try c.encode(items, forKey: .items)
        case let .steps(heading, items):
            try c.encode("steps", forKey: .type); try c.encodeIfPresent(heading, forKey: .heading); try c.encode(items, forKey: .items)
        case let .timeline(heading, items):
            try c.encode("timeline", forKey: .type); try c.encodeIfPresent(heading, forKey: .heading); try c.encode(items, forKey: .items)
        case let .comparison(heading, cols, rows):
            try c.encode("comparison", forKey: .type); try c.encodeIfPresent(heading, forKey: .heading)
            try c.encode(cols, forKey: .columnLabels); try c.encode(rows, forKey: .rows)
        case let .proscons(heading, pl, cl, pros, cons):
            try c.encode("proscons", forKey: .type); try c.encodeIfPresent(heading, forKey: .heading)
            try c.encodeIfPresent(pl, forKey: .prosLabel); try c.encodeIfPresent(cl, forKey: .consLabel)
            try c.encode(pros, forKey: .pros); try c.encode(cons, forKey: .cons)
        case let .definitions(heading, items):
            try c.encode("definitions", forKey: .type); try c.encodeIfPresent(heading, forKey: .heading); try c.encode(items, forKey: .items)
        case let .flashcards(heading, items):
            try c.encode("flashcards", forKey: .type); try c.encodeIfPresent(heading, forKey: .heading); try c.encode(items, forKey: .items)
        case let .callout(tone, title, body):
            try c.encode("callout", forKey: .type); try c.encode(tone, forKey: .tone)
            try c.encodeIfPresent(title, forKey: .title); try c.encode(body, forKey: .body)
        case let .chart(heading, ct, x, y, series):
            try c.encode("chart", forKey: .type); try c.encodeIfPresent(heading, forKey: .heading)
            try c.encode(ct, forKey: .chartType); try c.encodeIfPresent(x, forKey: .xAxisLabel)
            try c.encodeIfPresent(y, forKey: .yAxisLabel); try c.encode(series, forKey: .series)
        }
    }
}

/// Tolerant decoding of the whole payload: sections that fail to decode are dropped.
public extension InfographicPayload {
    static func decodeTolerant(from data: Data) throws -> InfographicPayload {
        struct Raw: Decodable {
            let title: String
            let sections: [FailableSection]
        }
        struct FailableSection: Decodable {
            let value: InfographicSection?
            init(from decoder: Decoder) throws {
                value = try? InfographicSection(from: decoder)
            }
        }
        let raw = try JSONDecoder().decode(Raw.self, from: data)
        return InfographicPayload(title: raw.title, sections: raw.sections.compactMap(\.value))
    }
}

/// Validates a decoded infographic against §8 structural rules.
public enum InfographicValidator {
    public static func validate(_ p: InfographicPayload) -> [String] {
        var errors: [String] = []
        if p.title.trimmingCharacters(in: .whitespaces).isEmpty { errors.append("title empty") }
        if p.sections.isEmpty { errors.append("no sections") }
        // hero must be first (if present anywhere it should be section 0).
        if case .hero = p.sections.first {} else if p.sections.contains(where: { if case .hero = $0 { return true }; return false }) {
            errors.append("hero section must be first")
        }
        for (i, s) in p.sections.enumerated() {
            switch s {
            case let .comparison(_, cols, rows):
                if !(2...6).contains(cols.count) { errors.append("section \(i): comparison needs 2–6 columns") }
                for r in rows where r.values.count != cols.count {
                    errors.append("section \(i): comparison row '\(r.attribute)' value count ≠ columns")
                }
            case let .chart(_, ct, _, _, series):
                if series.isEmpty { errors.append("section \(i): chart has no series") }
                if ct == .pie && series.count != 1 { errors.append("section \(i): pie needs exactly 1 series") }
                for s in series where !(1...12).contains(s.points.count) {
                    errors.append("section \(i): chart series '\(s.name)' needs 1–12 points")
                }
            case let .stats(_, items):
                for it in items where it.value.count > 8 { errors.append("section \(i): stat value '\(it.value)' > 8 chars") }
            default: break
            }
        }
        return errors
    }
}
