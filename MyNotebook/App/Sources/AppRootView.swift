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
        .overlay(alignment: .topTrailing) { MemoryOverlay() }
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
    @State private var selectedSession: ChatSession?
    @State private var tab = 1
    /// Monotonic token: each session switch/new/delete bumps it and only commits its `bind` if it
    /// is still the latest request. Serializes the async drain+bind so rapid taps can't leave the
    /// UI bound to a superseded session (unstructured Tasks don't resume in creation order).
    @State private var sessionRequestSeq = 0

    var body: some View {
        TabView(selection: $tab) {
            SourceListView(notebook: notebook, coordinator: coordinator,
                           onSourceAdded: { coordinator?.enqueueResumable(notebook) })
                .tabItem { Label("Nguồn", systemImage: "doc.on.doc") }.tag(0)

            VStack(spacing: 0) {
                ChatSessionBar(
                    notebook: notebook,
                    selected: selectedSession,
                    onSelect: { switchToSession($0) },
                    onNew: { newSession() },
                    onRename: { renameSession($0, to: $1) },
                    onDelete: { deleteSession($0) }
                )
                Divider()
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
            // Rebuild the chat VM so it picks up the now-ready engine/embedder. Without this a
            // ChatViewModel built while the engine was nil keeps hasModel==false forever — the send
            // button stays disabled and the "Cần cài mô hình AI" prompt never clears after install.
            if let current = selectedSession {
                await chatModel?.cancelActiveTurn()
                bind(to: current)
            }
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

    private var orderedSessions: [ChatSession] { notebook.orderedSessions }

    private func ensureSession() {
        let session = orderedSessions.first ?? makeSession()
        bind(to: session)
    }

    private func makeSession() -> ChatSession {
        let s = ChatSession(title: "Trò chuyện")
        s.notebook = notebook
        context.insert(s)
        try? context.save()
        return s
    }

    /// Build the ChatViewModel for `session` and publish it. Caller must have drained any prior
    /// turn first (switchToSession does this).
    private func bind(to session: ChatSession) {
        let vm = ChatViewModel(context: context, notebook: notebook, session: session,
                               engine: engineHost.engine, embedder: engineHost.embedder, host: engineHost)
        chatModel = vm
        activeChatModel = vm
        selectedSession = session
    }

    private func switchToSession(_ session: ChatSession) {
        guard session.id != selectedSession?.id else { return }
        // Drain the current turn BEFORE swapping the model — a late persist must not land on the
        // session we're leaving (same write-after-switch class as the delete-race). Token-guard so
        // a superseded request never commits its bind.
        sessionRequestSeq += 1
        let token = sessionRequestSeq
        let old = chatModel
        Task { @MainActor in
            await old?.cancelActiveTurn()
            guard token == sessionRequestSeq else { return }   // a newer request superseded us
            bind(to: session)
        }
    }

    private func newSession() {
        let s = makeSession()
        switchToSession(s)
    }

    private func renameSession(_ session: ChatSession, to title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        session.title = trimmed
        try? context.save()
    }

    private func deleteSession(_ session: ChatSession) {
        // Drain any in-flight turn on the session being deleted BEFORE cascade-deleting it
        // (C1 write-after-delete). Token-guard the rebind. Always backfill so the notebook can
        // never end up with zero sessions, regardless of which session was deleted.
        sessionRequestSeq += 1
        let token = sessionRequestSeq
        let isSelected = session.id == selectedSession?.id
        let live = isSelected ? chatModel : nil
        Task { @MainActor in
            if let live { await live.cancelActiveTurn() }
            context.delete(session)
            try? context.save()
            guard token == sessionRequestSeq else { return }
            // Rebind if we removed the selected session, or if that emptied the notebook.
            if isSelected || orderedSessions.isEmpty {
                let next = orderedSessions.first ?? makeSession()
                bind(to: next)
            }
        }
    }
}
