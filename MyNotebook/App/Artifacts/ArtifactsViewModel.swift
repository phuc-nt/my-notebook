import SwiftUI
import SwiftData
import Observation
import NotebookCore
import ArtifactKit
import LLMKit

/// Drives artifact generation + library for a notebook. Builds the ArtifactKit generators from
/// the loaded engine, assembles input from the notebook's chunks/sections, persists results.
@MainActor
@Observable
final class ArtifactsViewModel {
    var isGenerating = false
    var progressLabel: String?
    var errorMessage: String?

    private let context: ModelContext
    private let notebook: Notebook
    /// Read the engine LIVE from the host (never snapshot it). A stored `let` engine here would pin
    /// the engine actor for the whole notebook session, so a model swap could not free the old
    /// model's weights → two models co-resident on a RAM-tight iPad → jetsam. `snapshotEngine` is a
    /// test seam used only when there is no host.
    private let host: EngineHost?
    private let snapshotEngine: (any TextEngine)?
    private var engine: (any TextEngine)? { host?.engine ?? snapshotEngine }

    init(context: ModelContext, notebook: Notebook, engine: (any TextEngine)?, host: EngineHost? = nil) {
        self.context = context
        self.notebook = notebook
        self.host = host
        self.snapshotEngine = host == nil ? engine : nil
    }

    var hasEngine: Bool { engine != nil }
    var artifacts: [Artifact] { notebook.artifacts.sorted { $0.createdAt > $1.createdAt } }

    /// Assemble source text for generation: section summaries if present, else chunk texts.
    private func assembleContent() -> [String] {
        let sections = notebook.sectionSummaries
        if !sections.isEmpty { return sections.map { "\($0.title)\n\($0.summary)" } }
        // Fallback: chunk texts in order per source.
        return notebook.sources.flatMap { src in
            src.chunks.sorted { $0.orderIndex < $1.orderIndex }.map(\.text)
        }
    }

    func generate(_ kind: ArtifactKind, extraInstruction: String? = nil) async {
        guard let engine, !isGenerating else { return }
        isGenerating = true; errorMessage = nil
        progressLabel = "Đang tạo…"
        defer { isGenerating = false; progressLabel = nil }

        let llm = EngineArtifactLLM(engine: engine)
        let sections = assembleContent()
        guard !sections.isEmpty else { errorMessage = "Chưa có nội dung nguồn."; return }

        do {
            let compressor = DocumentCompressor(llm: llm)
            let content = try await compressor.prepare(sections: sections)
            let (title, json) = try await run(kind, content: content, llm: llm, extra: extraInstruction)
            let artifact = Artifact(kind: kind, title: title, payloadJSON: json,
                                    schemaVersion: 1, generationInstruction: extraInstruction)
            artifact.notebook = notebook
            context.insert(artifact)
            try context.save()
        } catch is CancellationError {
            // dropped
        } catch let e as ArtifactError {
            errorMessage = artifactErrorMessage(e)
        } catch {
            errorMessage = "Không tạo được tài liệu."
        }
    }

    private func run(_ kind: ArtifactKind, content: String, llm: EngineArtifactLLM,
                     extra: String?) async throws -> (String, String) {
        switch kind {
        case .summary:
            let md = try await SummaryGenerator(llm: llm).generate(content: content, language: .vi, extraInstruction: extra)
            return ("Tóm tắt", encodeString(md))
        case .quiz:
            let q = try await QuizGenerator(llm: llm).generate(content: content, language: .vi, extraInstruction: extra)
            return (q.title, try encode(q))
        case .flashcards:
            let f = try await FlashcardsGenerator(llm: llm).generate(content: content, language: .vi, extraInstruction: extra)
            return ("Thẻ ghi nhớ", try encode(f))
        case .mindmap:
            let m = try await MindmapGenerator(llm: llm).generate(content: content, language: .vi, extraInstruction: extra)
            return (m.label, try encode(m))
        case .infographic:
            let i = try await InfographicGenerator(llm: llm).generate(content: content, language: .vi, extraInstruction: extra)
            return (i.title, try encode(i))
        }
    }

    func delete(_ artifact: Artifact) {
        context.delete(artifact)
        try? context.save()
    }

    // MARK: - payload encoding

    private func encode<T: Encodable>(_ v: T) throws -> String {
        String(decoding: try JSONEncoder().encode(v), as: UTF8.self)
    }
    private func encodeString(_ s: String) -> String {
        (try? encode(["markdown": s])) ?? "{}"
    }

    private func artifactErrorMessage(_ e: ArtifactError) -> String {
        switch e {
        case .generationFailed: return "Mô hình chưa tạo được kết quả hợp lệ. Thử lại?"
        case .validationFailed: return "Kết quả không đúng định dạng. Thử lại?"
        case .emptyInput: return "Chưa có nội dung nguồn."
        }
    }
}
