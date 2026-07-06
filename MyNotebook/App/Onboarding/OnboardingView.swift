import SwiftUI
import SwiftData
import NotebookCore
import LLMKit

/// First-run guided flow for low-tech VN users: welcome → install model → create notebook → add
/// source → ask first question. Orchestrates EXISTING components (ModelSetupView, AddSourceContent,
/// ChatView). Step advance is driven by real completion events, not blind "Next". Skippable at any
/// step; on exit it guarantees no orphan state (a created notebook always gets a ChatSession).
struct OnboardingView: View {
    var engineHost: EngineHost
    var coordinator: EnrichmentCoordinator?
    /// Called when the wizard finishes or is skipped. The host persists `onboardingDone` and shows
    /// the main app.
    var onDone: () -> Void

    @Environment(\.modelContext) private var context
    @State private var step = 0
    @State private var notebook: Notebook?
    @State private var session: ChatSession?
    @State private var chatModel: ChatViewModel?

    private let lastStep = 4

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(24)
            Divider()
            footer
        }
        .frame(minWidth: 520, minHeight: 460)
    }

    // MARK: - Chrome

    private var header: some View {
        HStack {
            Text("Chào mừng đến MyNotebook").font(.headline)
            Spacer()
            Button("Bỏ qua") { finish() }
                .buttonStyle(.borderless)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
    }

    private var footer: some View {
        HStack {
            // Progress dots.
            HStack(spacing: 6) {
                ForEach(0...lastStep, id: \.self) { i in
                    Circle().fill(i == step ? Color.accentColor : Color.secondary.opacity(0.3))
                        .frame(width: 7, height: 7)
                }
            }
            Spacer()
            if step > 0 {
                Button("Trước") { step -= 1 }
            }
            Button(step == lastStep ? "Xong" : "Tiếp") { advance() }
                .buttonStyle(.borderedProminent)
                .disabled(!canAdvance)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
    }

    // MARK: - Steps

    @ViewBuilder private var content: some View {
        switch step {
        case 0: welcomeStep
        // Guard: ModelSetupView fires onReady from BOTH its .onChange(isReady) AND its "Bắt đầu"
        // button, so it can call back more than once for one "model ready" event. Only advance
        // OUT of step 1, once — otherwise a second callback skips the notebook step.
        case 1: ModelSetupView(host: engineHost, onReady: { if step == 1 { advance() } })
        case 2: notebookStep
        case 3: sourceStep
        default: chatStep
        }
    }

    private var welcomeStep: some View {
        VStack(spacing: 16) {
            Image(systemName: "book.closed.fill").font(.system(size: 56)).foregroundStyle(Color.accentColor)
            Text("Trợ lý sổ tay AI chạy trên máy của bạn").font(.title2.bold())
                .multilineTextAlignment(.center)
            VStack(alignment: .leading, spacing: 10) {
                bullet("lock.shield", "Dữ liệu ở lại máy — không gửi lên đám mây.")
                bullet("bubble.left.and.text.bubble.right", "Hỏi đáp dựa trên tài liệu của bạn, có trích dẫn nguồn.")
                bullet("sparkles", "Tạo tóm tắt, sơ đồ tư duy, thẻ ghi nhớ, câu hỏi ôn tập.")
            }
            .frame(maxWidth: 380)
        }
    }

    private func bullet(_ icon: String, _ text: String) -> some View {
        Label { Text(text) } icon: { Image(systemName: icon).foregroundStyle(Color.accentColor) }
    }

    private var notebookStep: some View {
        VStack(spacing: 16) {
            Image(systemName: "plus.rectangle.on.folder").font(.system(size: 44)).foregroundStyle(Color.accentColor)
            Text("Tạo sổ tay đầu tiên").font(.title2.bold())
            Text("Mỗi sổ tay gom các nguồn về một chủ đề.").foregroundStyle(.secondary)
            TextField("Tên sổ tay", text: Binding(
                get: { notebook?.title ?? "Sổ tay của tôi" },
                set: { notebook?.title = $0 }
            ))
            .textFieldStyle(.roundedBorder).frame(maxWidth: 320)
            .onAppear { ensureNotebook() }
        }
    }

    private var sourceStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Thêm nguồn đầu tiên").font(.title2.bold())
            Text("Chọn tệp, dán liên kết web, hoặc dán văn bản. Nội dung sẽ được lập chỉ mục để hỏi đáp.")
                .foregroundStyle(.secondary)
            if let notebook {
                AddSourceContent(notebook: notebook,
                                 onFinish: { coordinator?.enqueueResumable(notebook); advance() },
                                 onCancel: nil)   // no cancel inside the wizard step
            }
        }
    }

    private var chatStep: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Hỏi câu đầu tiên").font(.title2.bold())
            Text("Ví dụ:").font(.caption).foregroundStyle(.secondary)
            HStack {
                ForEach(["Tóm tắt nội dung chính?", "Điểm quan trọng nhất là gì?"], id: \.self) { q in
                    Button(q) { chatModel?.draft = q }
                        .buttonStyle(.bordered).font(.caption)
                }
            }
            if let chatModel { ChatView(model: chatModel) }
            else { ProgressView().task { ensureChat() } }
        }
    }

    // MARK: - Advance logic

    private var canAdvance: Bool {
        switch step {
        case 1: return engineHost.isReady   // must install a model before moving on
        default: return true
        }
    }

    private func advance() {
        if step < lastStep { step += 1 } else { finish() }
    }

    private func ensureNotebook() {
        guard notebook == nil else { return }
        let nb = Notebook(title: "Sổ tay của tôi")
        context.insert(nb)
        try? context.save()
        notebook = nb
    }

    private func ensureChat() {
        guard let notebook else { return }
        let s = notebook.ensureHasSession(in: context)
        session = s
        chatModel = ChatViewModel(context: context, notebook: notebook, session: s,
                                  engine: engineHost.engine, embedder: engineHost.embedder, host: engineHost)
    }

    /// Finish or skip. Drains any in-flight first-question turn INSIDE an awaited Task before
    /// tearing the wizard down (matches the delete-drain pattern — a late persist must not land
    /// after onDone flips the view away). Skip hygiene: a created-but-abandoned notebook always
    /// gets a session so the main UI never opens on a half-created object.
    private func finish() {
        let m = chatModel
        let nb = notebook
        Task { @MainActor in
            await m?.cancelActiveTurn()
            if let nb { nb.ensureHasSession(in: context) }
            onDone()
        }
    }
}
