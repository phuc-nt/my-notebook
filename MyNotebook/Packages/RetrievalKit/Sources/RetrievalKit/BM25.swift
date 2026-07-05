import Foundation
import NaturalLanguage

/// Vietnamese-aware term strategy for BM25. Red-team finding: diacritic folding collapses tones
/// (mà/má/mã → ma) and NLTokenizer(.word) yields *syllables* not multi-syllable words. The
/// winning strategy is a MEASURED decision (Phase 5 bake-off); this type makes the strategy
/// pluggable so the bake-off can compare them on the labeled corpus rather than assuming one.
public enum TermStrategy: Sendable {
    /// Lowercased, diacritics preserved (default — safest for a tonal language).
    case unfolded
    /// Lowercased + diacritics folded (higher recall, lower precision — for comparison).
    case folded
    /// Syllable bigrams over unfolded tokens (approximates multi-syllable VN words).
    case bigram
}

/// Tokenizes text into BM25 terms using `NLTokenizer` (word unit) with the chosen strategy.
public struct VietnameseTokenizer: Sendable {
    public let strategy: TermStrategy
    public init(strategy: TermStrategy = .unfolded) { self.strategy = strategy }

    public func terms(_ text: String) -> [String] {
        let tokens = wordTokens(text)
        switch strategy {
        case .unfolded:
            return tokens
        case .folded:
            return tokens.map { fold($0) }
        case .bigram:
            guard tokens.count > 1 else { return tokens }
            var out: [String] = []
            out.reserveCapacity(tokens.count - 1)
            for i in 0..<(tokens.count - 1) { out.append(tokens[i] + "_" + tokens[i + 1]) }
            return out
        }
    }

    private func wordTokens(_ text: String) -> [String] {
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = text
        var result: [String] = []
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            let tok = text[range].lowercased()
            if !tok.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                result.append(tok)
            }
            return true
        }
        return result
    }

    private func fold(_ s: String) -> String {
        // Strip diacritics (á→a, đ handled by removing combining marks; keep base letters).
        s.folding(options: [.diacriticInsensitive], locale: Locale(identifier: "vi_VN"))
    }
}

/// Okapi BM25 over an in-memory corpus of documents (chunk enriched-texts). Pure, deterministic,
/// fully unit-testable. Scoring is standard BM25 with k1/b defaults.
public struct BM25Index: Sendable {
    public let k1: Double
    public let b: Double
    private let tokenizer: VietnameseTokenizer

    // Per-document term frequencies + lengths, and corpus document frequencies.
    private var docTerms: [[String: Int]] = []
    private var docLengths: [Int] = []
    private var docFreq: [String: Int] = [:]
    private var avgDocLength: Double = 0

    public init(strategy: TermStrategy = .unfolded, k1: Double = 1.5, b: Double = 0.75) {
        self.tokenizer = VietnameseTokenizer(strategy: strategy)
        self.k1 = k1
        self.b = b
    }

    public var count: Int { docLengths.count }

    /// Add a document; returns its index (used as the doc id for scoring).
    @discardableResult
    public mutating func add(_ text: String) -> Int {
        let terms = tokenizer.terms(text)
        var tf: [String: Int] = [:]
        for t in terms { tf[t, default: 0] += 1 }
        for t in tf.keys { docFreq[t, default: 0] += 1 }
        docTerms.append(tf)
        docLengths.append(terms.count)
        recomputeAverage()
        return docTerms.count - 1
    }

    private mutating func recomputeAverage() {
        guard !docLengths.isEmpty else { avgDocLength = 0; return }
        avgDocLength = Double(docLengths.reduce(0, +)) / Double(docLengths.count)
    }

    /// Score all documents for `query`; returns (docIndex, score) sorted by score desc.
    public func search(_ query: String, limit: Int = 10) -> [(index: Int, score: Double)] {
        guard count > 0 else { return [] }
        let qTerms = Set(tokenizer.terms(query))
        let n = Double(count)
        var scores = Array(repeating: 0.0, count: count)

        for term in qTerms {
            guard let df = docFreq[term], df > 0 else { continue }
            // BM25 idf with +0.5 smoothing (non-negative variant).
            let idf = log(1.0 + (n - Double(df) + 0.5) / (Double(df) + 0.5))
            for d in 0..<count {
                guard let f = docTerms[d][term] else { continue }
                let tf = Double(f)
                let dl = Double(docLengths[d])
                let denom = tf + k1 * (1 - b + b * dl / max(avgDocLength, 1e-9))
                scores[d] += idf * (tf * (k1 + 1)) / denom
            }
        }

        return scores.enumerated()
            .map { (index: $0.offset, score: $0.element) }
            .filter { $0.score > 0 }
            .sorted { $0.score > $1.score }
            .prefix(limit)
            .map { $0 }
    }
}
