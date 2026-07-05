import Foundation
import Testing
@testable import IngestKit

struct TextChunkerTests {

    // Small target so tests exercise multi-chunk splitting on modest fixtures.
    private func chunker(target: Int = 20, overlap: Double = 0.15) -> TextChunker {
        TextChunker(targetTokens: target, overlapRatio: overlap, counter: ApproxTokenCounter())
    }

    @Test func emptyInputYieldsNoChunks() {
        #expect(chunker().chunk("").isEmpty)
    }

    @Test func offsetsAreValidAndMonotonic() {
        let text = String(repeating: "Câu văn tiếng Việt có dấu. ", count: 40)
        let spans = chunker().chunk(text)
        #expect(!spans.isEmpty)
        // order indices are 0..n monotonic
        for (i, s) in spans.enumerated() { #expect(s.orderIndex == i) }
        // charStart non-decreasing across chunks
        for i in 1..<spans.count { #expect(spans[i].charStart >= spans[i-1].charStart) }
        // each span's offsets are within bounds and start < end
        let utf16Len = text.utf16.count
        for s in spans {
            #expect(s.charStart >= 0)
            #expect(s.charEnd <= utf16Len)
            #expect(s.charStart < s.charEnd)
        }
    }

    @Test func coversEveryCharacter() {
        let text = String(repeating: "abcde fghij. ", count: 30)
        let spans = chunker().chunk(text)
        // The union of [charStart, charEnd) must cover [0, len). Because chunks overlap and are
        // emitted in order, coverage holds if consecutive chunks are contiguous or overlapping.
        let len = text.utf16.count
        var covered = 0
        for s in spans {
            #expect(s.charStart <= covered)   // no gap before this chunk
            covered = max(covered, s.charEnd)
        }
        #expect(covered == len)
    }

    @Test func overlapReincludesTail() {
        let text = String(repeating: "word ", count: 100)
        let spans = chunker(target: 20, overlap: 0.3).chunk(text)
        guard spans.count >= 2 else { return }  // need multiple chunks to have overlap
        // With overlap, chunk[i+1].charStart < chunk[i].charEnd (regions overlap).
        for i in 1..<spans.count {
            #expect(spans[i].charStart < spans[i-1].charEnd)
        }
    }

    @Test func vietnameseDiacriticsNotSplitMidGrapheme() {
        // Combining marks must never be split. Reconstructing spans must not corrupt characters.
        let text = String(repeating: "Nghiên cứu khoa học và ứng dụng thực tiễn. ", count: 20)
        let spans = chunker(target: 15).chunk(text)
        // Each span's text is a valid substring; re-slicing the original by offsets equals it.
        let utf16 = Array(text.utf16)
        for s in spans {
            let sub = String(decoding: utf16[s.charStart..<s.charEnd], as: UTF16.self)
            #expect(sub == s.text)  // offset round-trip is exact (no grapheme corruption)
        }
    }

    @Test func singleShortInputIsOneChunk() {
        let text = "Ngắn."
        let spans = chunker(target: 800).chunk(text)
        #expect(spans.count == 1)
        #expect(spans[0].charStart == 0)
        #expect(spans[0].charEnd == text.utf16.count)
        #expect(spans[0].text == text)
    }
}
