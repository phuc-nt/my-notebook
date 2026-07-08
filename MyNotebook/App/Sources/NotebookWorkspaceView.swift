import SwiftUI
import SwiftData
import NotebookCore
import LLMKit
import ArtifactKit

/// The notebook workspace (UI redesign phase 1). One state owner for both layouts:
/// - regular width (iPad landscape / Mac): three zones side by side — Nguồn | Trò chuyện | Tài liệu
///   (NotebookLM mental model: read → ask → produce), rail/panel collapsible;
/// - compact width (iPhone / narrow Split View): the same zones as tabs.
///
/// All session/chat state lives HERE (not in layout branches) so an iPad Split View size-class
/// flip never drops it. Hoisted per red team: zone/tab selection, the add-source sheet, and the
/// ArtifactsViewModel (an orphaned per-branch VM would keep generating invisibly after a flip;
/// hoisting also enables the model-swap rebind for the always-visible Studio panel).
struct NotebookWorkspaceView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.horizontalSizeClass) private var hSize
    @Query(sort: \Notebook.updatedAt, order: .reverse) private var allNotebooks: [Notebook]
    @Bindable var notebook: Notebook
    var engineHost: EngineHost
    var coordinator: EnrichmentCoordinator?
    @Binding var activeChatModel: ChatViewModel?

    // MARK: - Owned state (survives layout flips)
    @State private var chatModel: ChatViewModel?
    @State private var selectedSession: ChatSession?
    @State private var artifactsModel: ArtifactsViewModel?
    @State private var showAddSource = false
    @State private var showModelManager = false
    @State private var showSessionBrowser = false
    @State private var copyStatus: String?
    @State private var editingNote: Note?
    @State private var zone = 1   // 0 Nguồn | 1 Trò chuyện | 2 Tài liệu (compact tab selection)
    /// Panels default HIDDEN to maximise chat space — user taps the toolbar toggles to open them
    /// (per-scene @SceneStorage so a window remembers). On a size-class flip to compact (rotating
    /// an iPad to portrait), both auto-hide.
    @SceneStorage("workspace.showSources") private var showSources = false
    @SceneStorage("workspace.showStudio") private var showStudio = false
    /// Monotonic token: each session switch/new/delete bumps it and only commits its `bind` if it
    /// is still the latest request (rapid taps can't leave the UI bound to a superseded session).
    @State private var sessionRequestSeq = 0

    var body: some View {
        Group {
            if hSize == .regular {
                regularLayout
            } else {
                compactLayout
            }
        }
        .navigationTitle(notebook.title)
        .toolbar {
            // Model chip in the workspace too — the sidebar (which hosts the full chip) may be
            // collapsed or off-screen; the model must stay reachable from anywhere.
            ToolbarItem(placement: .automatic) {
                ModelStatusChip(host: engineHost, compact: true)
            }
            if hSize == .regular {
                // Zone toggles. .titleAndIcon so iPadOS shows the TEXT (toolbar Labels render
                // icon-only by default — the original "mystery 🧠" defect class).
                ToolbarItemGroup(placement: .primaryAction) {
                    Toggle(isOn: $showSources) { Label("Nguồn", systemImage: "sidebar.left") }
                        .toggleStyle(.button).labelStyle(.titleAndIcon)
                    Toggle(isOn: $showStudio) { Label("Tài liệu", systemImage: "sidebar.right") }
                        .toggleStyle(.button).labelStyle(.titleAndIcon)
                }
            }
        }
        .sheet(isPresented: $showAddSource) {
            AddSourceSheet(notebook: notebook, onAdded: { coordinator?.enqueueResumable(notebook) })
        }
        .sheet(isPresented: $showModelManager) {
            ModelManagerView(host: engineHost)
        }
        .sheet(isPresented: $showSessionBrowser) {
            SessionBrowserView(notebook: notebook, onResume: { switchToSession($0) })
        }
        .sheet(item: $editingNote) { note in
            NoteEditorSheet(note: note,
                            onConverted: { coordinator?.enqueueResumable(notebook) })
        }
        .task(id: engineHost.loadedModelID) {
            // On open + whenever a model becomes ready: resume enrichment AND rebind both VMs so
            // they pick up the now-ready engine/embedder. A VM built while the engine was nil
            // would otherwise keep hasModel/hasEngine == false forever (device finding F-iPad-3;
            // Studio is permanently visible in the 3-zone layout, so its stale state would be
            // front-and-center).
            coordinator?.enqueueResumable(notebook)
            if let current = selectedSession {
                await chatModel?.cancelActiveTurn()
                bind(to: current)
            }
            artifactsModel = ArtifactsViewModel(context: context, notebook: notebook,
                                                engine: engineHost.engine, host: engineHost)
        }
        .onChange(of: hSize) { _, new in
            // Rotating an iPad to portrait (regular→compact) auto-hides the side panels so chat
            // isn't cramped; the compact layout uses tabs anyway.
            if new == .compact { showSources = false; showStudio = false }
        }
        .onDisappear {
            // Switching notebooks tears this container down (parent .id rebuild). Cancel any
            // in-flight chat turn so it can't persist against a session we're navigating away
            // from. (The DELETE path drains synchronously in deleteNotebooks.)
            if let m = chatModel { Task { await m.cancelActiveTurn() } }
            if activeChatModel === chatModel { activeChatModel = nil }
        }
    }

    // MARK: - Layouts

    private var regularLayout: some View {
        HStack(spacing: 0) {
            if showSources {
                sourcesZone
                    .frame(width: 280)
                Divider()
            }
            chatZone
                .frame(maxWidth: .infinity)
            if showStudio {
                Divider()
                studioZone
                    .frame(width: 320)
            }
        }
    }

    private var compactLayout: some View {
        TabView(selection: $zone) {
            sourcesZone
                .tabItem { Label("Nguồn", systemImage: "doc.on.doc") }.tag(0)
            chatZone
                .tabItem { Label("Trò chuyện", systemImage: "bubble.left.and.text.bubble.right") }.tag(1)
            studioZone
                .tabItem { Label("Tài liệu", systemImage: "sparkles.rectangle.stack") }.tag(2)
        }
    }

    // MARK: - Zones (shared by both layouts; each has a labeled header carrying its primary
    // action — zone-local, never a bare toolbar item that layout composition could swallow)

    /// Sources not yet SEARCHABLE (pre-embed). Embed-first design: once raw vectors exist
    /// (.embedded onward) the source is usable — prefix/summaries are a background upgrade.
    private var indexingCount: Int {
        notebook.sources.filter {
            $0.ingestState == .extracted || $0.ingestState == .chunked
        }.count
    }

    /// Usable sources still receiving the background quality upgrade (prefix/summaries).
    private var enhancingCount: Int {
        notebook.sources.filter {
            $0.ingestState == .embedded || $0.ingestState == .prefixed
        }.count
    }

    private var sourcesZone: some View {
        VStack(spacing: 0) {
            zoneHeader("Nguồn") {
                Button { showAddSource = true } label: { Label("Thêm", systemImage: "plus") }
                    .labelStyle(.titleAndIcon)
                    .buttonStyle(.bordered).controlSize(.small)
            }
            if let copyStatus {
                Text(copyStatus).font(.caption).foregroundStyle(.secondary)
                    .padding(.horizontal, 12).padding(.bottom, 4)
            }
            // Background work is VISIBLE (redesign principle 3): blocking indexing vs the
            // non-blocking background quality upgrade are labeled differently.
            if indexingCount > 0 {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Đang lập chỉ mục \(indexingCount)/\(notebook.sources.count) nguồn…")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 12).padding(.bottom, 6)
            } else if enhancingCount > 0 {
                Text("Đang nâng cao chất lượng tìm kiếm (\(enhancingCount) nguồn)…")
                    .font(.caption2).foregroundStyle(.tertiary)
                    .padding(.horizontal, 12).padding(.bottom, 6)
            }
            Divider()
            SourceListView(notebook: notebook, coordinator: coordinator,
                           onSourceAdded: { coordinator?.enqueueResumable(notebook) },
                           onRequestAdd: { showAddSource = true },
                           copyTargets: allNotebooks.filter { $0.id != notebook.id },
                           onCopy: { ids, target in copySources(ids, to: target) })
        }
    }

    private var chatZone: some View {
        VStack(spacing: 0) {
            ChatSessionBar(
                notebook: notebook,
                selected: selectedSession,
                onSelect: { switchToSession($0) },
                onNew: { newSession() },
                onRename: { renameSession($0, to: $1) },
                onDelete: { deleteSession($0) },
                onBrowse: { showSessionBrowser = true }
            )
            Divider()
            if let chatModel {
                ChatView(model: chatModel,
                         hasSources: !notebook.sources.isEmpty,
                         onOpenModelManager: { showModelManager = true },
                         onGoToSources: {
                             // Regular: reveal the rail; compact: switch to the Nguồn tab.
                             if hSize == .regular { showSources = true } else { zone = 0 }
                             showAddSource = true
                         })
                    // Rebuild ChatView per SESSION so switching clears the message list. The model
                    // no longer needs to be in the id — ChatViewModel reads engine LIVE from the
                    // host, so installing a model updates hasModel without a rebuild.
                    .id(selectedSession?.id)
            } else { ProgressView().task { ensureSession() } }
        }
    }

    private var studioZone: some View {
        VStack(spacing: 0) {
            zoneHeader("Tài liệu") {
                if let artifactsModel {
                    Menu {
                        Button { newNote() } label: { Label("Ghi chú mới", systemImage: "note.text.badge.plus") }
                        Divider()
                        ForEach(ArtifactKindUI.allKinds, id: \.self) { kind in
                            Button(ArtifactKindUI.label(kind)) { Task { await artifactsModel.generate(kind) } }
                        }
                    } label: { Label("Tạo", systemImage: "plus") }
                        .labelStyle(.titleAndIcon)
                        .buttonStyle(.bordered).controlSize(.small)
                        .disabled(!artifactsModel.hasEngine || artifactsModel.isGenerating)
                }
            }
            Divider()
            if let artifactsModel {
                ArtifactsView(model: artifactsModel, notebook: notebook,
                              onOpenNote: { editingNote = $0 })
            } else {
                ProgressView().frame(maxHeight: .infinity)
            }
        }
    }

    private func zoneHeader(_ title: String, @ViewBuilder action: () -> some View) -> some View {
        HStack {
            Text(title).font(.headline)
            Spacer()
            action()
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    // MARK: - Session management (moved verbatim from NotebookDetailView)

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
        // session we're leaving. Token-guard so a superseded request never commits its bind.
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
        // Always open a fresh empty chat (the ChatView `.id(session)` makes the switch actually
        // clear the message list). Guard against duplicate blanks: if we're already on an empty,
        // unused session, just stay — bumping recency so it reads as "the current fresh one".
        if let sel = selectedSession, sel.messages.isEmpty { return }
        switchToSession(makeSession())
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
            if isSelected || orderedSessions.isEmpty {
                let next = orderedSessions.first ?? makeSession()
                bind(to: next)
            }
        }
    }
}

