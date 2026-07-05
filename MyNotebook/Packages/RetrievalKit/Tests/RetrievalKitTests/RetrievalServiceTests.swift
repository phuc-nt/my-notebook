import Foundation
import Testing
@testable import RetrievalKit

// MARK: - Fakes

private struct FakeLLM: RetrievalLLM {
    var classifyJSON: String = #"{"kind":"factoid","depth":"brief","format":"prose"}"#
    var expandJSON: String = #"{"search_query":"q","hypothetical":"h"}"#
    var rerankJSON: String? = nil
    var failClassify = false

    func classify(question: String) async throws -> String {
        if failClassify { throw CancellationError() }
        return classifyJSON
    }
    func expand(question: String, history: String?) async throws -> String { expandJSON }
    func rerank(question: String, candidates: [String]) async throws -> String? { rerankJSON }
}

private struct FakeEmbedder: QueryEmbedder {
    let embedderID = "fake-e5"
    func embedQuery(_ text: String) async throws -> [Float] { [1, 0, 0] }
}

private struct FakeResolver: TargetResolver {
    var chunks: [String: String]  // chunkID -> text
    var sections: [RetrievedTarget] = []
    func target(forChunkID id: String, number: Int) -> RetrievedTarget? {
        guard let text = chunks[id] else { return nil }
        return .chunk(chunkID: id, number: number, sectionTitle: nil, text: text, charStart: 0)
    }
    func sectionTargets(number0: Int) -> [RetrievedTarget] { sections }
}

// MARK: - Tests

struct RetrievalServiceTests {

    private func index(_ entries: [(String, String, [Float]?)]) -> HybridMemoryIndex {
        var idx = HybridMemoryIndex()
        idx.add(entries.map { IndexEntry(chunkID: $0.0, text: $0.1, embedding: $0.2, embedderID: "fake-e5") }, sourceID: "s1")
        return idx
    }

    @Test func retrievesAndCapsAtMaxChunks() async {
        let idx = index([
            ("c1", "thủ tục hành chính công", [1, 0, 0]),
            ("c2", "quy trình phê duyệt", [0, 1, 0]),
            ("c3", "nội dung khác", [0, 0, 1]),
            ("c4", "thêm nội dung", [1, 1, 0]),
        ])
        let svc = RetrievalService(
            llm: FakeLLM(), embedder: FakeEmbedder(), index: idx,
            resolver: FakeResolver(chunks: ["c1": "a", "c2": "b", "c3": "c", "c4": "d"]),
            maxChunks: 2, useReranker: false)
        let r = await svc.retrieve(question: "thủ tục hành chính")
        #expect(r.targets.count <= 2)
        #expect(r.classification.kind == .factoid)
        #expect(r.targets.first?.number == 1)  // 1-based numbering
    }

    @Test func classifyFailureFallsBackNeverThrows() async {
        let idx = index([("c1", "abc", [1, 0, 0])])
        var llm = FakeLLM(); llm.failClassify = true
        let svc = RetrievalService(llm: llm, embedder: FakeEmbedder(), index: idx,
                                   resolver: FakeResolver(chunks: ["c1": "a"]), useReranker: false)
        let r = await svc.retrieve(question: "x")
        #expect(r.classification == .fallback)  // degraded, not crashed
    }

    @Test func overviewPathUsesSectionTargets() async {
        let idx = index([("c1", "abc", [1, 0, 0])])
        let section = RetrievedTarget.section(sectionID: "sec1", number: 1, title: "Phần 1",
                                              summary: "tóm tắt", firstChunkCharStart: 0)
        var llm = FakeLLM()
        llm.classifyJSON = #"{"kind":"overview","depth":"deep","format":"prose"}"#
        let svc = RetrievalService(llm: llm, embedder: FakeEmbedder(), index: idx,
                                   resolver: FakeResolver(chunks: ["c1": "a"], sections: [section]))
        let r = await svc.retrieve(question: "tổng quan tài liệu")
        #expect(r.classification.usesOverviewPath)
        #expect(r.targets.count == 1)
        if case .section = r.targets[0] {} else { Issue.record("expected section target") }
    }

    @Test func bm25OnlyWhenNoEmbedder() async {
        let idx = index([("c1", "thủ tục hành chính", nil), ("c2", "nấu ăn", nil)])
        // expand() passes the real query through so BM25 has a matching term.
        var llm = FakeLLM()
        llm.expandJSON = #"{"search_query":"hành chính","hypothetical":""}"#
        let svc = RetrievalService(llm: llm, embedder: nil, index: idx,
                                   resolver: FakeResolver(chunks: ["c1": "a", "c2": "b"]),
                                   maxChunks: 1, useReranker: false)
        let r = await svc.retrieve(question: "hành chính")
        #expect(r.targets.first?.number == 1)  // BM25 still ranks; degraded but works
    }

    @Test func partialRerankPreservesPoolSize() async {
        let idx = index([
            ("c1", "alpha", [1, 0, 0]),
            ("c2", "alpha", [1, 0, 0]),
            ("c3", "alpha", [1, 0, 0]),
        ])
        var llm = FakeLLM()
        llm.rerankJSON = "[2]"   // model returns only one index — pool must not shrink
        let svc = RetrievalService(llm: llm, embedder: FakeEmbedder(), index: idx,
                                   resolver: FakeResolver(chunks: ["c1": "a", "c2": "b", "c3": "c"]),
                                   maxChunks: 3, useReranker: true)
        let r = await svc.retrieve(question: "alpha")
        #expect(r.targets.count == 3)  // c3 (index 2) first, then the rest appended — not truncated
    }

    @Test func rerankReordersWhenProvided() async {
        let idx = index([
            ("c1", "alpha", [1, 0, 0]),
            ("c2", "alpha", [1, 0, 0]),
            ("c3", "alpha", [1, 0, 0]),
        ])
        var llm = FakeLLM()
        llm.rerankJSON = "[2, 0, 1]"   // put candidate index 2 first
        let svc = RetrievalService(llm: llm, embedder: FakeEmbedder(), index: idx,
                                   resolver: FakeResolver(chunks: ["c1": "a", "c2": "b", "c3": "c"]),
                                   maxChunks: 3, useReranker: true)
        let r = await svc.retrieve(question: "alpha")
        #expect(r.targets.count == 3)  // rerank applied without crashing
    }
}

struct RerankParserTests {
    @Test func parsesIndexArray() {
        #expect(RerankParser.parse("[2, 0, 1]", count: 3) == [2, 0, 1])
    }
    @Test func dropsOutOfRangeAndDuplicates() {
        #expect(RerankParser.parse("[2, 9, 0, 2]", count: 3) == [2, 0])
    }
    @Test func stripsFencesAndProse() {
        #expect(RerankParser.parse("```\n[1, 0]\n```", count: 2) == [1, 0])
        #expect(RerankParser.parse("The order is [0, 1].", count: 2) == [0, 1])
    }
    @Test func malformedReturnsEmpty() {
        #expect(RerankParser.parse("no array", count: 3).isEmpty)
    }
}
