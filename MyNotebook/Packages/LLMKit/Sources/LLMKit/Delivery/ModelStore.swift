import Foundation
import CryptoKit

/// Errors from the model delivery layer (mapped to VN messages by the app).
public enum ModelDeliveryError: Error, Sendable, Equatable {
    case hashMismatch(file: String)
    case missingRequiredFile(String)
    case unsupportedRole(expected: ModelRole, gotHint: String)
    case importFailed(reason: String)
    case notInstalled(id: String)
}

/// On-disk layout for installed models: `<root>/Models/<id>/…weights + tokenizer + config`.
/// A model is "installed" when its directory exists and (in distribution builds) its files match
/// the catalog-pinned SHA-256 hashes. The store never trusts a repo-supplied manifest.
public struct ModelStore: Sendable {
    public let root: URL

    public init(root: URL? = nil) {
        self.root = root ?? Self.defaultRoot()
    }

    public func directory(for id: String) -> URL {
        root.appendingPathComponent("Models", isDirectory: true)
            .appendingPathComponent(id, isDirectory: true)
    }

    public func isInstalled(_ id: String) -> Bool {
        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: directory(for: id).path, isDirectory: &isDir)
        return exists && isDir.boolValue
    }

    public func installedIDs() -> [String] {
        let modelsDir = root.appendingPathComponent("Models", isDirectory: true)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: modelsDir.path)) ?? []
        return names.filter { isInstalled($0) }
    }

    /// Delete an installed model directory.
    public func remove(_ id: String) throws {
        let dir = directory(for: id)
        if FileManager.default.fileExists(atPath: dir.path) {
            try FileManager.default.removeItem(at: dir)
        }
    }

    // MARK: - Integrity

    /// SHA-256 hex of a file, streamed so large weight files don't load fully into memory.
    public static func sha256(of fileURL: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        var hasher = SHA256()
        while autoreleasepool(invoking: {
            let chunk = handle.readData(ofLength: 1 << 20) // 1 MiB
            if chunk.isEmpty { return false }
            hasher.update(data: chunk)
            return true
        }) {}
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Verify every file in `expectedHashes` exists under `dir` and matches its pinned hash.
    /// Throws on the first mismatch/missing. Empty `expectedHashes` = skip (dev builds only;
    /// distribution MUST ship populated hashes — enforced at release, not here).
    public func verify(directory dir: URL, against expectedHashes: [String: String]) throws {
        for (relPath, expected) in expectedHashes {
            let fileURL = dir.appendingPathComponent(relPath)
            guard FileManager.default.fileExists(atPath: fileURL.path) else {
                throw ModelDeliveryError.missingRequiredFile(relPath)
            }
            let actual = try Self.sha256(of: fileURL)
            guard actual.caseInsensitiveCompare(expected) == .orderedSame else {
                throw ModelDeliveryError.hashMismatch(file: relPath)
            }
        }
    }

    private static func defaultRoot() -> URL {
        let base = (try? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true
        )) ?? URL.temporaryDirectory
        return base.appendingPathComponent("MyNotebook", isDirectory: true)
    }
}
