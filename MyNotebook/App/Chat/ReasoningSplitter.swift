import Foundation

/// Splits a reasoning-model answer into its hidden <think> block and the user-facing body.
/// Qwen3-class models emit "<think>…</think>" before the actual answer. We keep the reasoning
/// (shown collapsed) but must never let it leak into the displayed answer or citation parsing.
enum ReasoningSplitter {
    /// The reasoning text between <think> and </think>, or nil if none.
    static func reasoning(_ text: String) -> String? {
        guard let range = thinkRange(text) else { return nil }
        let inner = text[range.openEnd..<range.closeStart]
        let trimmed = inner.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// The answer with the <think>…</think> block removed (or the whole text if none). Also handles
    /// an unclosed <think> (streaming, or model forgot to close): everything after <think> is
    /// treated as reasoning until a close appears.
    static func answerBody(_ text: String) -> String {
        if let range = thinkRange(text) {
            let before = text[text.startIndex..<range.openStart]
            let after = text[range.closeEnd...]
            return (String(before) + String(after)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        // Unclosed <think>: hide everything from the tag onward (reasoning still streaming).
        if let open = text.range(of: "<think>") {
            return String(text[text.startIndex..<open.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text
    }

    private struct ThinkRange {
        let openStart: String.Index, openEnd: String.Index
        let closeStart: String.Index, closeEnd: String.Index
    }

    private static func thinkRange(_ text: String) -> ThinkRange? {
        guard let open = text.range(of: "<think>"),
              let close = text.range(of: "</think>", range: open.upperBound..<text.endIndex) else { return nil }
        return ThinkRange(openStart: open.lowerBound, openEnd: open.upperBound,
                          closeStart: close.lowerBound, closeEnd: close.upperBound)
    }
}
