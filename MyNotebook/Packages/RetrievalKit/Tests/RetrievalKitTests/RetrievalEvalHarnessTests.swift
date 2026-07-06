import Foundation
import Testing
@testable import RetrievalKit

struct RetrievalEvalHarnessTests {
    private func span(_ doc: String, _ a: Int, _ b: Int) -> RetrievedSpan { RetrievedSpan(doc: doc, charStart: a, charEnd: b) }
    private func gold(_ doc: String, _ a: Int, _ b: Int) -> GoldSpan { GoldSpan(doc: doc, charStart: a, charEnd: b) }

    @Test func hitRequiresSameDocument() {
        #expect(!RetrievalEvalHarness.isHit(span("A", 0, 100), gold("B", 0, 100)))
    }

    @Test func hitOnFullContainment() {
        // chunk fully contains the gold span → hit regardless of ratio.
        #expect(RetrievalEvalHarness.isHit(span("A", 0, 1000), gold("A", 400, 420)))
    }

    @Test func hitOnHalfOverlap() {
        // gold [100,200); chunk [150,300) overlaps 50 of 100 = 0.5 → hit.
        #expect(RetrievalEvalHarness.isHit(span("A", 150, 300), gold("A", 100, 200)))
    }

    @Test func missOnBelowThresholdOverlap() {
        // gold [100,200); chunk [180,300) overlaps 20 of 100 = 0.2 → miss.
        #expect(!RetrievalEvalHarness.isHit(span("A", 180, 300), gold("A", 100, 200)))
    }

    @Test func recallAt3HitsWithinTopK() {
        let retrieved = [span("A", 0, 10), span("A", 500, 600), span("A", 100, 200)]
        // gold at [120,180) hit by the 3rd chunk (index 2) → within k=3.
        #expect(RetrievalEvalHarness.recallAtK(retrieved, gold: [gold("A", 120, 180)], k: 3) == 1)
        // but not within k=2.
        #expect(RetrievalEvalHarness.recallAtK(retrieved, gold: [gold("A", 120, 180)], k: 2) == 0)
    }

    @Test func mrrIsReciprocalOfFirstHitRank() {
        let retrieved = [span("A", 0, 10), span("A", 100, 200), span("A", 300, 400)]
        // first hit at index 1 → RR = 1/2.
        #expect(abs(RetrievalEvalHarness.reciprocalRank(retrieved, gold: [gold("A", 120, 180)]) - 0.5) < 1e-9)
    }

    @Test func evaluateExcludesRefusalQueries() {
        let queries = [
            EvalQuery(id: "q1", question: "?", language: "vi", kind: "factoid",
                      relevant: [gold("A", 0, 50)], expectRefusal: false),
            EvalQuery(id: "q2", question: "?", language: "vi", kind: "factoid",
                      relevant: [], expectRefusal: true),
        ]
        let m = RetrievalEvalHarness.evaluate(queries) { _ in [span("A", 0, 50)] }
        #expect(m.queryCount == 1)       // refusal query excluded
        #expect(m.recallAt3 == 1)
    }
}
