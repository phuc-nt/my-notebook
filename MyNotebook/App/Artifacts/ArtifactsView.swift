import SwiftUI
import SwiftData
import NotebookCore
import ArtifactKit
import LLMKit

/// The "Tài liệu" tab: generate menu + artifact library. Renders each artifact via its renderer.
struct ArtifactsView: View {
    @Bindable var notebook: Notebook
    var engine: (any TextEngine)?
    @Environment(\.modelContext) private var context
    @State private var model: ArtifactsViewModel?
    @State private var opened: Artifact?

    var body: some View {
        Group {
            if let model {
                content(model)
            } else {
                Color.clear.task {
                    self.model = ArtifactsViewModel(context: context, notebook: notebook, engine: engine)
                }
            }
        }
    }

    @ViewBuilder private func content(_ model: ArtifactsViewModel) -> some View {
        VStack(spacing: 0) {
            if let label = model.progressLabel {
                HStack { ProgressView().controlSize(.small); Text(label).font(.caption) }.padding(8)
            }
            if let err = model.errorMessage {
                Text(err).font(.caption).foregroundStyle(.red).padding(.horizontal, 8)
            }
            List {
                ForEach(model.artifacts) { artifact in
                    Button { opened = artifact } label: {
                        HStack {
                            Image(systemName: icon(artifact.kind))
                            VStack(alignment: .leading) {
                                Text(artifact.title).lineLimit(1)
                                Text(kindLabel(artifact.kind)).font(.caption).foregroundStyle(.secondary)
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
                        description: Text(model.hasEngine ? "Dùng menu Tạo để sinh tài liệu học tập."
                                                          : "Vào Bộ não AI để tải mô hình."))
                }
            }
        }
        .toolbar {
            ToolbarItem {
                Menu {
                    ForEach(ArtifactKind.allKinds, id: \.self) { kind in
                        Button(kindLabel(kind)) { Task { await model.generate(kind) } }
                    }
                } label: { Label("Tạo", systemImage: "plus") }
                .disabled(!model.hasEngine || model.isGenerating)
            }
        }
        .sheet(item: $opened) { ArtifactDetailSheet(artifact: $0) }
    }

    private func icon(_ k: ArtifactKind) -> String {
        switch k {
        case .summary: return "doc.text"
        case .quiz: return "checkmark.circle"
        case .mindmap: return "point.topleft.down.to.point.bottomright.curvepath"
        case .infographic: return "chart.bar.doc.horizontal"
        case .flashcards: return "rectangle.on.rectangle"
        }
    }
    private func kindLabel(_ k: ArtifactKind) -> String {
        switch k {
        case .summary: return "Tóm tắt"
        case .quiz: return "Câu hỏi ôn tập"
        case .mindmap: return "Sơ đồ tư duy"
        case .infographic: return "Infographic"
        case .flashcards: return "Thẻ ghi nhớ"
        }
    }
}

extension ArtifactKind {
    static var allKinds: [ArtifactKind] { [.summary, .quiz, .flashcards, .mindmap, .infographic] }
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
