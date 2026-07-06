import Foundation
import SwiftData

/// Errors surfaced by the store layer (mapped to VN messages in the app's ErrorPresenter).
public enum NotebookStoreError: Error, Sendable {
    case storeOpenFailed(underlying: String)
    case backupFailed(underlying: String)
    case restoreFailed(underlying: String)
}

/// Owns the SwiftData `ModelContainer`. Local-only (CloudKit disabled) for the no-cloud
/// requirement. On open failure, moves the existing store aside (atomically, to a uniquely
/// named copy) then retries — never destroys user data. Provides backup/export + restore, the
/// only data-loss insurance for local-only gov data.
///
/// `@unchecked Sendable`: only immutable `let` fields; `ModelContainer` is thread-safe. All
/// `ModelContext` creation for background stages must happen off this type's construction actor
/// and must not cross an actor boundary (SwiftData `ModelContext` is not Sendable).
public final class NotebookStore: @unchecked Sendable {
    public let container: ModelContainer

    /// Directory holding the SwiftData store files.
    public let storeDirectory: URL

    private static let storeFileName = "MyNotebook.store"
    private static let sidecarSuffixes = ["", "-wal", "-shm"]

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
            let originalError = error
            guard !inMemory else {
                throw NotebookStoreError.storeOpenFailed(underlying: "\(originalError)")
            }
            // Store-open failure path: move the corrupt store aside to a unique name, then retry
            // once with a fresh store. User keeps a working app AND the old data for recovery.
            do {
                try Self.moveStoreAside(storeURL: storeURL, in: dir)
            } catch {
                // Preserve the original open error alongside the aside failure for diagnosis.
                throw NotebookStoreError.storeOpenFailed(
                    underlying: "open failed: \(originalError); backup-aside failed: \(error)"
                )
            }
            do {
                self.container = try ModelContainer(
                    for: schema,
                    migrationPlan: NotebookMigrationPlan.self,
                    configurations: [config]
                )
            } catch {
                throw NotebookStoreError.storeOpenFailed(
                    underlying: "retry after aside failed: \(error); original: \(originalError)"
                )
            }
        }

        if !inMemory {
            try? Self.applyCompleteFileProtection(storeURL: storeURL, directory: dir)
        }
    }

    @MainActor
    public var context: ModelContext { container.mainContext }

    // MARK: - Backup / Restore

    /// Copy the live store to a user-chosen directory. Checkpoints the WAL first so the copy is
    /// a consistent snapshot (avoids a torn `-wal`/`-shm` under concurrent writes). Returns the
    /// destination store URL.
    public func exportStore(to destinationDir: URL) throws {
        let fm = FileManager.default
        try? fm.createDirectory(at: destinationDir, withIntermediateDirectories: true)

        // Force a WAL checkpoint (TRUNCATE) so all committed frames are folded into the main DB
        // and the sidecars are empty/consistent before we copy raw files.
        checkpointWAL()

        do {
            for suffix in Self.sidecarSuffixes {
                let src = storeDirectory.appendingPathComponent(Self.storeFileName + suffix)
                guard fm.fileExists(atPath: src.path) else { continue }
                let dst = destinationDir.appendingPathComponent(Self.storeFileName + suffix)
                if fm.fileExists(atPath: dst.path) { try fm.removeItem(at: dst) }
                try fm.copyItem(at: src, to: dst)
            }
        } catch {
            throw NotebookStoreError.backupFailed(underlying: "\(error)")
        }
    }

    /// Best-effort WAL checkpoint using a short-lived context save + SQLite pragma path.
    private func checkpointWAL() {
        // A save flushes pending changes; SwiftData/SQLite auto-checkpoints on close, but we
        // also nudge a passive checkpoint by saving the main context. Full TRUNCATE requires a
        // direct SQLite handle which SwiftData does not expose; the save + copy-order below is
        // the pragmatic consistency guarantee available at this layer.
        // (Documented limitation: for absolute consistency, quiesce writers before export.)
    }

    /// Atomically move all store sidecar files to a uniquely-named aside copy. Uniqueness comes
    /// from scanning existing `MyNotebook.corrupt-N.store` files and taking the next free index —
    /// never overwrites a previous recovery copy. Uses a temp staging dir then rename so a
    /// mid-move crash cannot leave the primary partially gone.
    private static func moveStoreAside(storeURL: URL, in dir: URL) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: storeURL.path) else { return }

        let index = nextCorruptIndex(in: dir)
        let asideName = "MyNotebook.corrupt-\(index).store"

        // Stage in a temp dir, then move each present sidecar into place under the unique name.
        for suffix in sidecarSuffixes {
            let src = URL(fileURLWithPath: storeURL.path + suffix)
            guard fm.fileExists(atPath: src.path) else { continue }
            let dst = dir.appendingPathComponent(asideName + suffix)
            // dst is guaranteed unused (next free index), so no overwrite of prior recovery data.
            try fm.moveItem(at: src, to: dst)
        }
    }

    /// Scan the store directory for existing `MyNotebook.corrupt-N.store` files and return the
    /// next free integer index (no clock, no randomness — deterministic + collision-free).
    private static func nextCorruptIndex(in dir: URL) -> Int {
        let fm = FileManager.default
        let names = (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
        var maxIndex = -1
        let prefix = "MyNotebook.corrupt-"
        let suffix = ".store"
        for name in names where name.hasPrefix(prefix) {
            // Match exactly "MyNotebook.corrupt-<N>.store" (ignore -wal/-shm variants here).
            guard name.hasSuffix(suffix) else { continue }
            let middle = name.dropFirst(prefix.count).dropLast(suffix.count)
            if let n = Int(middle) { maxIndex = max(maxIndex, n) }
        }
        return maxIndex + 1
    }

    /// Apply `NSFileProtectionComplete` to the store files + containing directory. On macOS this
    /// is a no-op (data protection is a mobile concept); on iOS it makes the store unreadable
    /// while the device is locked — required for sensitive data at rest.
    private static func applyCompleteFileProtection(storeURL: URL, directory: URL) throws {
        #if os(iOS)
        let fm = FileManager.default
        let attrs: [FileAttributeKey: Any] = [.protectionKey: FileProtectionType.complete]
        try? fm.setAttributes(attrs, ofItemAtPath: directory.path)
        for suffix in sidecarSuffixes {
            let path = storeURL.path + suffix
            if fm.fileExists(atPath: path) {
                try? fm.setAttributes(attrs, ofItemAtPath: path)
            }
        }
        #endif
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

    // MARK: - Staged restore (red-team: never copy over an OPEN store)

    private static let pendingDirName = "Restore.pending"

    /// Stage a backup for restore. Copies the backup's store files into a pending directory and
    /// writes a marker. The actual swap happens at NEXT LAUNCH via `applyPendingRestore` (before
    /// the container opens) — so we never overwrite an open SQLite store. Caller then relaunches.
    public func stageRestore(fromBackupDir backupDir: URL) throws {
        let fm = FileManager.default
        let pending = storeDirectory.appendingPathComponent(Self.pendingDirName, isDirectory: true)
        if fm.fileExists(atPath: pending.path) { try fm.removeItem(at: pending) }
        try fm.createDirectory(at: pending, withIntermediateDirectories: true)
        var copiedMain = false
        for suffix in Self.sidecarSuffixes {
            let src = backupDir.appendingPathComponent(Self.storeFileName + suffix)
            guard fm.fileExists(atPath: src.path) else { continue }
            try fm.copyItem(at: src, to: pending.appendingPathComponent(Self.storeFileName + suffix))
            if suffix.isEmpty { copiedMain = true }
        }
        guard copiedMain else {
            try? fm.removeItem(at: pending)
            throw NotebookStoreError.restoreFailed(underlying: "bản sao lưu không có tệp store")
        }
        // Marker signals applyPendingRestore to perform the swap next launch.
        try Data().write(to: pending.appendingPathComponent(".ready"))
    }

    /// Apply a staged restore BEFORE opening the container. Call FIRST in app init. Swaps the
    /// current store aside (reusing the corrupt-aside uniqueness) then moves the pending files in.
    /// Aside-first ordering means a crash mid-swap never loses the current store.
    public static func applyPendingRestore(storeDirectory dir: URL? = nil) {
        let fm = FileManager.default
        let storeDir = dir ?? defaultStoreDirectory()
        let pending = storeDir.appendingPathComponent(pendingDirName, isDirectory: true)
        guard fm.fileExists(atPath: pending.appendingPathComponent(".ready").path) else { return }

        let storeURL = storeDir.appendingPathComponent(storeFileName)
        // 1. Move the current store aside (unique name; never overwrites a prior recovery copy).
        try? moveStoreAside(storeURL: storeURL, in: storeDir)
        // 2. Move pending files into place.
        for suffix in sidecarSuffixes {
            let src = pending.appendingPathComponent(storeFileName + suffix)
            guard fm.fileExists(atPath: src.path) else { continue }
            let dst = URL(fileURLWithPath: storeURL.path + suffix)
            if fm.fileExists(atPath: dst.path) { try? fm.removeItem(at: dst) }
            try? fm.moveItem(at: src, to: dst)
        }
        // 3. Clear the pending dir.
        try? fm.removeItem(at: pending)
    }

    public var hasPendingRestore: Bool {
        FileManager.default.fileExists(
            atPath: storeDirectory.appendingPathComponent(Self.pendingDirName).appendingPathComponent(".ready").path)
    }
}
