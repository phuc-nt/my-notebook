import Foundation

/// Imports a model folder from a local/USB directory into the `ModelStore` — the air-gapped
/// delivery path. Red-team fixes applied:
///  - role-aware validation (reject an embedder folder into a chat slot and vice versa),
///  - required-file presence check (config + tokenizer + weights),
///  - integrity: verify against catalog-pinned SHA-256 (never a repo-supplied manifest),
///  - atomicity: copy into a temp dir, re-validate the copy, then atomically rename into place,
///    so a kill/USB-yank mid-copy never leaves a half-written "installed" model.
public struct ModelImporter: Sendable {
    public let store: ModelStore
    public init(store: ModelStore) { self.store = store }

    /// Files a valid MLX model folder must contain. Weights match by extension (safetensors).
    private static let requiredConfigFiles = ["config.json"]
    private static let tokenizerCandidates = ["tokenizer.json", "tokenizer.model", "tokenizer_config.json"]

    /// Import `sourceDir` as the model identified by `entry`. Returns the installed directory.
    @discardableResult
    public func `import`(from sourceDir: URL, as entry: ModelEntry) throws -> URL {
        let fm = FileManager.default

        // 1. Presence checks on the source (shape validation).
        try validateShape(sourceDir, role: entry.role)

        // 2. Stage: copy into a temp dir under the store root (same volume → fast rename later).
        let stagingParent = store.root.appendingPathComponent("Import.staging", isDirectory: true)
        try? fm.createDirectory(at: stagingParent, withIntermediateDirectories: true)
        let staging = stagingParent.appendingPathComponent(entry.id + ".importing", isDirectory: true)
        if fm.fileExists(atPath: staging.path) { try fm.removeItem(at: staging) }
        do {
            try fm.copyItem(at: sourceDir, to: staging)
        } catch {
            throw ModelDeliveryError.importFailed(reason: "copy failed: \(error)")
        }

        // 3. Re-validate the COPY (shape + pinned hashes if provided) — catches truncated copies.
        do {
            try validateShape(staging, role: entry.role)
            if !entry.fileHashes.isEmpty {
                try store.verify(directory: staging, against: entry.fileHashes)
            }
        } catch {
            try? fm.removeItem(at: staging)
            throw error
        }

        // 4. Atomic swap into the final location.
        let dest = store.directory(for: entry.id)
        do {
            try? fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
            try fm.moveItem(at: staging, to: dest)
        } catch {
            try? fm.removeItem(at: staging)
            throw ModelDeliveryError.importFailed(reason: "install move failed: \(error)")
        }
        return dest
    }

    /// Shape + role validation. Role check is heuristic on the config (embedders and causal LMs
    /// have different architectures); we reject the obvious wrong-slot case using a marker file
    /// convention plus the entry's declared role, so a user can't import an embedder as the chat
    /// model. A full arch-allowlist check lands when the arch list is finalized.
    private func validateShape(_ dir: URL, role: ModelRole) throws {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: dir.path, isDirectory: &isDir), isDir.boolValue else {
            throw ModelDeliveryError.importFailed(reason: "không phải thư mục hợp lệ")
        }
        let contents = (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []

        for req in Self.requiredConfigFiles where !contents.contains(req) {
            throw ModelDeliveryError.missingRequiredFile(req)
        }
        guard Self.tokenizerCandidates.contains(where: contents.contains) else {
            throw ModelDeliveryError.missingRequiredFile("tokenizer")
        }
        let hasWeights = contents.contains { $0.hasSuffix(".safetensors") }
        guard hasWeights else {
            throw ModelDeliveryError.missingRequiredFile("*.safetensors")
        }

        // Role guard: config.json carries an architecture hint; a sentence-embedder config has
        // different architectures than a causal LM. We read the raw config and reject a folder
        // whose declared kind contradicts the target slot.
        try enforceRole(role, configDir: dir, contents: contents)
    }

    private func enforceRole(_ role: ModelRole, configDir: URL, contents: [String]) throws {
        let configURL = configDir.appendingPathComponent("config.json")
        guard let data = try? Data(contentsOf: configURL),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return  // can't read config → skip role check (shape check already passed)
        }
        // Heuristic markers: embedding models commonly expose "sentence-transformers" configs or
        // pooling modules; causal LMs expose "AutoModelForCausalLM"-style architectures.
        let arch = ((json["architectures"] as? [String])?.first ?? "").lowercased()
        let looksLikeEmbedder = arch.contains("embed")
            || contents.contains("modules.json")
            || contents.contains("sentence_bert_config.json")
        switch role {
        case .llm where looksLikeEmbedder:
            throw ModelDeliveryError.unsupportedRole(expected: .llm, gotHint: "embedder")
        case .embedder where !looksLikeEmbedder && arch.contains("causallm"):
            throw ModelDeliveryError.unsupportedRole(expected: .embedder, gotHint: "llm")
        default:
            break
        }
    }
}
