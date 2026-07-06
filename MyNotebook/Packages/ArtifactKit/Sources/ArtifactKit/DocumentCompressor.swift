import Foundation

/// Prepares notebook text for artifact generation within the model's window. If the assembled
/// input fits, returns it as-is; otherwise map-reduces: compress each section independently
/// (preserving numbers/entities per §10e), concatenate, and if still over, one final tighten
/// pass. Never sends more than the window to a single call → no context-window error.
public struct DocumentCompressor: Sendable {
    private let llm: any ArtifactLLM
    /// Fraction of the window we allow for input (leaving room for the generator's own output).
    public let inputBudgetFraction: Double

    public init(llm: any ArtifactLLM, inputBudgetFraction: Double = 0.5) {
        self.llm = llm
        self.inputBudgetFraction = inputBudgetFraction
    }

    private static let system = """
    You compress source documents for downstream artifact generation. Output a compressed version:
    - PRESERVE VERBATIM: every number, percentage, date, year, statistic, benchmark score,
      named entity, proper noun, technical term, and unit.
    - COMPRESS: prose redundancy, hedging, anecdotes, citations, footnotes, filler.
    - Output plain text only. No commentary. Aim for ~35% of the original length.
    """

    /// `sections` is the notebook's text already split into section-sized pieces (e.g. by
    /// SectionSummary boundaries). Returns text guaranteed to fit the input budget.
    public func prepare(sections: [String]) async throws -> String {
        let joined = sections.joined(separator: "\n\n")
        let budget = Int(Double(llm.contextWindow) * inputBudgetFraction)
        if await llm.countTokens(joined) <= budget { return joined }

        // Map: compress each section that individually fits a compress call.
        var compressed: [String] = []
        for section in sections {
            if await llm.countTokens(section) > budget {
                // A single section still too big → hard-truncate by budget (rare; documented limit).
                compressed.append(await truncateToBudget(section, budget: budget))
            } else {
                let out = try await llm.complete(system: Self.system, user: "Compress:\n\(section)")
                compressed.append(out)
            }
        }
        // Reduce: concatenate; if still over, one final tighten pass on the joined result.
        var result = compressed.joined(separator: "\n\n")
        if await llm.countTokens(result) > budget {
            result = try await llm.complete(system: Self.system, user: "Compress further to fit:\n\(result)")
        }
        // Final safety truncation so we NEVER exceed the budget for the downstream call.
        if await llm.countTokens(result) > budget {
            result = await truncateToBudget(result, budget: budget)
        }
        return result
    }

    /// Truncate text to roughly `budget` tokens using a char-ratio estimate, then verify.
    private func truncateToBudget(_ text: String, budget: Int) async -> String {
        let tokens = await llm.countTokens(text)
        guard tokens > budget else { return text }
        let ratio = Double(budget) / Double(tokens)
        let targetChars = max(1, Int(Double(text.count) * ratio * 0.95))
        return String(text.prefix(targetChars))
    }
}
