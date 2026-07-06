import Foundation
import Testing
import SwiftData
@testable import NotebookCore

/// `Notebook.orderedSessions` is the single source of truth the chat session picker and the
/// "pick first after delete" rebind both rely on — if they diverged, delete could rebind to a
/// different session than the menu shows. Lock the order (oldest-first by createdAt).
@MainActor
struct OrderedSessionsTests {
    private func store() throws -> ModelContext {
        ModelContext(try NotebookStore(inMemory: true).container)
    }

    @Test func ordersByCreatedAtOldestFirst() throws {
        let ctx = try store()
        let nb = Notebook(title: "NB"); ctx.insert(nb)
        let base = Date(timeIntervalSince1970: 1_000_000)
        // Insert out of chronological order to prove sort, not insertion order.
        let mid = ChatSession(title: "mid", createdAt: base.addingTimeInterval(60)); mid.notebook = nb; ctx.insert(mid)
        let old = ChatSession(title: "old", createdAt: base); old.notebook = nb; ctx.insert(old)
        let new = ChatSession(title: "new", createdAt: base.addingTimeInterval(120)); new.notebook = nb; ctx.insert(new)
        try ctx.save()

        #expect(nb.orderedSessions.map(\.title) == ["old", "mid", "new"])
        // The "first" a delete-rebind would pick equals the menu's first entry.
        #expect(nb.orderedSessions.first?.title == "old")
    }

    @Test func emptyWhenNoSessions() throws {
        let ctx = try store()
        let nb = Notebook(title: "NB"); ctx.insert(nb); try ctx.save()
        #expect(nb.orderedSessions.isEmpty)
    }
}
