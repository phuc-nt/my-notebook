import XCTest
import SwiftData
import RetrievalKit
import LLMKit
import NotebookCore
@testable import MyNotebook_macOS

/// C1-mirror regression (red team CRITICAL): a chat turn that is cancelled — because the user
/// deleted or switched away from its session mid-stream — must NOT write an assistant message or
/// citations against that (possibly deleted) session. Uses a slow, cancellation-respecting fake
/// engine so cancellation is deterministic (no real model / no timing luck).
@MainActor
final class ChatTurnCancellationTests: XCTestCase {

    /// Fake engine that streams a few chunks slowly, honoring Task cancellation between chunks —
    /// mirrors how MLXTextEngine yields and how ChatPipeline calls Task.checkCancellation.
    struct SlowFakeEngine: TextEngine {
        let contextWindow = 2048
        func countTokens(_ text: String) async -> Int { text.count / 4 }
        func stream(_ prompt: Prompt) -> AsyncThrowingStream<String, Error> {
            AsyncThrowingStream { continuation in
                let task = Task {
                    do {
                        for i in 0..<20 {
                            try Task.checkCancellation()
                            try await Task.sleep(nanoseconds: 30_000_000) // 30ms/chunk
                            continuation.yield("từ\(i) ")
                        }
                        continuation.finish()
                    } catch {
                        continuation.finish(throwing: error)
                    }
                }
                continuation.onTermination = { _ in task.cancel() }
            }
        }
    }

    func testCancelMidTurnDoesNotPersistAssistantMessage() async throws {
        let store = try NotebookStore(inMemory: true)
        let ctx = ModelContext(store.container)
        let nb = Notebook(title: "NB")
        ctx.insert(nb)
        // Seed a source + chunk so hasSources is true and BM25 retrieval returns a target — the
        // turn then actually enters the streaming path where cancellation must bite.
        let src = Source(kind: .text, title: "Quy định",
                         fullText: "Quy trình phê duyệt hồ sơ gồm ba bước.")
        src.notebook = nb; ctx.insert(src)
        let chunk = Chunk(text: "Quy trình phê duyệt hồ sơ gồm ba bước.", charStart: 0, charEnd: 38, orderIndex: 0)
        chunk.source = src; ctx.insert(chunk)
        let session = ChatSession(title: "S")
        session.notebook = nb
        ctx.insert(session)
        try ctx.save()

        let vm = ChatViewModel(context: ctx, notebook: nb, session: session,
                               engine: SlowFakeEngine(), embedder: nil, host: nil)
        vm.draft = "Quy trình phê duyệt gồm mấy bước?"

        // Start the turn but do NOT await it; let a couple of chunks stream, then cancel.
        let sendTask = Task { await vm.send() }
        try await Task.sleep(nanoseconds: 80_000_000) // ~2-3 chunks in
        await vm.cancelActiveTurn()
        _ = await sendTask.value

        // The user message persists (written before generation); the assistant message must NOT.
        let msgs = try ctx.fetch(FetchDescriptor<ChatMessage>())
        let assistantCount = msgs.filter { $0.roleRaw == ChatRole.assistant.rawValue }.count
        XCTAssertEqual(assistantCount, 0, "cancelled turn wrote an assistant message")
        XCTAssertFalse(vm.isRunning, "isRunning not reset after cancel")

        // No citations either.
        let cites = try ctx.fetch(FetchDescriptor<Citation>())
        XCTAssertEqual(cites.count, 0, "cancelled turn wrote citations")
    }

    /// The real C1 trigger: cancel-then-delete the notebook mid-turn. Mirrors deleteNotebooks'
    /// ordering (drain FIRST, then cascade-delete) and asserts the cascade wipes everything with
    /// no assistant message left orphaned/written after the delete.
    func testDrainThenDeleteMidTurnLeavesNoOrphanWrites() async throws {
        let store = try NotebookStore(inMemory: true)
        let ctx = ModelContext(store.container)
        let nb = Notebook(title: "NB"); ctx.insert(nb)
        let src = Source(kind: .text, title: "Quy định",
                         fullText: "Quy trình phê duyệt hồ sơ gồm ba bước.")
        src.notebook = nb; ctx.insert(src)
        let chunk = Chunk(text: "Quy trình phê duyệt hồ sơ gồm ba bước.", charStart: 0, charEnd: 38, orderIndex: 0)
        chunk.source = src; ctx.insert(chunk)
        let session = ChatSession(title: "S"); session.notebook = nb; ctx.insert(session)
        try ctx.save()

        let vm = ChatViewModel(context: ctx, notebook: nb, session: session,
                               engine: SlowFakeEngine(), embedder: nil, host: nil)
        vm.draft = "Quy trình phê duyệt gồm mấy bước?"
        let sendTask = Task { await vm.send() }
        try await Task.sleep(nanoseconds: 80_000_000)

        // Production ordering: drain the turn, THEN delete the notebook (cascade).
        await vm.cancelActiveTurn()
        _ = await sendTask.value
        ctx.delete(nb)
        try ctx.save()

        // Cascade removed everything; nothing was written post-delete.
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<ChatMessage>()), 0)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Citation>()), 0)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<ChatSession>()), 0)
    }

    /// Multi-session isolation: two sessions in a notebook keep their own messages; deleting one
    /// cascade-removes only its messages, leaving the other's intact.
    func testSessionsAreIsolatedAndDeleteCascadesOnlyItsOwn() throws {
        let store = try NotebookStore(inMemory: true)
        let ctx = ModelContext(store.container)
        let nb = Notebook(title: "NB"); ctx.insert(nb)
        let s1 = ChatSession(title: "A"); s1.notebook = nb; ctx.insert(s1)
        let s2 = ChatSession(title: "B"); s2.notebook = nb; ctx.insert(s2)
        let m1 = ChatMessage(role: .user, text: "câu hỏi A"); m1.session = s1; ctx.insert(m1)
        let m2 = ChatMessage(role: .user, text: "câu hỏi B"); m2.session = s2; ctx.insert(m2)
        try ctx.save()

        XCTAssertEqual(s1.messages.count, 1)
        XCTAssertEqual(s2.messages.count, 1)

        ctx.delete(s1)
        try ctx.save()

        let remaining = try ctx.fetch(FetchDescriptor<ChatSession>())
        XCTAssertEqual(remaining.map(\.title), ["B"])
        let msgs = try ctx.fetch(FetchDescriptor<ChatMessage>())
        XCTAssertEqual(msgs.map(\.text), ["câu hỏi B"], "delete cascaded the wrong session's messages")
    }

    func testCancelWhenIdleIsNoOp() async throws {
        let store = try NotebookStore(inMemory: true)
        let ctx = ModelContext(store.container)
        let nb = Notebook(title: "NB"); ctx.insert(nb)
        let session = ChatSession(title: "S"); session.notebook = nb; ctx.insert(session)
        try ctx.save()
        let vm = ChatViewModel(context: ctx, notebook: nb, session: session,
                               engine: SlowFakeEngine(), embedder: nil, host: nil)
        await vm.cancelActiveTurn() // must not crash / hang
        XCTAssertFalse(vm.isRunning)
    }
}
