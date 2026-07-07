import SwiftUI

/// Renders a grounded answer as SwiftUI Text with tappable `[N]` citation markers. Native render
/// (no WebView) — the plan's documented fallback; math/tables render as plain markdown for MVP,
/// with a WebView path reserved for later. Because the LLM answer is untrusted, this path never
/// interprets HTML/script — SwiftUI `Text` renders inert markdown only.
public struct AnswerTextRenderer {

    /// A rendered segment: plain text or a tappable citation marker bound to source number(s).
    public enum Segment: Equatable {
        case text(String)
        case citation(display: String, numbers: [Int])
    }

    /// Split `answer` into ordered segments, extracting `[N]`/`[1,3]` markers as tappable pieces.
    public static func segments(_ answer: String) -> [Segment] {
        let markers = CitationParser.markers(in: answer)
        guard !markers.isEmpty else { return [.text(answer)] }

        var out: [Segment] = []
        var cursor = answer.startIndex
        for m in markers.sorted(by: { $0.range.lowerBound < $1.range.lowerBound }) {
            if cursor < m.range.lowerBound {
                out.append(.text(String(answer[cursor..<m.range.lowerBound])))
            }
            out.append(.citation(display: String(answer[m.range]), numbers: m.numbers))
            cursor = m.range.upperBound
        }
        if cursor < answer.endIndex {
            out.append(.text(String(answer[cursor...])))
        }
        return out
    }
}

/// SwiftUI view rendering an answer with tappable citations. Tapping a marker calls `onTapCitation`
/// with the first source number, which the chat view resolves to a source + offset.
struct AnswerView: View {
    let answer: String
    let onTapCitation: (Int) -> Void

    var body: some View {
        let segs = AnswerTextRenderer.segments(answer)
        let hasCitation = segs.contains { if case .citation = $0 { return true }; return false }
        if !hasCitation {
            // Fast path: no inline badges → a single Text wraps perfectly (SwiftUI handles it),
            // avoiding the flow layout that could clip long paragraphs.
            Text(markdownInline(answer))
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        } else {
            wrapped(segs)
        }
    }

    private func wrapped(_ segs: [AnswerTextRenderer.Segment]) -> some View {
        // Compose a flow of Text runs; citations are rendered as small tappable badges inline via
        // a wrapping layout. SwiftUI `Text` interpolation keeps everything inert (no HTML).
        WrappingHStack(segs) { seg in
            switch seg {
            case .text(let t):
                Text(markdownInline(t))
            case .citation(_, let numbers):
                Button {
                    if let first = numbers.first { onTapCitation(first) }
                } label: {
                    Text(numbers.map(String.init).joined(separator: ","))
                        .font(.caption2.bold())
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Capsule().fill(Color.accentColor.opacity(0.18)))
                        .foregroundStyle(Color.accentColor)
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// Render inline markdown (bold/italic/code) inertly; falls back to plain text on failure.
    private func markdownInline(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(s)
    }
}

/// Minimal wrapping horizontal layout so inline citation badges flow with text.
struct WrappingHStack<Data: RandomAccessCollection, Content: View>: View where Data.Element: Equatable {
    let data: Data
    let content: (Data.Element) -> Content
    init(_ data: Data, @ViewBuilder content: @escaping (Data.Element) -> Content) {
        self.data = data
        self.content = content
    }
    var body: some View {
        // For MVP simplicity, lay out as wrapped text using a Layout-free approach: a vertical
        // stack of the concatenated inline runs. SwiftUI's Text concatenation handles wrapping;
        // citation badges interrupt into separate views, so we use a simple flow.
        FlowLayout(spacing: 2) {
            ForEach(Array(data.enumerated()), id: \.offset) { _, element in
                content(element)
            }
        }
    }
}

/// A trivial flow layout (wraps children left-to-right). Sufficient for answer + inline badges.
struct FlowLayout: Layout {
    var spacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        // Propose the container width to each subview so a long Text WRAPS internally instead of
        // measuring as one endless line (which overflowed the chat bubble and clipped text).
        let cap = ProposedViewSize(width: maxWidth == .infinity ? nil : maxWidth, height: nil)
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for sv in subviews {
            let size = sv.sizeThatFits(cap)
            if x + size.width > maxWidth, x > 0 {
                x = 0; y += rowHeight + spacing; rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth == .infinity ? x : maxWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let maxWidth = bounds.width
        let cap = ProposedViewSize(width: maxWidth, height: nil)
        var x: CGFloat = bounds.minX, y: CGFloat = bounds.minY, rowHeight: CGFloat = 0
        for sv in subviews {
            let size = sv.sizeThatFits(cap)
            if x + size.width > bounds.minX + maxWidth, x > bounds.minX {
                x = bounds.minX; y += rowHeight + spacing; rowHeight = 0
            }
            sv.place(at: CGPoint(x: x, y: y), proposal: cap)
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