extension NotebookWorkspaceView {
    /// Create a blank note and open its editor.
    func newNote() {
        let note = Note(title: "Ghi chú mới", markdown: "")
        note.notebook = notebook
        context.insert(note)
        try? context.save()
        editingNote = note
    }

    /// Copy selected sources into another notebook via the off-main SourceCopyService.
    /// Fire-and-forget with a status line; errors surface in the sources zone header area.
    func copySources(_ ids: [UUID], to targetID: UUID) {
        let svc = SourceCopyService(container: context.container)
        copyStatus = "Đang chép \(ids.count) nguồn…"
        Task {
            do {
                let n = try await svc.copy(sourceIDs: ids, toNotebook: targetID)
                copyStatus = "Đã chép \(n) nguồn."
            } catch let e as SourceCopyService.CopyError {
                switch e {
                case .sourceBusy(let title): copyStatus = "Không chép được: '\(title)' đang xử lý."
                case .notFound: copyStatus = "Không tìm thấy sổ tay đích."
                }
            } catch {
                copyStatus = "Không chép được: \(error.localizedDescription)"
            }
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            copyStatus = nil
        }
    }
}

/// Artifact kind labels/icons shared by the Studio header menu and the artifact list rows.
enum ArtifactKindUI {
    static var allKinds: [ArtifactKind] { [.summary, .quiz, .flashcards, .mindmap, .infographic] }
    static func label(_ k: ArtifactKind) -> String {
        switch k {
        case .summary: return "Tóm tắt"
        case .quiz: return "Câu hỏi ôn tập"
        case .mindmap: return "Sơ đồ tư duy"
        case .infographic: return "Infographic"
        case .flashcards: return "Thẻ ghi nhớ"
        }
    }
    static func icon(_ k: ArtifactKind) -> String {
        switch k {
        case .summary: return "doc.text"
        case .quiz: return "checkmark.circle"
        case .mindmap: return "point.topleft.down.to.point.bottomright.curvepath"
        case .infographic: return "chart.bar.doc.horizontal"
        case .flashcards: return "rectangle.on.rectangle"
        }
    }
}
