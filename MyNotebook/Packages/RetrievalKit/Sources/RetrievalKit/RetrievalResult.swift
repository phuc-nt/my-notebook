import Foundation

/// A retrieved target the answer can cite. Red-team F5: overview answers cite section summaries,
/// which are not chunks — so the target is polymorphic, and the numbering assigned here is what
/// the `[N]` markers reference. The app maps these back to the polymorphic Citation in Phase 6.
public enum RetrievedTarget: Equatable, Sendable {
    /// A chunk: cite → scroll to `charStart` in the source.
    case chunk(chunkID: String, number: Int, sectionTitle: String?, text: String, charStart: Int)
    /// A section summary: cite → scroll to the section's first chunk charStart, highlight span.
    case section(sectionID: String, number: Int, title: String, summary: String, firstChunkCharStart: Int)

    public var number: Int {
        switch self {
        case .chunk(_, let n, _, _, _): return n
        case .section(_, let n, _, _, _): return n
        }
    }

    /// Text used in the grounded-answer prompt's numbered source block.
    public var promptText: String {
        switch self {
        case .chunk(_, _, let section, let text, _):
            return section.map { "Section: \($0)\n\(text)" } ?? text
        case .section(_, _, let title, let summary, _):
            return "Section: \(title)\n\(summary)"
        }
    }
}

/// The full retrieval output consumed by the answer layer (Phase 6). Carries the classification so
/// Phase 6 does NOT re-call the router (red-team: single classify call).
public struct RetrievalResult: Sendable {
    public let classification: QueryClassification
    public let targets: [RetrievedTarget]
    public init(classification: QueryClassification, targets: [RetrievedTarget]) {
        self.classification = classification
        self.targets = targets
    }
}

/// Fits chosen targets into the model's context window with headroom for the answer. Truncation
/// rule: drop the lowest-ranked target first, never mid-target (citation offsets must stay valid).
public struct TokenBudgeter: Sendable {
    public let contextWindow: Int
    public let answerHeadroom: Int
    public let scaffoldTokens: Int

    public init(contextWindow: Int, answerHeadroom: Int = 512, scaffoldTokens: Int = 256) {
        self.contextWindow = contextWindow
        self.answerHeadroom = answerHeadroom
        self.scaffoldTokens = scaffoldTokens
    }

    /// Given targets (best-first) and a token-count function, return the prefix that fits.
    /// `countTokens` is sync here for testability; callers precompute counts off the hot path.
    public func fit(_ targets: [RetrievedTarget], countTokens: (String) -> Int) -> [RetrievedTarget] {
        let budget = contextWindow - answerHeadroom - scaffoldTokens
        guard budget > 0 else { return [] }
        var used = 0
        var kept: [RetrievedTarget] = []
        for t in targets {
            let cost = countTokens(t.promptText)
            if used + cost > budget { break }   // drop this and all lower-ranked (never split)
            used += cost
            kept.append(t)
        }
        return kept
    }
}
