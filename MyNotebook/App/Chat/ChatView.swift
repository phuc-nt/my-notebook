import SwiftUI
import NotebookCore

/// The chat surface for a notebook session: message history with tappable citations, a streaming
/// answer bubble, pipeline progress, and an input bar. Tapping a citation opens the source reader.
struct ChatView: View {
    @State var model: ChatViewModel
    @State private var savedNoteTitle: String?
    /// Empty-state CTAs (redesign p3). Optional: the onboarding wizard passes nil (its own flow
    /// already covers install/add — dead buttons would confuse the first-run).
    var hasSources: Bool = true
    var onOpenModelManager: (() -> Void)? = nil
    var onGoToSources: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 0) {
            messageList
            Divider()
            inputBar
        }
        .sheet(item: Binding(get: { model.openSource }, set: { model.openSource = $0 })) { src in
            NavigationStack {
                SourceReaderView(sourceTitle: src.title, fullText: src.fullText, highlight: src.highlight)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Đóng") { model.openSource = nil }
                        }
                    }
            }
        }
    }

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(model.messages) { msg in
                        MessageBubble(message: msg,
                                      onTapCitation: { number in model.openCitation(number: number, in: msg) },
                                      onSaveNote: msg.role == .assistant ? { savedNoteTitle = model.saveToNote(msg).title } : nil)
                        .id(msg.id)
                    }
                    if model.isRunning {
                        streamingBubble.id("streaming")
                    }
                }
                .padding()
            }
            .onChange(of: model.messages.count) {
                if let last = model.messages.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
            }
            .onChange(of: model.streamingAnswer) {
                withAnimation { proxy.scrollTo("streaming", anchor: .bottom) }
            }
            .overlay {
                if model.messages.isEmpty && !model.isRunning {
                    if !model.hasModel {
                        EmptyStateCTA(title: "Cần cài mô hình AI", systemImage: "cpu",
                                      message: "Cài Bộ não AI để bắt đầu hỏi đáp trên máy của bạn.",
                                      buttonTitle: onOpenModelManager != nil ? "Cài mô hình" : nil,
                                      buttonSystemImage: "arrow.down.circle.fill",
                                      buttonAction: onOpenModelManager)
                    } else if !hasSources {
                        EmptyStateCTA(title: "Chưa có nguồn để hỏi", systemImage: "doc.on.doc",
                                      message: "Thêm tài liệu trước — câu trả lời luôn dựa trên nguồn của bạn.",
                                      buttonTitle: onGoToSources != nil ? "Thêm nguồn" : nil,
                                      buttonAction: onGoToSources)
                    } else {
                        EmptyStateCTA(title: "Hỏi về sổ tay của bạn",
                                      systemImage: "bubble.left.and.text.bubble.right",
                                      message: "Nhập câu hỏi bên dưới để bắt đầu.")
                    }
                }
            }
        }
    }

    private var streamingBubble: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let p = model.progress, model.streamingAnswer.isEmpty {
                Label(p.vietnamese, systemImage: "ellipsis")
                    .font(.callout).foregroundStyle(.secondary)
            }
            if !model.streamingAnswer.isEmpty {
                // While streaming, show reasoning as a subtle "đang suy nghĩ" line until the answer
                // body starts; then show the body. Never dump the raw <think> block.
                let body = ReasoningSplitter.answerBody(model.streamingAnswer)
                if body.isEmpty {
                    Label("Đang suy nghĩ…", systemImage: "brain")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    Text(body).textSelection(.enabled)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var inputBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                TextField("Nhập câu hỏi…", text: $model.draft, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(1...4)
                    .onSubmit { Task { await model.send() } }
                Button {
                    Task { await model.send() }
                } label: {
                    Image(systemName: "arrow.up.circle.fill").font(.title2)
                }
                .disabled(model.draft.trimmingCharacters(in: .whitespaces).isEmpty || model.isRunning || !model.hasModel)
            }
            .padding(8)
            if let err = model.errorMessage {
                Text(err).font(.caption).foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8).padding(.bottom, 6)
            }
            if let savedNoteTitle {
                Text("Đã lưu ghi chú: \(savedNoteTitle)").font(.caption).foregroundStyle(.green)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8).padding(.bottom, 6)
                    .task { try? await Task.sleep(nanoseconds: 2_500_000_000); self.savedNoteTitle = nil }
            }
        }
    }
}

/// One message: user (trailing, tinted) or assistant (leading, with tappable citations).
struct MessageBubble: View {
    let message: ChatMessage
    let onTapCitation: (Int) -> Void
    /// Present on assistant bubbles only — "Lưu vào ghi chú" (NotebookLM-style).
    var onSaveNote: (() -> Void)? = nil
    /// Opt-in offline math/table renderer. Default on; Settings can disable. Only kicks in for
    /// assistant answers that actually contain math/tables — plain prose stays on the native
    /// renderer (which has tappable inline citations the WebView doesn't).
    @AppStorage("useWebMathRenderer") private var useWebMathRenderer = true
    @State private var webHeight: CGFloat = 1

    @State private var showReasoning = false

    var body: some View {
        HStack {
            if message.role == .user { Spacer(minLength: 40) }
            Group {
                if message.role == .assistant {
                    let body = ReasoningSplitter.answerBody(message.text)
                    let reasoning = ReasoningSplitter.reasoning(message.text)
                    VStack(alignment: .leading, spacing: 8) {
                        if let reasoning {
                            DisclosureGroup(isExpanded: $showReasoning) {
                                Text(reasoning).font(.caption).foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            } label: {
                                Label("Quá trình suy nghĩ", systemImage: "brain")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        if useWebMathRenderer && Self.needsRichRender(body) {
                            MathMarkdownWebView(markdown: body, height: $webHeight)
                                .frame(height: webHeight)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        } else if body.isEmpty {
                            // Still streaming reasoning, no answer yet.
                            Text("…").foregroundStyle(.secondary)
                        } else {
                            AnswerView(answer: body, onTapCitation: onTapCitation)
                        }
                    }
                } else {
                    Text(message.text)
                }
            }
            .padding(10)
            .background(bubbleBackground)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .contextMenu {
                if let onSaveNote {
                    Button { onSaveNote() } label: { Label("Lưu vào ghi chú", systemImage: "note.text.badge.plus") }
                }
            }
            if message.role == .assistant { Spacer(minLength: 40) }
        }
    }

    /// Cheap pre-scan: only pay the WKWebView cost (which loses inline tappable citations) for
    /// answers that really contain LaTeX or a GFM table. Conservative to avoid stealing citation
    /// tap-through from plain prose that merely contains a `$` or a stray `|`:
    ///  - math: a `$` with a matching closing `$` on the same line (paired), or any `$$`.
    ///  - table: a delimiter row like `|---|---|` (the GFM table signature), not just any pipe.
    static func needsRichRender(_ text: String) -> Bool {
        for line in text.split(separator: "\n") {
            if line.contains("$$") { return true }
            // paired inline math: at least two `$` on the line.
            if line.filter({ $0 == "$" }).count >= 2 { return true }
            // GFM table delimiter row: pipes + dashes only (e.g. |---|:--:|).
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.contains("|") && trimmed.contains("-") &&
               trimmed.allSatisfy({ "|-: ".contains($0) }) && trimmed.count >= 3 {
                return true
            }
        }
        return false
    }

    private var bubbleBackground: Color {
        message.role == .user ? Color.accentColor.opacity(0.15) : Color.secondary.opacity(0.1)
    }
}
