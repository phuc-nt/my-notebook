import XCTest
import SwiftData
import NotebookCore
import ArtifactKit
import LLMKit
@testable import MyNotebook_macOS

@MainActor
final class ArtifactsViewModelTests: XCTestCase {

    private func seededNotebook(_ ctx: ModelContext) -> Notebook {
        let nb = Notebook(title: "N"); ctx.insert(nb)
        let src = Source(kind: .text, title: "S", fullText: "Nội dung tài liệu học tập.", ingestState: .chunked)
        src.notebook = nb; ctx.insert(src)
        let c = Chunk(text: "Nội dung tài liệu học tập.", charStart: 0, charEnd: 26, orderIndex: 0)
        c.source = src; ctx.insert(c)
        try? ctx.save()
        return nb
    }

    func testGeneratePersistsAndLists() async throws {
        let store = try NotebookStore(inMemory: true)
        let nb = seededNotebook(store.context)
        let engine = FakeQuizEngine()
        let vm = ArtifactsViewModel(context: store.context, notebook: nb, engine: engine)

        XCTAssertTrue(vm.artifacts.isEmpty)
        await vm.generate(.quiz)
        XCTAssertNil(vm.errorMessage)
        XCTAssertEqual(vm.artifacts.count, 1)
        XCTAssertEqual(vm.artifacts.first?.kind, .quiz)

        // Payload round-trips into a valid QuizPayload.
        let data = Data(vm.artifacts.first!.payloadJSON.utf8)
        let quiz = try JSONDecoder().decode(QuizPayload.self, from: data)
        XCTAssertFalse(quiz.questions.isEmpty)
    }

    func testDeleteRemovesArtifact() async throws {
        let store = try NotebookStore(inMemory: true)
        let nb = seededNotebook(store.context)
        let vm = ArtifactsViewModel(context: store.context, notebook: nb, engine: FakeQuizEngine())
        await vm.generate(.quiz)
        XCTAssertEqual(vm.artifacts.count, 1)
        vm.delete(vm.artifacts.first!)
        XCTAssertTrue(vm.artifacts.isEmpty)
    }

    func testNoEngineDisablesGeneration() async throws {
        let store = try NotebookStore(inMemory: true)
        let nb = seededNotebook(store.context)
        let vm = ArtifactsViewModel(context: store.context, notebook: nb, engine: nil)
        XCTAssertFalse(vm.hasEngine)
        await vm.generate(.quiz)  // no-op
        XCTAssertTrue(vm.artifacts.isEmpty)
    }
}

/// Fake engine returning a valid quiz JSON for any prompt (compressor + generator both call complete).
private struct FakeQuizEngine: TextEngine {
    let contextWindow = 4096
    func stream(_ prompt: Prompt) -> AsyncThrowingStream<String, Error> {
        let json = #"{"title":"Ôn tập","questions":[{"prompt":"1+1?","options":["1","2","3","4"],"correctIndex":1,"explanation":"E"}]}"#
        return AsyncThrowingStream { $0.yield(json); $0.finish() }
    }
    func countTokens(_ text: String) async -> Int { text.count / 4 }
}
