import Foundation
import Testing
import SwiftData
@testable import NotebookCore

/// `Notebook.orderedSessions` is the single source of truth the chat session picker, the session
/// browser, and the "pick first after delete" rebind all rely on. Order = RECENCY (updatedAt
/// desc, tie-break createdAt desc) — `first` is the MOST RECENT (the one to resume by default).
@MainActor
struct OrderedSessionsTests {
    private func store() throws -> ModelContext {
        ModelContext(try NotebookStore(inMemory: true).container)
    }

    @Test func ordersByRecencyMostRecentFirst() throws {
        let ctx = try store()
        let nb = Notebook(title: "NB"); ctx.insert(nb)
        let base = Date(timeIntervalSince1970: 1_000_000)
        let mid = ChatSession(title: "mid", createdAt: base.addingTimeInterval(60)); mid.notebook = nb; ctx.insert(mid)
        let old = ChatSession(title: "old", createdAt: base); old.notebook = nb; ctx.insert(old)
        let new = ChatSession(title: "new", createdAt: base.addingTimeInterval(120)); new.notebook = nb; ctx.insert(new)
        try ctx.save()

        // Default updatedAt == createdAt → recency order == created-desc here.
        #expect(nb.orderedSessions.map(\.title) == ["new", "mid", "old"])
        #expect(nb.orderedSessions.first?.title == "new")

        // Bump an OLD session's activity → it jumps to the front (recency, not creation).
        old.updatedAt = base.addingTimeInterval(999)
        #expect(nb.orderedSessions.first?.title == "old", "recency ordering ignores updatedAt")
    }

    @Test func emptyWhenNoSessions() throws {
        let ctx = try store()
        let nb = Notebook(title: "NB"); ctx.insert(nb); try ctx.save()
        #expect(nb.orderedSessions.isEmpty)
    }
}
