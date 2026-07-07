import SwiftUI
import SwiftData
import NotebookCore
import IngestKit

/// Edit a note (title + markdown, native TextEditor), delete it, or convert it into a SOURCE so
/// its content becomes retrievable (the NotebookLM loop). Conversion uses the EXISTING ingest
/// path; re-convert is guarded via convertedSourceID (deleting the source re-enables).
struct NoteEditorSheet: View {
    @Bindable var note: Note
    var onConverted: () -> Void = {}
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false
    @State private var status: String?

    /// Convert is re-enabled if the converted source was deleted since.
    private var convertedSourceStillExists: Bool {
        guard let sid = note.convertedSourceID else { return false }
        let fetch = FetchDescriptor<Source>(predicate: #Predicate { $0.id == sid })
        return ((try? context.fetchCount(fetch)) ?? 0) > 0
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 10) {
                TextField("Tiêu đề", text: $note.title)
                    .textFieldStyle(.roundedBorder).font(.headline)
                TextEditor(text: $note.markdown)
                    .font(.body)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(.secondary.opacity(0.25)))
                if let snap = note.citationsSnapshot {
                    Text(snap).font(.caption).foregroundStyle(.secondary)
                }
                if let status { Text(status).font(.caption).foregroundStyle(.secondary) }
                HStack {
                    Button(role: .destructive) { confirmDelete = true } label: {
                        Label("Xoá ghi chú", systemImage: "trash")
                    }
                    Spacer()
                    if convertedSourceStillExists {
                        Label("Đã dùng làm nguồn", systemImage: "checkmark.circle")
                            .font(.caption).foregroundStyle(.green)
                    } else {
                        Button { convertToSource() } label: {
                            Label("Dùng làm nguồn", systemImage: "doc.badge.plus")
                        }
                        .help("Nội dung ghi chú sẽ được lập chỉ mục để hỏi đáp. Sửa ghi chú sau đó KHÔNG tự cập nhật nguồn.")
                    }
                }
            }
            .padding(16)
            .navigationTitle("Ghi chú")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong") {
                        note.updatedAt = .now
                        try? context.save()
                        dismiss()
                    }
                }
            }
            .confirmationDialog("Xoá ghi chú này? Không thể hoàn tác.",
                                isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Xoá", role: .destructive) {
                    context.delete(note); try? context.save(); dismiss()
                }
                Button("Huỷ", role: .cancel) {}
            }
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 420)
        #endif
    }

    /// Ingest the note's markdown via the normal pipeline (PlainTextExtractor + SourceIngestor).
    /// With no model installed the source stays approxChunked (BM25-retrievable; enriches when a
    /// model lands) — same lifecycle as any pasted text.
    private func convertToSource() {
        guard let notebook = note.notebook else { return }
        do {
            let doc = try PlainTextExtractor().extract(note.markdown, title: note.title)
            let ingestor = SourceIngestor(context: context, hasModelTokenizer: false)
            try ingestor.ingest(doc, kind: .text, into: notebook)
            // Find the just-ingested source (newest with our title) to record the link.
            if let created = notebook.sources.sorted(by: { $0.addedAt > $1.addedAt })
                .first(where: { $0.title == note.title }) {
                note.convertedSourceID = created.id
            }
            note.updatedAt = .now
            try? context.save()
            status = "Đã tạo nguồn từ ghi chú."
            onConverted()
        } catch {
            status = "Không tạo được nguồn: nội dung trống?"
        }
    }
}
