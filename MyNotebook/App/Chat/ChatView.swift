import SwiftUI
import NotebookCore

/// The chat surface for a notebook session: message history with tappable citations, a streaming
/// answer bubble, pipeline progress, and an input bar. Tapping a citation opens the source reader.
struct ChatView: View {
    @State var model: ChatViewModel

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
                        MessageBubble(message: msg) { number in
                            model.openCitation(number: number, in: msg)
                        }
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
                    ContentUnavailableView(
                        model.hasModel ? "Hỏi về sổ tay của bạn" : "Cần cài mô hình AI",
                        systemImage: model.hasModel ? "bubble.left.and.text.bubble.right" : "cpu",
                        description: Text(model.hasModel ? "Nhập câu hỏi bên dưới để bắt đầu."
                                                         : "Vào phần cài đặt để tải mô hình.")
                    )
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
                Text(model.streamingAnswer).textSelection(.enabled)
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
        }
    }
}

/// One message: user (trailing, tinted) or assistant (leading, with tappable citations).
struct MessageBubble: View {
    let message: ChatMessage
    let onTapCitation: (Int) -> Void

    var body: some View {
        HStack {
            if message.role == .user { Spacer(minLength: 40) }
            Group {
                if message.role == .assistant {
                    AnswerView(answer: message.text, onTapCitation: onTapCitation)
                } else {
                    Text(message.text)
                }
            }
            .padding(10)
            .background(bubbleBackground)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            if message.role == .assistant { Spacer(minLength: 40) }
        }
    }

    private var bubbleBackground: Color {
        message.role == .user ? Color.accentColor.opacity(0.15) : Color.secondary.opacity(0.1)
    }
}
