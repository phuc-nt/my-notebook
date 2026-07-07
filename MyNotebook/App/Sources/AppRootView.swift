import SwiftUI
import SwiftData
import NotebookCore
import LLMKit

/// Root navigation: notebook list → notebook detail. A minimal, Vietnamese-first shell for the
/// MVP foundation; chat/artifact/source panes land in later phases.
struct AppRootView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Notebook.updatedAt, order: .reverse) private var notebooks: [Notebook]
    @State private var selection: Notebook?
    
    /// The chat VM of the currently-open notebook, published up by NotebookWorkspaceView so the
    /// delete handler can drain an in-flight turn before cascade-deleting its session.
    @State private var activeChatModel: ChatViewModel?
    @State private var renaming: Notebook?
    @State private var renameText = ""
    @State private var confirmingDelete: Notebook?

    var startupWarning: String? = nil
    var engineHost: EngineHost
    var coordinator: EnrichmentCoordinator? = nil
    var store: NotebookStore? = nil
    @State private var showSettings = false

    /// First-run wizard gate. Persisted flag + a launch-time snapshot of whether any notebooks
    /// existed, so the decision is taken ONCE after the @Query first resolves (no empty-flash) and
    /// never keys off live engine state (autoload/restore mutate that async).
    @AppStorage("onboardingDone") private var onboardingDone = false
    @State private var showOnboarding: Bool?

    var body: some View {
        Group {
            if showOnboarding == true {
                OnboardingView(engineHost: engineHost, coordinator: coordinator,
                               onDone: { onboardingDone = true; showOnboarding = false })
            } else {
                mainSplit
            }
        }
        #if DEBUG
        .overlay(alignment: .top) { MemoryOverlay() }   // top-center: clear of toolbar + input bar
        #endif
        .task {
            // Decide once, after the first notebooks load resolves. A restored-backup install has
            // notebooks → skip; a genuinely fresh install has none → show the wizard. No-flash is
            // trustworthy because a staged restore is applied in MyNotebookApp.init BEFORE the
            // store opens (NotebookStore.applyPendingRestore), so `notebooks` is already populated
            // for a restored install by the time this runs. While `showOnboarding` is nil the body
            // renders mainSplit, never the wizard, so the decision only ever flips ON for a truly
            // empty install.
            if showOnboarding == nil {
                showOnboarding = !onboardingDone && notebooks.isEmpty
            }
        }
    }

    private var mainSplit: some View {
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
                    .contextMenu {
                        Button { renameText = nb.title; renaming = nb } label: {
                            Label("Đổi tên", systemImage: "pencil")
                        }
                        Button(role: .destructive) { confirmingDelete = nb } label: {
                            Label("Xoá sổ tay", systemImage: "trash")
                        }
                    }
                }
                .onDelete { offsets in
                    // Swipe-delete routes through the SAME confirm as the context menu — a
                    // notebook cascade-deletes sources/chats/artifacts; never destroy silently.
                    if let first = offsets.first.map({ notebooks[$0] }) { confirmingDelete = first }
                }
            }
            .alert("Đổi tên sổ tay", isPresented: Binding(get: { renaming != nil },
                                                          set: { if !$0 { renaming = nil } })) {
                TextField("Tên", text: $renameText)
                Button("Lưu") {
                    if let nb = renaming, !renameText.trimmingCharacters(in: .whitespaces).isEmpty {
                        nb.title = renameText; try? context.save()
                    }
                    renaming = nil
                }
                Button("Huỷ", role: .cancel) { renaming = nil }
            }
            .confirmationDialog("Xoá sổ tay này? Mọi nguồn, trò chuyện và tài liệu trong đó sẽ mất. Không thể hoàn tác.",
                                isPresented: Binding(get: { confirmingDelete != nil },
                                                     set: { if !$0 { confirmingDelete = nil } }),
                                titleVisibility: .visible) {
                Button("Xoá", role: .destructive) {
                    if let nb = confirmingDelete, let idx = notebooks.firstIndex(where: { $0.id == nb.id }) {
                        deleteNotebooks(IndexSet(integer: idx))
                    }
                    confirmingDelete = nil
                }
                Button("Huỷ", role: .cancel) { confirmingDelete = nil }
            }
            .navigationTitle("Sổ tay")
            .toolbar {
                // .titleAndIcon: iPadOS renders toolbar Labels icon-only by default — text must
                // be forced for the low-tech persona (the original "mystery 🧠" defect).
                ToolbarItem(placement: .primaryAction) {
                    Button(action: addNotebook) {
                        Label("Thêm sổ tay", systemImage: "plus")
                    }.labelStyle(.titleAndIcon)
                }
                ToolbarItem(placement: .automatic) {
                    Button { showSettings = true } label: {
                        Label("Cài đặt", systemImage: "gearshape")
                    }.labelStyle(.titleAndIcon)
                }
            }
            .safeAreaInset(edge: .bottom) {
                // Persistent model status: the "Bộ não AI" is a visible object, not a hidden
                // modal — name/state/progress always readable, tap opens the manager.
                HStack {
                    ModelStatusChip(host: engineHost)
                    Spacer()
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(.bar)
            }
            .overlay {
                if notebooks.isEmpty {
                    EmptyStateCTA(title: "Chưa có sổ tay", systemImage: "book.closed",
                                  message: "Mỗi sổ tay gom các nguồn về một chủ đề.",
                                  buttonTitle: "Tạo sổ tay đầu tiên",
                                  buttonAction: addNotebook)
                }
            }
        } detail: {
            if let selection {
                NotebookWorkspaceView(notebook: selection, engineHost: engineHost, coordinator: coordinator,
                                      activeChatModel: $activeChatModel)
                    .id(selection.id)   // rebuild chat model when notebook changes
            } else {
                ContentUnavailableView(
                    "Chọn một sổ tay",
                    systemImage: "sidebar.left",
                    description: Text("Chọn hoặc tạo một sổ tay để bắt đầu.")
                )
            }
        }
        .sheet(isPresented: $showSettings) {
            if let store {
                NavigationStack {
                    SettingsView(store: store, coordinator: coordinator)
                        .navigationTitle("Cài đặt")
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Đóng") { showSettings = false } } }
                }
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
        let deletingSelected = selection.map { sel in deleted.contains { $0.id == sel.id } } ?? false
        let liveModel = activeChatModel
        // Clear selection first if it points at a soon-to-be-deleted notebook, so the detail
        // pane never renders a deleted SwiftData object (stale reads / crash on property access).
        if deletingSelected { self.selection = nil }
        // Drain any in-flight chat turn on the deleted notebook BEFORE cascade-deleting it — the
        // turn's persist path would otherwise write an assistant message/citations against a
        // cascade-deleted session (C1 write-after-delete). onDisappear alone races the delete, so
        // the delete MUST happen inside the awaited continuation, not before it.
        Task { @MainActor in
            if deletingSelected, let liveModel { await liveModel.cancelActiveTurn() }
            for nb in deleted { context.delete(nb) }
            try? context.save()
        }
    }
}

