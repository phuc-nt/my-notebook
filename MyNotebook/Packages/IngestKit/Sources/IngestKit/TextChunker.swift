import Foundation

/// A chunk produced by the chunker, carrying offsets back into the original full text so
/// citations can scroll-to-passage. Offsets are UTF-16 code-unit indices into the source
/// `fullText` (matching how the reader will locate ranges).
public struct ChunkSpan: Equatable, Sendable {
    public let text: String
    public let charStart: Int
    public let charEnd: Int
    public let orderIndex: Int
    public let sectionTitle: String?

    public init(text: String, charStart: Int, charEnd: Int, orderIndex: Int, sectionTitle: String?) {
        self.text = text
        self.charStart = charStart
        self.charEnd = charEnd
        self.orderIndex = orderIndex
        self.sectionTitle = sectionTitle
    }
}

/// Token counting is provided by the LLM layer (real tokenizer). When no model is installed,
/// the chunker falls back to a char-approximation (~4 chars/token) and the source is marked
/// `approxChunked` — offsets stay valid, only enrichment is deferred (never re-chunked).
public protocol TokenCounting: Sendable {
    func countTokens(_ text: String) -> Int
}

/// Char-approximation counter used when no model tokenizer is available yet.
public struct ApproxTokenCounter: TokenCounting {
    public let charsPerToken: Double
    public init(charsPerToken: Double = 4.0) { self.charsPerToken = charsPerToken }
    public func countTokens(_ text: String) -> Int {
        max(1, Int((Double(text.count) / charsPerToken).rounded(.up)))
    }
}

/// Splits text into overlapping, offset-preserving chunks, preferring paragraph/sentence
/// boundaries. Invariants (property-tested): every character of the input is covered by at least
/// one chunk, offsets are monotonic non-decreasing by orderIndex, and no chunk splits a grapheme.
public struct TextChunker: Sendable {
    public let targetTokens: Int
    public let overlapRatio: Double
    private let counter: any TokenCounting

    public init(targetTokens: Int = 800, overlapRatio: Double = 0.15, counter: any TokenCounting = ApproxTokenCounter()) {
        self.targetTokens = targetTokens
        self.overlapRatio = min(max(overlapRatio, 0), 0.9)
        self.counter = counter
    }

    /// Chunk `fullText`. Boundaries prefer paragraph breaks (\n\n), then sentence enders, then a
    /// hard token cap. Overlap re-includes the tail of the previous chunk for context continuity.
    ///
    /// `charStart/charEnd` are UTF-16 code-unit offsets into `fullText`. They are grapheme-aligned
    /// at emit here, but a consumer that indexes `fullText.utf16` directly (scroll-to-passage)
    /// must clamp to grapheme boundaries — an offset may fall between the UTF-16 units of a
    /// combining/ZWJ sequence.
    public func chunk(_ fullText: String, sectionTitle: String? = nil) -> [ChunkSpan] {
        guard !fullText.isEmpty else { return [] }

        // Work on Character indices to never split a grapheme; map to UTF-16 offsets at emit.
        let chars = Array(fullText)
        let total = chars.count

        // Prefix sum of per-Character UTF-16 lengths → O(1) offset lookup (was O(n) per emit).
        var utf16Prefix = [Int](repeating: 0, count: total + 1)
        for i in 0..<total { utf16Prefix[i + 1] = utf16Prefix[i] + String(chars[i]).utf16.count }

        var spans: [ChunkSpan] = []
        var start = 0
        var order = 0
        let overlapChars = Int(Double(targetTokens) * Double(4) * overlapRatio) // approx chars

        while start < total {
            var end = advanceToTokenCap(chars: chars, from: start)
            end = preferBoundary(chars: chars, from: start, hardEnd: end)
            let slice = String(chars[start..<end])
            spans.append(ChunkSpan(text: slice, charStart: utf16Prefix[start], charEnd: utf16Prefix[end],
                                   orderIndex: order, sectionTitle: sectionTitle))
            order += 1
            if end >= total { break }
            // Advance with overlap, but always make forward progress.
            start = max(start + 1, end - overlapChars)
        }
        return spans
    }

    // MARK: - internals

    private func advanceToTokenCap(chars: [Character], from start: Int) -> Int {
        // Grow a window until the token estimate reaches targetTokens or we hit the end.
        var end = min(chars.count, start + 1)
        // Coarse expansion by chars, checking token count periodically for efficiency.
        let step = max(1, targetTokens) // chars per probe step (coarse)
        while end < chars.count {
            let candidate = min(chars.count, end + step)
            let text = String(chars[start..<candidate])
            if counter.countTokens(text) >= targetTokens {
                // Binary-narrow to the token cap within [end, candidate].
                var lo = end, hi = candidate
                while lo < hi {
                    let mid = (lo + hi) / 2
                    if counter.countTokens(String(chars[start..<mid])) >= targetTokens {
                        hi = mid
                    } else {
                        lo = mid + 1
                    }
                }
                return max(start + 1, lo)
            }
            end = candidate
        }
        return chars.count
    }

    /// Nudge `hardEnd` back to the nearest preferred boundary (paragraph > sentence) within a
    /// small look-back window, so chunks don't cut mid-sentence when avoidable.
    private func preferBoundary(chars: [Character], from start: Int, hardEnd: Int) -> Int {
        guard hardEnd < chars.count else { return hardEnd }
        let window = min(hardEnd - start - 1, 200)
        guard window > 0 else { return hardEnd }
        let lowest = hardEnd - window

        // Prefer a paragraph break "\n\n".
        var i = hardEnd - 1
        while i > lowest {
            if chars[i] == "\n" && i - 1 >= start && chars[i - 1] == "\n" {
                return i + 1
            }
            i -= 1
        }
        // Else prefer a sentence ender followed by whitespace.
        i = hardEnd - 1
        while i > lowest {
            if (chars[i] == "." || chars[i] == "!" || chars[i] == "?" || chars[i] == "\n"),
               i + 1 < chars.count, chars[i + 1] == " " || chars[i + 1] == "\n" {
                return i + 1
            }
            i -= 1
        }
        return hardEnd
    }

}
