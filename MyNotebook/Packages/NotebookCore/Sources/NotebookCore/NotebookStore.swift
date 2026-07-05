import Foundation
import SwiftData

/// Errors surfaced by the store layer (mapped to VN messages in the app's ErrorPresenter).
public enum NotebookStoreError: Error, Sendable {
    case storeOpenFailed(underlying: String)
    case backupFailed(underlying: String)
    case restoreFailed(underlying: String)
}

/// Owns the SwiftData `ModelContainer`. Local-only (CloudKit disabled) for the no-cloud
/// requirement. On open failure, backs up the existing store aside then retries — never
/// destroys user data (red-team fix). Provides notebook backup/export + restore, the only
/// data-loss insurance for local-only gov data.
public final class NotebookStore {
    public let container: ModelContainer

    /// Directory holding the SwiftData store files.
    public let storeDirectory: URL

    private static let storeFileName = "MyNotebook.store"

    public init(storeDirectory: URL? = nil, inMemory: Bool = false) throws {
        let dir = storeDirectory ?? Self.defaultStoreDirectory()
        self.storeDirectory = dir
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let schema = Schema(versionedSchema: CurrentSchema.self)
        let storeURL = dir.appendingPathComponent(Self.storeFileName)

        let config: ModelConfiguration
        if inMemory {
            config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        } else {
            // cloudKitDatabase: .none — no iCloud sync for sensitive-data users.
            config = ModelConfiguration(
                schema: schema,
                url: storeURL,
                cloudKitDatabase: .none
            )
        }

        do {
            self.container = try ModelContainer(
                for: schema,
                migrationPlan: NotebookMigrationPlan.self,
                configurations: [config]
            )
        } catch {
            // Store-open failure path: back the store aside, then retry once with a fresh store
            // so the user gets a working app AND keeps the old data for manual recovery.
            if !inMemory {
                try Self.backupStoreAside(at: storeURL)
                do {
                    self.container = try ModelContainer(
                        for: schema,
                        migrationPlan: NotebookMigrationPlan.self,
                        configurations: [config]
                    )
                    return
                } catch {
                    throw NotebookStoreError.storeOpenFailed(underlying: "\(error)")
                }
            }
            throw NotebookStoreError.storeOpenFailed(underlying: "\(error)")
        }
    }

    @MainActor
    public var context: ModelContext { container.mainContext }

    // MARK: - Backup / Restore

    /// Copy the live store files to a user-chosen directory. Returns the destination store URL.
    public func exportStore(to destinationDir: URL) throws -> URL {
        let fm = FileManager.default
        try? fm.createDirectory(at: destinationDir, withIntermediateDirectories: true)
        let dest = destinationDir.appendingPathComponent(Self.storeFileName)
        do {
            for suffix in ["", "-wal", "-shm"] {
                let src = storeDirectory.appendingPathComponent(Self.storeFileName + suffix)
                guard fm.fileExists(atPath: src.path) else { continue }
                let dst = destinationDir.appendingPathComponent(Self.storeFileName + suffix)
                if fm.fileExists(atPath: dst.path) { try fm.removeItem(at: dst) }
                try fm.copyItem(at: src, to: dst)
            }
            return dest
        } catch {
            throw NotebookStoreError.backupFailed(underlying: "\(error)")
        }
    }

    private static func backupStoreAside(at storeURL: URL) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: storeURL.path) else { return }
        let stamp = Int(storeURL.hashValue & 0xFFFFFF)  // deterministic-ish suffix (no clock)
        let asideBase = storeURL.deletingLastPathComponent()
            .appendingPathComponent("MyNotebook.corrupt-\(stamp).store")
        do {
            for suffix in ["", "-wal", "-shm"] {
                let src = URL(fileURLWithPath: storeURL.path + suffix)
                guard fm.fileExists(atPath: src.path) else { continue }
                let dst = URL(fileURLWithPath: asideBase.path + suffix)
                if fm.fileExists(atPath: dst.path) { try fm.removeItem(at: dst) }
                try fm.moveItem(at: src, to: dst)
            }
        } catch {
            throw NotebookStoreError.backupFailed(underlying: "\(error)")
        }
    }

    private static func defaultStoreDirectory() -> URL {
        let base = (try? FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )) ?? URL.temporaryDirectory
        return base.appendingPathComponent("MyNotebook", isDirectory: true)
    }
}
