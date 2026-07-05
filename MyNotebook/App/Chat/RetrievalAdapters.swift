import Foundation
import SwiftData
import RetrievalKit
import LLMKit
import NotebookCore

/// Adapts a `TextEngine` to RetrievalKit's `RetrievalLLM` (classify / expand / rerank prompts).
/// Prompts adapted from studentutils-extracted-prompts.md §2, §4b, §5.
public struct EngineRetrievalLLM: RetrievalLLM {
    private let engine: any TextEngine
    public init(engine: any TextEngine) { self.engine = engine }

    public func classify(question: String) async throws -> String {
        let system = """
        You classify a user's question about a study notebook. Output ONLY a JSON object, no prose,
        no code fences: {"kind":"<k>","depth":"<d>","format":"<f>","parts":[...]}
        kind: definition|explanation|howto|comparison|enumeration|factoid|summary|reasoning|overview|other
        depth: brief|standard|deep   format: prose|bullets|steps|table
        An overview/"tổng quan"/"nội dung chính" question is kind "overview" and depth "deep".
        Classify by MEANING in any language. If it asks several distinct things, split into "parts".
        """
        return try await engine.complete(Prompt(system: system, user: question))
    }

    public func expand(question: String, history: String?) async throws -> String {
        let system = """
        Prepare a search for a study notebook. Output ONLY JSON, no prose/fences:
        {"search_query":"<standalone query>","hypothetical":"<short imaginary answer>"}
        search_query: standalone query in the user's language (do NOT translate); inline context if
        it's a follow-up; ≤25 words. hypothetical: 1–3 sentence imaginary answer in the user's
        language using study-document terminology (accuracy irrelevant — it's fed to search).
        """
        let user = history.map { "Conversation:\n\($0)\nLatest: \(question)" } ?? question
        return try await engine.complete(Prompt(system: system, user: user))
    }

    public func rerank(question: String, candidates: [String]) async throws -> String? {
        let numbered = candidates.enumerated().map { "[\($0.offset)] \($0.element)" }.joined(separator: "\n")
        let system = """
        You are a search reranker. Score each numbered chunk for how directly it answers the
        question. Output ONLY a JSON array of chunk indices, most→least relevant, e.g. [2,0,1].
        Use only the shown indices. No explanations, no code fences.
        """
        return try await engine.complete(Prompt(system: system, user: "Question: \(question)\n\n\(numbered)"))
    }
}

/// Adapts an `MLXEmbeddingProvider` to RetrievalKit's `QueryEmbedder`.
public struct MLXQueryEmbedder: QueryEmbedder {
    private let provider: MLXEmbeddingProvider
    public let embedderID: String
    public init(provider: MLXEmbeddingProvider) {
        self.provider = provider
        self.embedderID = provider.embedderID
    }
    public func embedQuery(_ text: String) async throws -> [Float] {
        try await provider.embed([text]).first ?? []
    }
}

/// Resolves chunk/section ids to `RetrievedTarget`s. Built from a Sendable SNAPSHOT captured on
/// the MainActor at construction, so the async retrieval pipeline (which runs off the MainActor)
/// can resolve targets without touching SwiftData across concurrency contexts. Rebuilt per turn
/// (cheap at MVP scale); a notebook rarely changes mid-question.
public struct SwiftDataTargetResolver: TargetResolver {
    private struct ChunkInfo: Sendable { let text: String; let section: String?; let charStart: Int }
    private struct SectionInfo: Sendable { let id: String; let title: String; let summary: String; let firstChunkCharStart: Int }

    private let chunks: [String: ChunkInfo]
    private let sections: [SectionInfo]

    /// Capture the notebook's chunks + section summaries into a plain snapshot. Call on MainActor.
    /// Chunks are filtered to `notebookID` (privacy: never resolve another notebook's chunk text).
    @MainActor
    public init(context: ModelContext, notebookID: UUID) {
        let allChunks = (try? context.fetch(FetchDescriptor<Chunk>())) ?? []
        var chunkMap: [String: ChunkInfo] = [:]
        // Order-index → charStart within a source, to resolve section firstChunkCharStart.
        var startBySourceOrder: [String: Int] = [:]
        for c in allChunks where c.source?.notebook?.id == notebookID {
            chunkMap[c.id.uuidString] = ChunkInfo(text: c.enrichedText, section: c.sectionTitle, charStart: c.charStart)
            if let sid = c.source?.id.uuidString { startBySourceOrder["\(sid)#\(c.orderIndex)"] = c.charStart }
        }
        self.chunks = chunkMap

        let allSections = (try? context.fetch(FetchDescriptor<SectionSummary>())) ?? []
        self.sections = allSections.filter { $0.notebook?.id == notebookID }.map { s in
            let key = (s.source?.id.uuidString).map { "\($0)#\(s.startChunk)" }
            let start = key.flatMap { startBySourceOrder[$0] } ?? 0
            return SectionInfo(id: s.id.uuidString, title: s.title, summary: s.summary, firstChunkCharStart: start)
        }
    }

    public func target(forChunkID id: String, number: Int) -> RetrievedTarget? {
        guard let info = chunks[id] else { return nil }
        return .chunk(chunkID: id, number: number, sectionTitle: info.section, text: info.text, charStart: info.charStart)
    }

    public func sectionTargets(number0: Int) -> [RetrievedTarget] {
        sections.enumerated().map { (i, s) in
            .section(sectionID: s.id, number: number0 + i, title: s.title, summary: s.summary,
                     firstChunkCharStart: s.firstChunkCharStart)
        }
    }
}
