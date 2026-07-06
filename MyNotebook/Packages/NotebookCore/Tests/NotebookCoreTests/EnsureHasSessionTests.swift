import Foundation
import Testing
import SwiftData
@testable import NotebookCore

/// `Notebook.ensureHasSession` is the onboarding skip-hygiene primitive: a created-but-abandoned
/// notebook must never be left session-less. Tests the REAL method both the wizard's finish() and
/// its ensureChat() call — not a reimplementation.
@MainActor
struct EnsureHasSessionTests {
    private func store() throws -> ModelContext {
        ModelContext(try NotebookStore(inMemory: true).container)
    }

    @Test func createsSessionWhenNone() throws {
        let ctx = try store()
        let nb = Notebook(title: "Sổ tay"); ctx.insert(nb); try ctx.save()
        #expect(nb.orderedSessions.isEmpty)

        let s = nb.ensureHasSession(in: ctx)

        #expect(nb.orderedSessions.count == 1)
        #expect(nb.orderedSessions.first?.id == s.id)
    }

    @Test func isIdempotentReusingExistingSession() throws {
        let ctx = try store()
        let nb = Notebook(title: "Sổ tay"); ctx.insert(nb)
        let existing = ChatSession(title: "Có sẵn"); existing.notebook = nb; ctx.insert(existing)
        try ctx.save()

        let s1 = nb.ensureHasSession(in: ctx)
        let s2 = nb.ensureHasSession(in: ctx)

        #expect(nb.orderedSessions.count == 1, "ensureHasSession created a duplicate session")
        #expect(s1.id == existing.id)
        #expect(s2.id == existing.id)
    }
}
