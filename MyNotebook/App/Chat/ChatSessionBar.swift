import SwiftUI
import NotebookCore

/// A compact bar above the chat surface: pick the active session, start a new one, rename or
/// delete. Sessions are ordered oldest-first (ChatSession has no updatedAt). Kept dumb — all
/// mutation flows through the parent's callbacks so drain-before-swap/delete stays in one place.
struct ChatSessionBar: View {
    let notebook: Notebook
    let selected: ChatSession?
    let onSelect: (ChatSession) -> Void
    let onNew: () -> Void
    let onRename: (ChatSession, String) -> Void
    let onDelete: (ChatSession) -> Void

    @State private var renaming: ChatSession?
    @State private var renameText = ""
    @State private var confirmingDelete: ChatSession?

    private var sessions: [ChatSession] { notebook.orderedSessions }

    var body: some View {
        HStack(spacing: 8) {
            Menu {
                ForEach(sessions) { s in
                    Button {
                        onSelect(s)
                    } label: {
                        Label(s.title, systemImage: s.id == selected?.id ? "checkmark" : "bubble.left")
                    }
                }
                if !sessions.isEmpty { Divider() }
                Button { onNew() } label: { Label("Trò chuyện mới", systemImage: "plus") }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "bubble.left.and.text.bubble.right")
                    Text(selected?.title ?? "Trò chuyện").lineLimit(1)
                    Image(systemName: "chevron.down").font(.caption2)
                }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Spacer()

            if let selected {
                Button {
                    renameText = selected.title; renaming = selected
                } label: { Image(systemName: "pencil") }
                    .help("Đổi tên")
                Button(role: .destructive) {
                    confirmingDelete = selected
                } label: { Image(systemName: "trash") }
                    .help("Xoá trò chuyện")
                    .disabled(sessions.count <= 1)   // keep at least one session
            }
            Button { onNew() } label: { Image(systemName: "square.and.pencil") }
                .help("Trò chuyện mới")
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .buttonStyle(.borderless)
        .alert("Đổi tên trò chuyện", isPresented: Binding(get: { renaming != nil },
                                                          set: { if !$0 { renaming = nil } })) {
            TextField("Tên", text: $renameText)
            Button("Lưu") { if let r = renaming { onRename(r, renameText) }; renaming = nil }
            Button("Huỷ", role: .cancel) { renaming = nil }
        }
        .confirmationDialog("Xoá trò chuyện này? Không thể hoàn tác.",
                            isPresented: Binding(get: { confirmingDelete != nil },
                                                 set: { if !$0 { confirmingDelete = nil } }),
                            titleVisibility: .visible) {
            Button("Xoá", role: .destructive) { if let d = confirmingDelete { onDelete(d) }; confirmingDelete = nil }
            Button("Huỷ", role: .cancel) { confirmingDelete = nil }
        }
    }
}
