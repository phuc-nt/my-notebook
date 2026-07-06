import Foundation

/// A multi-section infographic (StudentUtils §8). Schema `v1`. Sections are a discriminated union
/// decoded by `type`. Unknown/invalid sections are dropped by the decoder, not fatal.
public struct InfographicPayload: Codable, Equatable, Sendable {
    public var title: String
    public var sections: [InfographicSection]
    public init(title: String, sections: [InfographicSection]) {
        self.title = title
        self.sections = sections
    }
}

public enum InfographicSection: Equatable, Sendable {
    case hero(title: String, subtitle: String?, badge: String?)
    case stats(heading: String?, items: [StatItem])
    case keypoints(heading: String?, items: [KeyPoint])
    case steps(heading: String?, items: [TitledBody])
    case timeline(heading: String?, items: [TimelineItem])
    case comparison(heading: String?, columnLabels: [String], rows: [ComparisonRow])
    case proscons(heading: String?, prosLabel: String?, consLabel: String?, pros: [String], cons: [String])
    case definitions(heading: String?, items: [Definition])
    case flashcards(heading: String?, items: [FlashItem])
    case callout(tone: CalloutTone, title: String?, body: String)
    case chart(heading: String?, chartType: ChartType, xAxisLabel: String?, yAxisLabel: String?, series: [ChartSeries])
}

public struct StatItem: Codable, Equatable, Sendable { public var value: String; public var label: String }
public struct KeyPoint: Codable, Equatable, Sendable { public var icon: String?; public var title: String; public var body: String }
public struct TitledBody: Codable, Equatable, Sendable { public var title: String; public var body: String }
public struct TimelineItem: Codable, Equatable, Sendable { public var date: String?; public var title: String; public var body: String }
public struct ComparisonRow: Codable, Equatable, Sendable { public var attribute: String; public var values: [String] }
public struct Definition: Codable, Equatable, Sendable { public var term: String; public var definition: String }
public struct FlashItem: Codable, Equatable, Sendable { public var question: String; public var answer: String }
public struct ChartSeries: Codable, Equatable, Sendable { public var name: String; public var points: [ChartPoint] }
public struct ChartPoint: Codable, Equatable, Sendable { public var x: String; public var y: Double }

public enum CalloutTone: String, Codable, Equatable, Sendable { case info, success, warning, danger }
public enum ChartType: String, Codable, Equatable, Sendable { case bar, line, area, pie }

/// The exact SF Symbol allowlist (§8). Anything outside is dropped by the validator, not crashed.
public enum InfographicSymbols {
    public static let allowed: Set<String> = [
        "leaf.fill","drop.fill","flame.fill","sun.max.fill","moon.fill","cloud.fill","atom","tornado","snowflake",
        "function","chart.bar.fill","chart.line.uptrend.xyaxis","chart.pie.fill","number","sum","percent","infinity",
        "clock.fill","hourglass","calendar","timer","arrow.right","arrow.up.right","arrow.down.right",
        "lightbulb.fill","book.fill","graduationcap.fill","brain.head.profile","questionmark.circle.fill","magnifyingglass",
        "bolt.fill","gear","cpu","memorychip","wifi","hammer.fill","wrench.adjustable.fill",
        "megaphone.fill","bell.fill","envelope.fill","message.fill",
        "person.fill","person.2.fill","person.3.fill","building.2.fill","globe","map.fill",
        "checkmark.circle.fill","xmark.circle.fill","exclamationmark.triangle.fill","star.fill","flag.fill","heart.fill","shield.fill",
        "circle.fill","square.fill","triangle.fill","diamond.fill","sparkles","pencil","doc.fill","folder.fill","tag.fill",
    ]
}
