import SwiftUI
import SwiftData
import NotebookCore

/// "Ghi chú" section of the Studio zone: list of the notebook's notes (recency), tap to edit.
/// NotebookLM-style — notes group with artifacts as the "produced things" of a notebook.
struct NotesListSection: View {
    @Bindable var notebook: Notebook
    let onOpen: (Note) -> Void

    private var notes: [Note] {
        notebook.notes.sorted { $0.updatedAt > $1.updatedAt }
    }

    var body: some View {
        if !notes.isEmpty {
            Section {
                ForEach(notes) { note in
                    Button { onOpen(note) } label: {
                        HStack {
                            Image(systemName: note.convertedSourceID != nil ? "doc.on.doc.fill" : "note.text")
                            VStack(alignment: .leading, spacing: 2) {
                                Text(note.title).lineLimit(1)
                                Text(note.updatedAt, format: .relative(presentation: .named))
                                    .font(.caption2).foregroundStyle(.tertiary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("Ghi chú").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
