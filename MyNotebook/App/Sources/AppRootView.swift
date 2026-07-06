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
    @State private var showModelSetup = false
    /// The chat VM of the currently-open notebook, published up by NotebookDetailView so the
    /// delete handler can drain an in-flight turn before cascade-deleting its session.
    @State private var activeChatModel: ChatViewModel?

    var startupWarning: String? = nil
    var engineHost: EngineHost
    var coordinator: EnrichmentCoordinator? = nil
    var store: NotebookStore? = nil
    @State private var showSettings = false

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
                ToolbarItem {
                    Button { showModelSetup = true } label: {
                        Label("Bộ não AI", systemImage: engineHost.isReady ? "brain.head.profile" : "brain")
                            .foregroundStyle(engineHost.isReady ? Color.green : Color.orange)
                    }
                }
                ToolbarItem {
                    Button { showSettings = true } label: { Label("Cài đặt", systemImage: "gearshape") }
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
                NotebookDetailView(notebook: selection, engineHost: engineHost, coordinator: coordinator,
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
        .sheet(isPresented: $showModelSetup) {
            ModelSetupView(host: engineHost, onReady: { showModelSetup = false })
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

/// Notebook detail — tabbed: sources / grounded chat / artifacts. The engine is injected once a
/// model is loaded (nil → chat & artifacts prompt to install).
struct NotebookDetailView: View {
    @Environment(\.modelContext) private var context
    @Bindable var notebook: Notebook
    var engineHost: EngineHost
    var coordinator: EnrichmentCoordinator?
    @Binding var activeChatModel: ChatViewModel?

    @State private var chatModel: ChatViewModel?
    @State private var tab = 1

    var body: some View {
        TabView(selection: $tab) {
            SourceListView(notebook: notebook, coordinator: coordinator,
                           onSourceAdded: { coordinator?.enqueueResumable(notebook) })
                .tabItem { Label("Nguồn", systemImage: "doc.on.doc") }.tag(0)

            Group {
                if let chatModel { ChatView(model: chatModel) }
                else { ProgressView().task { ensureSession() } }
            }
            .tabItem { Label("Trò chuyện", systemImage: "bubble.left.and.text.bubble.right") }.tag(1)

            ArtifactsView(notebook: notebook, engine: engineHost.engine)
                .tabItem { Label("Tài liệu", systemImage: "sparkles.rectangle.stack") }.tag(2)
        }
        .navigationTitle(notebook.title)
        .task(id: engineHost.loadedModelID) {
            // On open + whenever a model becomes ready, resume/refresh enrichment.
            coordinator?.enqueueResumable(notebook)
        }
        .onDisappear {
            // Switching notebooks tears this view down (parent .id rebuild). Cancel any in-flight
            // chat turn so it can't persist against a session we're navigating away from, and clear
            // the published reference. (The DELETE path drains synchronously in deleteNotebooks;
            // this covers plain switches.)
            if let m = chatModel { Task { await m.cancelActiveTurn() } }
            if activeChatModel === chatModel { activeChatModel = nil }
        }
    }

    private func ensureSession() {
        let session: ChatSession
        if let existing = notebook.sessions.sorted(by: { $0.createdAt < $1.createdAt }).first {
            session = existing
        } else {
            let s = ChatSession(title: "Trò chuyện")
            s.notebook = notebook
            context.insert(s)
            try? context.save()
            session = s
        }
        let vm = ChatViewModel(context: context, notebook: notebook, session: session,
                               engine: engineHost.engine, embedder: engineHost.embedder, host: engineHost)
        chatModel = vm
        activeChatModel = vm   // publish up for the delete-drain path
    }
}
