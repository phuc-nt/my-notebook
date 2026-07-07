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
    /// Other notebooks the user can copy selected sources into (title shown in the picker).
    var copyTargets: [Notebook] = []
    /// Invoked with (sourceIDs, targetNotebookID) — the workspace owns the actual copy service.
    var onCopy: ([UUID], UUID) -> Void = { _, _ in }
    @Environment(\.modelContext) private var context

    @State private var searchText = ""
    @State private var selecting = false
    @State private var selection = Set<UUID>()
    @State private var confirmingBulkDelete = false

    private var sources: [Source] {
        let all = notebook.sources.sorted { $0.addedAt < $1.addedAt }
        let q = searchText.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return all }
        let needle = q.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        return all.filter {
            $0.title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).contains(needle)
            || $0.fullText.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).contains(needle)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            controlsBar
            Divider()
            sourceList
            if selecting && !selection.isEmpty { bulkBar }
        }
        .confirmationDialog("Xoá \(selection.count) nguồn đã chọn? Không thể hoàn tác.",
                            isPresented: $confirmingBulkDelete, titleVisibility: .visible) {
            Button("Xoá", role: .destructive) { bulkDelete() }
            Button("Huỷ", role: .cancel) {}
        }
        .overlay { emptyOverlay }
    }

    /// Search + select controls (rail-local, labeled).
    private var controlsBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).font(.caption)
            TextField("Tìm nguồn…", text: $searchText).textFieldStyle(.plain)
            Button(selecting ? "Xong" : "Chọn") {
                selecting.toggle()
                if !selecting { selection.removeAll() }
            }
            .buttonStyle(.borderless).font(.caption)
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
    }

    private var sourceList: some View {
        List(selection: $selection) {
            ForEach(sources) { source in
                SourceRowView(source: source).tag(source.id)
            }
            .onDelete(perform: deleteHandler)
        }
        #if os(iOS)
        .environment(\.editMode, .constant(selecting ? .active : .inactive))
        #endif
    }

    /// Swipe-delete only outside select mode (bulk bar owns deletion there).
    private var deleteHandler: ((IndexSet) -> Void)? {
        if selecting { return nil }
        return { offsets in deleteSources(offsets) }
    }

    private var bulkBar: some View {
        VStack(spacing: 2) {
            Divider()
            HStack {
                Button(role: .destructive) { confirmingBulkDelete = true } label: {
                    Label("Xoá (\(selection.count))", systemImage: "trash")
                }
                Spacer()
                Menu {
                    ForEach(copyTargets) { nb in
                        Button(nb.title) {
                            onCopy(Array(selection), nb.id)
                            selecting = false; selection.removeAll()
                        }
                    }
                } label: {
                    Label("Chép sang… (\(selection.count))", systemImage: "doc.on.doc")
                }
                .disabled(copyTargets.isEmpty || selectionHasBusy)
            }
            .font(.caption)
            .padding(.horizontal, 12).padding(.vertical, 8)
            if selectionHasBusy {
                Text("Có nguồn đang xử lý — chờ xong để chép.").font(.caption2)
                    .foregroundStyle(.orange).padding(.bottom, 4)
            }
        }
    }

    @ViewBuilder private var emptyOverlay: some View {
        if sources.isEmpty && searchText.isEmpty {
            // Empty state carries the primary action itself (device finding F-iPad-1).
            EmptyStateCTA(title: "Chưa có nguồn", systemImage: "doc.on.doc",
                          message: "Thêm tài liệu, liên kết hoặc dán văn bản để bắt đầu.",
                          buttonTitle: "Thêm nguồn",
                          buttonAction: onRequestAdd)
        } else if sources.isEmpty {
            ContentUnavailableView("Không tìm thấy", systemImage: "magnifyingglass",
                                   description: Text("Thử từ khoá khác."))
        }
    }

    /// Copyable set mirrors SourceCopyService (indexed/failed/approxChunked).
    private var selectionHasBusy: Bool {
        notebook.sources.contains {
            selection.contains($0.id) && !SourceCopyService.copyableStates.contains($0.ingestState)
        }
    }

    private func bulkDelete() {
        let toDelete = notebook.sources.filter { selection.contains($0.id) }
        selecting = false; selection.removeAll()
        Task {
            for source in toDelete { await coordinator?.cancel(sourceID: source.id) }
            for source in toDelete { context.delete(source) }
            try? context.save()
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
        case .slides: return "rectangle.on.rectangle.angled"
        case .sheet: return "tablecells"
        }
    }

    /// "No spinner" states: the source is USABLE (searchable) — embed-first design means
    /// .embedded/.prefixed are already fully queryable; prefix/summaries are a background
    /// quality upgrade, not a readiness gate.
    private var isTerminal: Bool {
        switch source.ingestState {
        case .indexed, .failed, .approxChunked, .embedded, .prefixed: return true
        default: return false
        }
    }

    private var stateLabel: String {
        switch source.ingestState {
        case .extracted: return "Đang xử lý…"
        case .approxChunked: return "Đã sẵn sàng (cơ bản — cài mô hình để nâng cao)"
        case .chunked: return "Đang lập chỉ mục…"
        case .embedded, .prefixed: return "Đã sẵn sàng · đang nâng cao chất lượng"
        case .indexed: return "Đã sẵn sàng"
        case .failed: return "Lỗi xử lý"
        }
    }

    private var stateColor: Color {
        switch source.ingestState {
        case .indexed, .approxChunked, .embedded, .prefixed: return .green
        case .failed: return .red
        default: return .secondary
        }
    }
}
