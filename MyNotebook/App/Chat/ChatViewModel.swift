import SwiftUI
import SwiftData
import Observation
import NotebookCore
import RetrievalKit
import LLMKit

/// Drives a chat session: builds the pipeline from the loaded engine + notebook, runs turns,
/// streams the answer into the UI, and persists messages + citations. `@MainActor` + `@Observable`
/// for SwiftUI. The heavy async work (retrieval + generation) runs off the main actor inside the
/// pipeline; only UI state mutations hop back here.
@MainActor
@Observable
final class ChatViewModel {
    var draft: String = ""
    var streamingAnswer: String = ""
    var progress: ChatProgress? = nil
    var isRunning = false
    var errorMessage: String? = nil

    /// A citation the user tapped, resolved to source text + highlight range for the reader.
    struct OpenSource: Identifiable {
        let id = UUID()
        let title: String
        let fullText: String
        let highlight: Range<Int>?
    }
    var openSource: OpenSource? = nil

    private let context: ModelContext
    private let notebook: Notebook
    private let session: ChatSession
    private let engine: (any TextEngine)?
    private let embedder: MLXEmbeddingProvider?
    /// Optional host — bracket each turn so background enrichment yields to interactive chat.
    private weak var host: EngineHost?

    init(context: ModelContext, notebook: Notebook, session: ChatSession,
         engine: (any TextEngine)?, embedder: MLXEmbeddingProvider?, host: EngineHost? = nil) {
        self.context = context
        self.notebook = notebook
        self.session = session
        self.engine = engine
        self.embedder = embedder
        self.host = host
    }

    var messages: [ChatMessage] {
        session.messages.sorted { $0.createdAt < $1.createdAt }
    }

    var hasModel: Bool { engine != nil }

    func send() async {
        let question = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isRunning else { return }
        guard let engine else { errorMessage = "Chưa cài mô hình AI."; return }

        draft = ""
        isRunning = true
        errorMessage = nil
        streamingAnswer = ""

        // Bracket the turn so enrichment yields to chat; always decremented (defer).
        host?.beginInteractiveTurn()
        defer { host?.endInteractiveTurn() }

        // Persist the user message immediately.
        let userMsg = ChatMessage(role: .user, text: question)
        userMsg.session = session
        context.insert(userMsg)
        try? context.save()

        // Build the per-turn pipeline (resolver snapshots the notebook's chunks).
        let index = buildIndex()
        let resolver = SwiftDataTargetResolver(context: context, notebookID: notebook.id)
        let queryEmbedder = embedder.map { MLXQueryEmbedder(provider: $0) }
        let service = RetrievalService(
            llm: EngineRetrievalLLM(engine: engine),
            embedder: queryEmbedder,
            index: index,
            resolver: resolver
        )
        let pipeline = ChatPipeline(retrieval: service, engine: engine, language: .vi)
        let hasSources = !notebook.sources.isEmpty

        do {
            let result = try await pipeline.run(
                question: question,
                hasSources: hasSources,
                onProgress: { [weak self] p in Task { @MainActor in self?.progress = p } },
                onChunk: { [weak self] chunk in Task { @MainActor in self?.streamingAnswer += chunk } }
            )
            // Persist the assistant message + citations.
            let msg = ChatMessage(role: .assistant, text: result.answer)
            msg.session = session
            context.insert(msg)
            for c in result.citations {
                let cite = Citation(markerIndex: c.number, targetKind: c.targetKind, targetID: c.targetID)
                cite.message = msg
                context.insert(cite)
            }
            try? context.save()
        } catch is CancellationError {
            // user cancelled — leave the partial nowhere; drop it.
        } catch {
            errorMessage = "Không tạo được câu trả lời: \(error.localizedDescription)"
        }
        streamingAnswer = ""
        progress = nil
        isRunning = false
    }

    /// Resolve a tapped citation number within a message to its source text + highlight.
    func openCitation(number: Int, in message: ChatMessage) {
        guard let cite = message.citations.first(where: { $0.markerIndex == number }) else { return }
        switch cite.targetKind {
        case .chunk:
            guard let uuid = UUID(uuidString: cite.targetID),
                  let chunk = try? context.fetch(FetchDescriptor<Chunk>(
                    predicate: #Predicate { $0.id == uuid })).first,
                  let source = chunk.source else {
                errorMessage = "Nguồn đã bị xoá."
                return
            }
            openSource = OpenSource(title: source.title, fullText: source.fullText,
                                    highlight: chunk.charStart..<chunk.charEnd)
        case .section:
            guard let uuid = UUID(uuidString: cite.targetID),
                  let section = try? context.fetch(FetchDescriptor<SectionSummary>(
                    predicate: #Predicate { $0.id == uuid })).first,
                  let source = section.source else {
                errorMessage = "Nguồn đã bị xoá."
                return
            }
            openSource = OpenSource(title: source.title, fullText: source.fullText, highlight: nil)
        }
    }

    /// Build the in-memory hybrid index from the notebook's persisted chunks.
    private func buildIndex() -> HybridMemoryIndex {
        var index = HybridMemoryIndex()
        for source in notebook.sources {
            let entries = source.chunks.map {
                IndexEntry(chunkID: $0.id.uuidString, text: $0.enrichedText,
                           embedding: $0.embedding, embedderID: $0.embedderID)
            }
            if !entries.isEmpty { index.add(entries, sourceID: source.id.uuidString) }
        }
        return index
    }
}
