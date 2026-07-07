import SwiftUI
import SwiftData
import NotebookCore
import ArtifactKit
import LLMKit

/// The "Tài liệu" zone content: artifact library list. The VIEW MODEL is owned by the workspace
/// container (hoisted — survives size-class flips, and rebinds when a model installs so the
/// permanently-visible Studio never shows a stale "Cần cài mô hình AI"); the GENERATE menu lives
/// in the zone header (this view contributes no toolbar — zone toolbars merge in 3-zone layout).
struct ArtifactsView: View {
    var model: ArtifactsViewModel
    /// Notes render above artifacts (both are "produced things"); nil hides the section.
    var notebook: Notebook? = nil
    var onOpenNote: (Note) -> Void = { _ in }
    @State private var opened: Artifact?

    var body: some View {
        VStack(spacing: 0) {
            if let label = model.progressLabel {
                HStack { ProgressView().controlSize(.small); Text(label).font(.caption) }.padding(8)
            }
            if let err = model.errorMessage {
                Text(err).font(.caption).foregroundStyle(.red).padding(.horizontal, 8)
            }
            List {
                if let notebook {
                    NotesListSection(notebook: notebook, onOpen: onOpenNote)
                }
                ForEach(model.artifacts) { artifact in
                    Button { opened = artifact } label: {
                        HStack {
                            Image(systemName: ArtifactKindUI.icon(artifact.kind))
                            VStack(alignment: .leading) {
                                Text(artifact.title).lineLimit(1)
                                Text(ArtifactKindUI.label(artifact.kind)).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }.buttonStyle(.plain)
                }
                .onDelete { $0.forEach { model.delete(model.artifacts[$0]) } }
            }
            .overlay {
                if model.artifacts.isEmpty {
                    ContentUnavailableView(
                        model.hasEngine ? "Chưa có tài liệu" : "Cần cài mô hình AI",
                        systemImage: "sparkles.rectangle.stack",
                        description: Text(model.hasEngine ? "Dùng nút Tạo phía trên để sinh tài liệu học tập."
                                                          : "Nhấn biểu tượng bộ não ở thanh trên để tải mô hình."))
                }
            }
        }
        .sheet(item: $opened) { ArtifactDetailSheet(artifact: $0) }
    }
}

/// Renders a stored artifact by decoding its payload into the right renderer.
struct ArtifactDetailSheet: View {
    let artifact: Artifact
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            renderer
                .navigationTitle(artifact.title)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Đóng") { dismiss() } } }
        }
        .frame(minWidth: 500, minHeight: 400)
    }

    @ViewBuilder private var renderer: some View {
        let data = Data(artifact.payloadJSON.utf8)
        switch artifact.kind {
        case .summary:
            if let obj = try? JSONDecoder().decode([String: String].self, from: data) {
                SummaryArtifactView(markdown: obj["markdown"] ?? "")
            } else { Text("Lỗi đọc dữ liệu") }
        case .quiz:
            if let p = try? JSONDecoder().decode(QuizPayload.self, from: data) {
                QuizPlayerView(payload: p)
            } else { Text("Lỗi đọc dữ liệu") }
        case .flashcards:
            if let p = try? JSONDecoder().decode(FlashcardsPayload.self, from: data) {
                FlashcardsDeckView(payload: p)
            } else { Text("Lỗi đọc dữ liệu") }
        case .mindmap:
            if let p = try? JSONDecoder().decode(MindmapNode.self, from: data) {
                MindmapTreeView(root: p)
            } else { Text("Lỗi đọc dữ liệu") }
        case .infographic:
            if let p = try? InfographicPayload.decodeTolerant(from: data) {
                InfographicRenderView(payload: p)
            } else { Text("Lỗi đọc dữ liệu") }
        }
    }
}
