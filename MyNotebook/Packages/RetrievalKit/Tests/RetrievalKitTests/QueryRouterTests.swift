import Foundation
import Testing
@testable import RetrievalKit

struct QueryClassificationParserTests {
    @Test func parsesCleanJSON() {
        let c = QueryClassificationParser.parse(#"{"kind":"factoid","depth":"brief","format":"prose"}"#)
        #expect(c.kind == .factoid)
        #expect(c.depth == .brief)
    }

    @Test func stripsCodeFences() {
        let raw = "```json\n{\"kind\":\"enumeration\",\"depth\":\"standard\",\"format\":\"bullets\"}\n```"
        let c = QueryClassificationParser.parse(raw)
        #expect(c.kind == .enumeration)
        #expect(c.format == .bullets)
    }

    @Test func extractsJSONAmidProse() {
        let raw = "Here is the classification: {\"kind\":\"comparison\",\"depth\":\"deep\",\"format\":\"table\"} done."
        let c = QueryClassificationParser.parse(raw)
        #expect(c.kind == .comparison)
        #expect(c.format == .table)
    }

    @Test func overviewForcesDeep() {
        let c = QueryClassificationParser.parse(#"{"kind":"overview","depth":"brief","format":"prose"}"#)
        #expect(c.depth == .deep)          // overview must be deep regardless of model output
        #expect(c.usesOverviewPath)
    }

    @Test func malformedFallsBackNeverCrashes() {
        #expect(QueryClassificationParser.parse("not json at all") == .fallback)
        #expect(QueryClassificationParser.parse("") == .fallback)
        #expect(QueryClassificationParser.parse("{unterminated") == .fallback)
    }

    @Test func parsesParts() {
        let c = QueryClassificationParser.parse(#"{"kind":"other","depth":"standard","format":"prose","parts":["A?","B?",""]}"#)
        #expect(c.parts == ["A?", "B?"])   // empty part filtered
    }
}

struct SearchExpansionParserTests {
    @Test func parsesFusedRewriteAndHyDE() {
        let raw = #"{"search_query":"thủ tục hành chính","hypothetical":"Thủ tục gồm các bước..."}"#
        let e = SearchExpansionParser.parse(raw, fallbackQuery: "x")
        #expect(e.searchQuery == "thủ tục hành chính")
        #expect(e.hypothetical.hasPrefix("Thủ tục"))
    }

    @Test func fallsBackToRawQuery() {
        let e = SearchExpansionParser.parse("garbage", fallbackQuery: "câu hỏi gốc")
        #expect(e.searchQuery == "câu hỏi gốc")
        #expect(e.hypothetical.isEmpty)
    }
}

struct TokenBudgeterTests {
    private func chunk(_ id: String, _ n: Int, _ text: String) -> RetrievedTarget {
        .chunk(chunkID: id, number: n, sectionTitle: nil, text: text, charStart: 0)
    }

    @Test func keepsHighestRankedThatFit() {
        let b = TokenBudgeter(contextWindow: 100, answerHeadroom: 10, scaffoldTokens: 10) // budget 80
        let targets = [chunk("a", 1, "aaaa"), chunk("b", 2, "bbbb"), chunk("c", 3, "cccc")]
        // Each promptText costs "len" tokens via our fake counter.
        let kept = b.fit(targets) { $0.count }
        #expect(kept.count == 3)   // 4+4+4 = 12 < 80
    }

    @Test func dropsLowestRankedWhenOverBudget_neverSplits() {
        let b = TokenBudgeter(contextWindow: 30, answerHeadroom: 5, scaffoldTokens: 5) // budget 20
        let targets = [chunk("a", 1, String(repeating: "x", count: 12)),
                       chunk("b", 2, String(repeating: "y", count: 12))]
        let kept = b.fit(targets) { $0.count }
        #expect(kept.map(\.number) == [1])   // first fits (12<=20), second would exceed → dropped whole
    }

    @Test func zeroBudgetKeepsNothing() {
        let b = TokenBudgeter(contextWindow: 10, answerHeadroom: 10, scaffoldTokens: 10)
        #expect(b.fit([chunk("a", 1, "x")]) { $0.count }.isEmpty)
    }
}
