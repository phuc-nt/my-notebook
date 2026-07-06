import SwiftUI
import NotebookCore

/// Browse & resume any chat session in a notebook: recency-ordered list, search by title OR
/// message content (VN diacritic-folded), tap to resume via the caller's drain-safe switch.
struct SessionBrowserView: View {
    let notebook: Notebook
    let onResume: (ChatSession) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var sessions: [ChatSession] {
        let all = notebook.orderedSessions
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return all }
        let needle = q.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        return all.filter { s in
            if s.title.folded.contains(needle) { return true }
            // Content search: any message text matches.
            return s.messages.contains { $0.text.folded.contains(needle) }
        }
    }

    var body: some View {
        NavigationStack {
            List(sessions) { s in
                Button {
                    onResume(s); dismiss()
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.title).font(.headline)
                        if let last = s.messages.max(by: { $0.createdAt < $1.createdAt }) {
                            Text(last.text).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Text(s.lastActivity, format: .relative(presentation: .named))
                            .font(.caption2).foregroundStyle(.tertiary)
                    }
                }
                .buttonStyle(.plain)
            }
            .searchable(text: $query, prompt: "Tìm trò chuyện hoặc nội dung")
            .navigationTitle("Tất cả trò chuyện")
            .overlay {
                if sessions.isEmpty {
                    ContentUnavailableView("Không tìm thấy", systemImage: "magnifyingglass",
                                           description: Text("Thử từ khoá khác."))
                }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Đóng") { dismiss() } } }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 460)
        #endif
    }
}

private extension String {
    /// Diacritic + case folded for VN-insensitive search.
    var folded: String { folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil) }
}
