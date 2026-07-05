import Foundation
import Testing
import CryptoKit
@testable import LLMKit

struct ModelDeliveryTests {

    private func tempDir() -> URL {
        let d = URL.temporaryDirectory
            .appendingPathComponent("llmkit-tests", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    /// Build a minimal valid model folder (config + tokenizer + a fake weights file).
    private func makeModelFolder(in parent: URL, arch: String = "Qwen3ForCausalLM",
                                 extraFiles: [String] = []) -> URL {
        let dir = parent.appendingPathComponent("model", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let config = #"{"architectures":["\#(arch)"]}"#
        try? config.data(using: .utf8)!.write(to: dir.appendingPathComponent("config.json"))
        try? "{}".data(using: .utf8)!.write(to: dir.appendingPathComponent("tokenizer.json"))
        try? Data([0x1, 0x2, 0x3]).write(to: dir.appendingPathComponent("model.safetensors"))
        for f in extraFiles {
            try? "x".data(using: .utf8)!.write(to: dir.appendingPathComponent(f))
        }
        return dir
    }

    private func entry(_ role: ModelRole, hashes: [String: String] = [:]) -> ModelEntry {
        ModelEntry(id: "test-model", displayName: "T", hfRepo: "x/y", revision: "main",
                   role: role, sizeGB: 0.1, minRAMGB: 2, tier: .iphone, fileHashes: hashes)
    }

    // MARK: - SHA-256

    @Test func sha256MatchesCryptoKit() throws {
        let dir = tempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let f = dir.appendingPathComponent("data.bin")
        let payload = Data("xin chào".utf8)
        try payload.write(to: f)
        let expected = SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()
        #expect(try ModelStore.sha256(of: f) == expected)
    }

    // MARK: - Import happy path

    @Test func importInstallsModelAtomically() throws {
        let root = tempDir(); defer { try? FileManager.default.removeItem(at: root) }
        let src = tempDir(); defer { try? FileManager.default.removeItem(at: src) }
        let store = ModelStore(root: root)
        let folder = makeModelFolder(in: src)

        #expect(!store.isInstalled("test-model"))
        try ModelImporter(store: store).import(from: folder, as: entry(.llm))
        #expect(store.isInstalled("test-model"))
        #expect(store.installedIDs().contains("test-model"))
        // No staging leftover.
        let staging = root.appendingPathComponent("Import.staging/test-model.importing")
        #expect(!FileManager.default.fileExists(atPath: staging.path))
    }

    // MARK: - Integrity gate

    @Test func importRejectsHashMismatch() throws {
        let root = tempDir(); defer { try? FileManager.default.removeItem(at: root) }
        let src = tempDir(); defer { try? FileManager.default.removeItem(at: src) }
        let store = ModelStore(root: root)
        let folder = makeModelFolder(in: src)
        // Pin a wrong hash for the weights → import must reject.
        let e = entry(.llm, hashes: ["model.safetensors": String(repeating: "0", count: 64)])
        #expect(throws: ModelDeliveryError.self) {
            try ModelImporter(store: store).import(from: folder, as: e)
        }
        #expect(!store.isInstalled("test-model"))  // nothing installed on failure
    }

    @Test func importAcceptsCorrectHash() throws {
        let root = tempDir(); defer { try? FileManager.default.removeItem(at: root) }
        let src = tempDir(); defer { try? FileManager.default.removeItem(at: src) }
        let store = ModelStore(root: root)
        let folder = makeModelFolder(in: src)
        let realHash = try ModelStore.sha256(of: folder.appendingPathComponent("model.safetensors"))
        let e = entry(.llm, hashes: ["model.safetensors": realHash])
        try ModelImporter(store: store).import(from: folder, as: e)
        #expect(store.isInstalled("test-model"))
    }

    // MARK: - Role guard

    @Test func importRejectsEmbedderIntoLLMSlot() throws {
        let root = tempDir(); defer { try? FileManager.default.removeItem(at: root) }
        let src = tempDir(); defer { try? FileManager.default.removeItem(at: src) }
        let store = ModelStore(root: root)
        // An embedder-looking folder (has modules.json) imported as an LLM must be rejected.
        let folder = makeModelFolder(in: src, arch: "BertModel", extraFiles: ["modules.json"])
        #expect(throws: ModelDeliveryError.self) {
            try ModelImporter(store: store).import(from: folder, as: entry(.llm))
        }
    }

    // MARK: - Shape validation

    @Test func importRejectsMissingWeights() throws {
        let root = tempDir(); defer { try? FileManager.default.removeItem(at: root) }
        let src = tempDir(); defer { try? FileManager.default.removeItem(at: src) }
        let store = ModelStore(root: root)
        let dir = src.appendingPathComponent("bad", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try "{}".data(using: .utf8)!.write(to: dir.appendingPathComponent("config.json"))
        try "{}".data(using: .utf8)!.write(to: dir.appendingPathComponent("tokenizer.json"))
        // no .safetensors
        #expect(throws: ModelDeliveryError.self) {
            try ModelImporter(store: store).import(from: dir, as: entry(.llm))
        }
    }

    @Test func removeUninstallsModel() throws {
        let root = tempDir(); defer { try? FileManager.default.removeItem(at: root) }
        let src = tempDir(); defer { try? FileManager.default.removeItem(at: src) }
        let store = ModelStore(root: root)
        try ModelImporter(store: store).import(from: makeModelFolder(in: src), as: entry(.llm))
        #expect(store.isInstalled("test-model"))
        try store.remove("test-model")
        #expect(!store.isInstalled("test-model"))
    }
}
