import SwiftUI
import SwiftData
import NotebookCore

/// Root navigation: notebook list → notebook detail. A minimal, Vietnamese-first shell for the
/// MVP foundation; chat/artifact/source panes land in later phases.
struct AppRootView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Notebook.updatedAt, order: .reverse) private var notebooks: [Notebook]
    @State private var selection: Notebook?

    var startupWarning: String? = nil

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                ForEach(notebooks) { nb in
                    NavigationLink(value: nb) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(nb.title).font(.headline)
                            Text("\(nb.sources.count) nguồn")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete(perform: deleteNotebooks)
            }
            .navigationTitle("Sổ tay")
            .toolbar {
                ToolbarItem {
                    Button(action: addNotebook) {
                        Label("Thêm sổ tay", systemImage: "plus")
                    }
                }
            }
            .overlay {
                if notebooks.isEmpty {
                    ContentUnavailableView(
                        "Chưa có sổ tay",
                        systemImage: "book.closed",
                        description: Text("Nhấn + để tạo sổ tay đầu tiên.")
                    )
                }
            }
        } detail: {
            if let selection {
                NotebookDetailView(notebook: selection)
            } else {
                ContentUnavailableView(
                    "Chọn một sổ tay",
                    systemImage: "sidebar.left",
                    description: Text("Chọn hoặc tạo một sổ tay để bắt đầu.")
                )
            }
        }
    }

    private func addNotebook() {
        let nb = Notebook(title: "Sổ tay mới")
        context.insert(nb)
        try? context.save()
        selection = nb
    }

    private func deleteNotebooks(_ offsets: IndexSet) {
        let deleted = offsets.map { notebooks[$0] }
        // Clear selection first if it points at a soon-to-be-deleted notebook, so the detail
        // pane never renders a deleted SwiftData object (stale reads / crash on property access).
        if let selection, deleted.contains(where: { $0.id == selection.id }) {
            self.selection = nil
        }
        for nb in deleted { context.delete(nb) }
        try? context.save()
    }
}

/// Placeholder notebook detail — sources/chat/artifacts arrive in later phases.
struct NotebookDetailView: View {
    @Bindable var notebook: Notebook

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            TextField("Tên sổ tay", text: $notebook.title)
                .font(.largeTitle.bold())
                .textFieldStyle(.plain)
            Text("Nguồn, trò chuyện, và tài liệu học tập sẽ xuất hiện ở đây.")
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding()
        .navigationTitle(notebook.title)
    }
}
