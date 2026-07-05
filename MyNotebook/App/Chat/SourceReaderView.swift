import SwiftUI
import NotebookCore

/// Opens a source and scrolls to a cited passage, highlighting the range. For a chunk citation
/// the caller passes the chunk's `charStart..charEnd`; for a section, the section's full span.
/// Deleted target → the caller shows a disabled state instead of presenting this.
struct SourceReaderView: View {
    let sourceTitle: String
    let fullText: String
    let highlight: Range<Int>?   // UTF-16 offsets; clamped to grapheme boundaries for display

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                Text(attributed)
                    .textSelection(.enabled)
                    .padding()
                    .id("passage")
            }
            .onAppear {
                if highlight != nil {
                    withAnimation { proxy.scrollTo("passage", anchor: .center) }
                }
            }
        }
        .navigationTitle(sourceTitle)
    }

    /// Build an AttributedString with the cited range highlighted. Offsets are UTF-16; we map to
    /// String indices safely (clamping so a mid-grapheme offset never crashes).
    private var attributed: AttributedString {
        var attr = AttributedString(fullText)
        guard let highlight else { return attr }
        let utf16 = fullText.utf16
        // Clamp offsets into range.
        let lo = min(max(highlight.lowerBound, 0), utf16.count)
        let hi = min(max(highlight.upperBound, lo), utf16.count)
        guard let startU16 = utf16.index(utf16.startIndex, offsetBy: lo, limitedBy: utf16.endIndex),
              let endU16 = utf16.index(utf16.startIndex, offsetBy: hi, limitedBy: utf16.endIndex),
              let start = String.Index(startU16, within: fullText),
              let end = String.Index(endU16, within: fullText),
              start <= end,
              let lower = AttributedString.Index(start, within: attr),
              let upper = AttributedString.Index(end, within: attr) else {
            return attr
        }
        attr[lower..<upper].backgroundColor = .yellow.opacity(0.5)
        return attr
    }
}
