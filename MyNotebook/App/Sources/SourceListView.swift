import SwiftUI
import SwiftData
import NotebookCore

/// Lists a notebook's sources with ingest/enrichment state. The add-source SHEET and its
/// presentation state live in the workspace container (hoisted — a size-class flip re-identifies
/// branch children and would dismiss a locally-owned sheet mid-paste); this view only REQUESTS
/// adding via `onRequestAdd`. It contributes NO toolbar items: in the 3-zone layout all zones
/// mount at once and their toolbars would merge/collide — the zone header owns the affordance.
struct SourceListView: View {
    @Bindable var notebook: Notebook
    var coordinator: EnrichmentCoordinator?
    var onSourceAdded: () -> Void = {}
    var onRequestAdd: () -> Void = {}
    @Environment(\.modelContext) private var context

    private var sources: [Source] {
        notebook.sources.sorted { $0.addedAt < $1.addedAt }
    }

    var body: some View {
        List {
            ForEach(sources) { source in
                SourceRowView(source: source)
            }
            .onDelete(perform: deleteSources)
        }
        .overlay {
            if sources.isEmpty {
                // Empty state carries the primary action itself (device finding F-iPad-1).
                VStack(spacing: 16) {
                    ContentUnavailableView("Chưa có nguồn", systemImage: "doc.on.doc",
                        description: Text("Thêm tài liệu, liên kết hoặc dán văn bản để bắt đầu."))
                    Button { onRequestAdd() } label: {
                        Label("Thêm nguồn", systemImage: "plus")
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
    }

    private func deleteSources(_ offsets: IndexSet) {
        let toDelete = offsets.map { sources[$0] }
        Task {
            // Await enrichment cancel BEFORE delete so no background context writes against a
            // cascade-deleted source/chunks (cross-context write hazard).
            for source in toDelete {
                await coordinator?.cancel(sourceID: source.id)
            }
            for source in toDelete { context.delete(source) }
            try? context.save()
        }
    }
}

struct SourceRowView: View {
    @Bindable var source: Source

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon).foregroundStyle(.secondary).frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(source.title).lineLimit(1)
                Text(stateLabel).font(.caption).foregroundStyle(stateColor)
            }
            Spacer()
            if !isTerminal { ProgressView().controlSize(.small) }
        }
        .padding(.vertical, 2)
    }

    private var icon: String {
        switch source.kind {
        case .pdf: return "doc.richtext"
        case .docx: return "doc.text"
        case .web: return "globe"
        case .text: return "text.alignleft"
        case .image: return "photo"
        }
    }

    private var isTerminal: Bool {
        source.ingestState == .indexed || source.ingestState == .failed
            || source.ingestState == .approxChunked   // terminal until a model installs
    }

    private var stateLabel: String {
        switch source.ingestState {
        case .extracted: return "Đang xử lý…"
        case .approxChunked: return "Đã sẵn sàng (chưa làm giàu — cần mô hình)"
        case .chunked: return "Đang làm giàu dữ liệu…"
        case .prefixed: return "Đang tạo tóm tắt…"
        case .embedded: return "Đang lập chỉ mục…"
        case .indexed: return "Đã sẵn sàng"
        case .failed: return "Lỗi xử lý"
        }
    }

    private var stateColor: Color {
        switch source.ingestState {
        case .indexed, .approxChunked: return .green
        case .failed: return .red
        default: return .secondary
        }
    }
}
