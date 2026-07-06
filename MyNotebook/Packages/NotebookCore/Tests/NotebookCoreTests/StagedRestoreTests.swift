import Foundation
import Testing
import SwiftData
@testable import NotebookCore

@MainActor
struct StagedRestoreTests {
    private func tempDir() -> URL {
        let d = URL.temporaryDirectory.appendingPathComponent("restore-tests", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    @Test func backupStageApplyRoundTrip() throws {
        let storeDir = tempDir(); defer { try? FileManager.default.removeItem(at: storeDir) }
        let backupDir = tempDir(); defer { try? FileManager.default.removeItem(at: backupDir) }

        // 1. Create a store with a notebook, export it as a backup.
        do {
            let store = try NotebookStore(storeDirectory: storeDir)
            store.context.insert(Notebook(title: "Bản gốc"))
            try store.context.save()
            try store.exportStore(to: backupDir)
        }

        // 2. Wipe the notebook (simulate user mistake), verify it's gone.
        do {
            let store = try NotebookStore(storeDirectory: storeDir)
            let nbs = try store.context.fetch(FetchDescriptor<Notebook>())
            for nb in nbs { store.context.delete(nb) }
            try store.context.save()
            #expect(try store.context.fetchCount(FetchDescriptor<Notebook>()) == 0)

            // 3. Stage restore from the backup (does NOT touch the open store — copies to pending).
            try store.stageRestore(fromBackupDir: backupDir)
            #expect(store.hasPendingRestore)
        }

        // 4. Next "launch": apply pending restore BEFORE opening, then open.
        NotebookStore.applyPendingRestore(storeDirectory: storeDir)
        let restored = try NotebookStore(storeDirectory: storeDir)
        let names = try restored.context.fetch(FetchDescriptor<Notebook>()).map(\.title)
        #expect(names == ["Bản gốc"])   // restored
    }

    @Test func killBeforeApplyKeepsPendingSafe() throws {
        let storeDir = tempDir(); defer { try? FileManager.default.removeItem(at: storeDir) }
        let backupDir = tempDir(); defer { try? FileManager.default.removeItem(at: backupDir) }

        do {
            let store = try NotebookStore(storeDirectory: storeDir)
            store.context.insert(Notebook(title: "Backup"))
            try store.context.save()
            try store.exportStore(to: backupDir)
        }
        let store = try NotebookStore(storeDirectory: storeDir)
        try store.stageRestore(fromBackupDir: backupDir)
        // Simulate a crash before applyPendingRestore: pending + marker survive on disk.
        #expect(store.hasPendingRestore)
        // A later launch still applies it.
        NotebookStore.applyPendingRestore(storeDirectory: storeDir)
        let reopened = try NotebookStore(storeDirectory: storeDir)
        #expect(try reopened.context.fetchCount(FetchDescriptor<Notebook>()) == 1)
    }

    @Test func stageRejectsBackupWithoutStoreFile() throws {
        let storeDir = tempDir(); defer { try? FileManager.default.removeItem(at: storeDir) }
        let emptyBackup = tempDir(); defer { try? FileManager.default.removeItem(at: emptyBackup) }
        let store = try NotebookStore(storeDirectory: storeDir)
        #expect(throws: NotebookStoreError.self) {
            try store.stageRestore(fromBackupDir: emptyBackup)
        }
    }
}
