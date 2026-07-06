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
    var onBrowse: () -> Void = {}

    @State private var renaming: ChatSession?
    @State private var renameText = ""
    @State private var confirmingDelete: ChatSession?

    private var sessions: [ChatSession] { notebook.orderedSessions }

    var body: some View {
        HStack(spacing: 8) {
            // One menu: pick a session, and manage the current one — every action LABELED
            // (redesign principle 1; the old bar had three bare icon buttons).
            Menu {
                Section("Chuyển trò chuyện") {
                    ForEach(sessions) { s in
                        Button {
                            onSelect(s)
                        } label: {
                            Label(s.title, systemImage: s.id == selected?.id ? "checkmark" : "bubble.left")
                        }
                    }
                }
                Divider()
                Button { onBrowse() } label: { Label("Tất cả trò chuyện…", systemImage: "clock.arrow.circlepath") }
                if let selected {
                    Button {
                        renameText = selected.title; renaming = selected
                    } label: { Label("Đổi tên trò chuyện này", systemImage: "pencil") }
                    Button(role: .destructive) {
                        confirmingDelete = selected
                    } label: { Label("Xoá trò chuyện này", systemImage: "trash") }
                        .disabled(sessions.count <= 1)   // keep at least one session
                }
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

            Button { onNew() } label: { Label("Trò chuyện mới", systemImage: "square.and.pencil") }
                .labelStyle(.titleAndIcon)
                .buttonStyle(.bordered).controlSize(.small)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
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
