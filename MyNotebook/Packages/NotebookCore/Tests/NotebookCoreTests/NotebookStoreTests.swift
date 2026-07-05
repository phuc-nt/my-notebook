import Foundation
import Testing
import SwiftData
@testable import NotebookCore

@MainActor
struct NotebookStoreTests {

    private func tempDir() -> URL {
        let base = URL.temporaryDirectory
            .appendingPathComponent("mynotebook-tests", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    @Test func onDiskStorePersistsAcrossReopen() throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        do {
            let store = try NotebookStore(storeDirectory: dir)
            store.context.insert(Notebook(title: "Bền vững"))
            try store.context.save()
        }
        // Reopen: data must survive.
        let reopened = try NotebookStore(storeDirectory: dir)
        let count = try reopened.context.fetchCount(FetchDescriptor<Notebook>())
        #expect(count == 1)
    }

    @Test func corruptStoreIsMovedAsideNotDestroyed() throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        // Write a bogus file at the store path so ModelContainer open fails.
        let storeURL = dir.appendingPathComponent("MyNotebook.store")
        try "not a sqlite database".data(using: .utf8)!.write(to: storeURL)

        // Open should recover (move aside + fresh store), not throw, not delete the bad file.
        let store = try NotebookStore(storeDirectory: dir)
        #expect(try store.context.fetchCount(FetchDescriptor<Notebook>()) == 0)

        // The corrupt data must be preserved under a corrupt-N name (recovery copy).
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        #expect(names.contains { $0.hasPrefix("MyNotebook.corrupt-0.store") })
    }

    @Test func exportProducesReadableCopy() throws {
        let dir = tempDir()
        let dest = tempDir()
        defer {
            try? FileManager.default.removeItem(at: dir)
            try? FileManager.default.removeItem(at: dest)
        }

        let store = try NotebookStore(storeDirectory: dir)
        store.context.insert(Notebook(title: "Xuất"))
        try store.context.save()

        try store.exportStore(to: dest)

        // The exported store opens and contains the data.
        let restored = try NotebookStore(storeDirectory: dest)
        #expect(try restored.context.fetchCount(FetchDescriptor<Notebook>()) == 1)
    }
}
