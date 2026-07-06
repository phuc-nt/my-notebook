import Foundation

/// Minimal LLM operation the enrichment stages need, so IngestKit stays MLX-free and testable.
/// The app adapts a TextEngine to this (same pattern as EngineArtifactLLM).
public protocol EnrichmentLLM: Sendable {
    func complete(system: String, user: String) async throws -> String
}

/// Generates a 1-2 sentence Vietnamese contextual prefix for a chunk (Anthropic Contextual
/// Retrieval). The prefix situates the chunk within its document/section so its embedding carries
/// context. Idempotent at the coordinator level (skip chunks that already have a prefix).
public struct ContextualPrefixer: Sendable {
    private let llm: any EnrichmentLLM
    public init(llm: any EnrichmentLLM) { self.llm = llm }

    private static let system = """
    You write a SHORT context note (1-2 câu, tiếng Việt) that situates a text chunk within its
    document, so the note + chunk can be embedded together for retrieval. Say what section/topic
    the chunk belongs to and what it is about. Output ONLY the note, no preamble, no quotes.
    """

    /// Produce the prefix for `chunkText` given optional document title + section title.
    public func prefix(chunkText: String, documentTitle: String?, sectionTitle: String?) async throws -> String {
        let context = [documentTitle.map { "Tài liệu: \($0)" }, sectionTitle.map { "Mục: \($0)" }]
            .compactMap { $0 }.joined(separator: "\n")
        let user = "\(context.isEmpty ? "" : context + "\n")Đoạn văn:\n\(chunkText)"
        let out = try await llm.complete(system: Self.system, user: user)
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// A section grouping produced by the summarizer: contiguous chunk range + a short summary.
public struct SectionGroup: Equatable, Sendable {
    public let title: String
    public let summary: String
    public let startChunk: Int
    public let endChunk: Int
    public init(title: String, summary: String, startChunk: Int, endChunk: Int) {
        self.title = title
        self.summary = summary
        self.startChunk = startChunk
        self.endChunk = endChunk
    }
}

/// Groups a source's chunks into 3-8 contiguous topical sections with 1-2 sentence VN summaries
/// (StudentUtils §6a/6b). Tolerant JSON parse; validates contiguous full coverage (no gaps/
/// overlaps) and returns nil on unrecoverable output so the coordinator can skip summaries.
public struct SectionSummarizer: Sendable {
    private let llm: any EnrichmentLLM
    public init(llm: any EnrichmentLLM) { self.llm = llm }

    private static let system = """
    You are given a document as an ordered list of numbered chunks. Group CONSECUTIVE chunks into
    3-8 topical sections. Output ONLY a JSON array, no prose, no code fences:
    [{"title":"…","summary":"…","startChunk":0,"endChunk":2}, …]
    Rules: sections contiguous, in order, together cover EVERY chunk from 0 to last with no gaps or
    overlaps. Title by topic; summarise in 1-2 câu tiếng Việt grounded in the chunks.
    """

    public func summarize(chunkTexts: [String]) async throws -> [SectionGroup]? {
        guard !chunkTexts.isEmpty else { return nil }
        let numbered = chunkTexts.enumerated().map { "[\($0.offset)] \($0.element)" }.joined(separator: "\n")
        let raw = try await llm.complete(system: Self.system, user: numbered)
        guard let groups = Self.parse(raw) else { return nil }
        return Self.validate(groups, chunkCount: chunkTexts.count) ? groups : Self.repair(groups, chunkCount: chunkTexts.count)
    }

    static func parse(_ raw: String) -> [SectionGroup]? {
        let cleaned = stripFences(raw)
        guard let start = cleaned.firstIndex(of: "["), let end = cleaned.lastIndex(of: "]"), start < end,
              let data = String(cleaned[start...end]).data(using: .utf8) else { return nil }
        struct Row: Decodable { let title: String; let summary: String; let startChunk: Int; let endChunk: Int }
        guard let rows = try? JSONDecoder().decode([Row].self, from: data) else { return nil }
        return rows.map { SectionGroup(title: $0.title, summary: $0.summary, startChunk: $0.startChunk, endChunk: $0.endChunk) }
    }

    /// Contiguous, ordered, covers [0, count) with no gaps/overlaps.
    static func validate(_ groups: [SectionGroup], chunkCount: Int) -> Bool {
        guard !groups.isEmpty else { return false }
        var expected = 0
        for g in groups {
            guard g.startChunk == expected, g.endChunk >= g.startChunk, g.endChunk < chunkCount else { return false }
            expected = g.endChunk + 1
        }
        return expected == chunkCount
    }

    /// Best-effort repair: clamp/patch ranges into a valid contiguous cover, preserving titles.
    static func repair(_ groups: [SectionGroup], chunkCount: Int) -> [SectionGroup]? {
        guard !groups.isEmpty else { return nil }
        var out: [SectionGroup] = []
        var cursor = 0
        for (i, g) in groups.enumerated() {
            guard cursor < chunkCount else { break }
            let isLast = i == groups.count - 1
            let end = isLast ? chunkCount - 1 : max(cursor, min(g.endChunk, chunkCount - 1))
            out.append(SectionGroup(title: g.title, summary: g.summary, startChunk: cursor, endChunk: max(cursor, end)))
            cursor = max(cursor, end) + 1
        }
        if let last = out.last, last.endChunk < chunkCount - 1 {
            out[out.count - 1] = SectionGroup(title: last.title, summary: last.summary,
                                              startChunk: last.startChunk, endChunk: chunkCount - 1)
        }
        return validate(out, chunkCount: chunkCount) ? out : nil
    }

    private static func stripFences(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("```") {
            if let nl = t.firstIndex(of: "\n") { t = String(t[t.index(after: nl)...]) }
            if let fence = t.range(of: "```", options: .backwards) { t = String(t[..<fence.lowerBound]) }
        }
        return t
    }
}
