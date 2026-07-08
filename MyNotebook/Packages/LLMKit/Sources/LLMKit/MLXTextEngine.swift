import Foundation
import MLXLLM
import MLXLMCommon
import MLXHuggingFace
import HuggingFace
import Tokenizers  // required: #huggingFaceLoadModelContainer macro expands to Tokenizers refs

/// Primary backend (Spike A verdict): raw mlx-swift-lm `ChatSession`. Loads a model container,
/// streams responses, counts tokens via the model tokenizer. MLX Metal shaders only build under
/// xcodebuild, so this runs from the app target — not `swift build`.
///
/// Actor-isolated: `ModelContainer` is not freely Sendable, so it stays inside the actor. Each
/// `stream` call creates a FRESH `ChatSession` (statelessness): a `ChatSession` accumulates a KV
/// cache across turns, so sharing one across unrelated one-shot callers (ingest, retrieval,
/// artifacts) would leak context between them and monotonically fill the window. One-shot is the
/// correct default here; a dedicated multi-turn chat path (Phase 6) manages its own session.
public actor MLXTextEngine: TextEngine {
    private let container: ModelContainer
    public nonisolated let contextWindow: Int

    /// Load a model by its `LLMRegistry` configuration via the default HF downloader.
    /// `onProgress` receives 0...1 download progress (first run only; cached loads jump to 1).
    public init(configuration: ModelConfiguration, contextWindow: Int = 8192,
                onProgress: (@Sendable (Double) -> Void)? = nil) async throws {
        let container: ModelContainer
        if let onProgress {
            container = try await #huggingFaceLoadModelContainer(configuration: configuration) { progress in
                onProgress(progress.fractionCompleted)
            }
        } else {
            container = try await #huggingFaceLoadModelContainer(configuration: configuration)
        }
        self.container = container
        self.contextWindow = contextWindow
    }

    /// Load from a catalog entry (callers/tests use this — no MLX types leak out of LLMKit).
    public init(entry: ModelEntry, contextWindow: Int = 8192,
                onProgress: (@Sendable (Double) -> Void)? = nil) async throws {
        let config = ModelConfiguration(id: entry.hfRepo, revision: entry.revision)
        try await self.init(configuration: config, contextWindow: contextWindow, onProgress: onProgress)
    }

    /// Whether a model's weights are already in the local hub cache (so loading needs NO network).
    /// swift-transformers stores snapshots under Documents/huggingface/models/<repo>. Used for
    /// launch autoload — only auto-load an already-downloaded model, never trigger a silent fetch.
    public static func isCached(_ entry: ModelEntry) -> Bool {
        cachedRepoDir(for: entry) != nil
    }

    /// Locate the on-disk snapshot dir for a model repo, if fully downloaded. swift-transformers
    /// uses the HF-hub cache layout under **Library/Caches/huggingface/hub**:
    ///   models--<namespace>--<name>/snapshots/<commit-hash>/…  (repo "/" becomes "--")
    /// (verified on device — NOT the older Documents/huggingface/models/<repo>). We resolve the
    /// repo dir, then a snapshot subdir that actually holds weights.
    static func cachedRepoDir(for entry: ModelEntry) -> URL? {
        let fm = FileManager.default
        guard let caches = try? fm.url(for: .cachesDirectory, in: .userDomainMask,
                                       appropriateFor: nil, create: false) else { return nil }
        let repoFolder = "models--" + entry.hfRepo.replacingOccurrences(of: "/", with: "--")
        let snapshots = caches.appendingPathComponent("huggingface/hub/\(repoFolder)/snapshots", isDirectory: true)
        guard let snaps = try? fm.contentsOfDirectory(at: snapshots,
                includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { return nil }
        for snap in snaps where hasWeights(at: snap) { return snap }
        return nil
    }

    private static func hasWeights(at dir: URL) -> Bool {
        guard let en = FileManager.default.enumerator(atPath: dir.path) else { return false }
        var hasConfig = false, hasWeights = false
        for case let f as String in en {
            if f.hasSuffix(".safetensors") { hasWeights = true }
            if f.hasSuffix("config.json") { hasConfig = true }
            if hasConfig && hasWeights { return true }
        }
        return hasConfig && hasWeights
    }

    #if DEBUG
    /// Prints where we looked and what exists, so the real hub cache path can be confirmed on device.
    public static func logCacheProbe(for entry: ModelEntry) {
        let fm = FileManager.default
        func listing(_ label: String, _ dir: URL) {
            let items = (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
            print("‹cache-probe› \(label): \(dir.path) -> \(items.prefix(12))")
        }
        for base: FileManager.SearchPathDirectory in [.documentDirectory, .applicationSupportDirectory, .cachesDirectory] {
            if let root = try? fm.url(for: base, in: .userDomainMask, appropriateFor: nil, create: false) {
                listing("\(base.rawValue)", root)
                listing("\(base.rawValue)/huggingface", root.appendingPathComponent("huggingface"))
            }
        }
        print("‹cache-probe› isCached(\(entry.hfRepo)) = \(isCached(entry)); found = \(cachedRepoDir(for: entry)?.path ?? "nil")")
    }
    #endif

    public nonisolated func stream(_ prompt: Prompt) -> AsyncThrowingStream<String, Error> {
        let text: String
        if let system = prompt.system, !system.isEmpty {
            text = system + "\n\n" + prompt.user
        } else {
            text = prompt.user
        }
        return AsyncThrowingStream { continuation in
            // Capture the actor WEAKLY. A strong capture here pins the engine actor (and its multi-GB
            // ModelContainer) for as long as the generation Task is alive — and on a model swap the
            // app nils its only other ref, expecting ARC to free the old model. If any stream Task
            // outlives its consumer (early exit, an un-awaited retrieval sub-call, a continuation
            // whose termination handler lingers), a strong self would keep the old model resident,
            // its weights never leave MLX activeMemory, and loading the next 4B model co-resides two
            // models → jetsam (observed: after a chat turn the old engine's `deinit` never fired and
            // the pre-load memory drain stayed pinned at ~2.3GB). Weak self makes that impossible:
            // once the app drops the engine, an orphaned stream finishes empty instead of pinning it.
            let task = Task { [weak self] in
                guard let self else { continuation.finish(); return }
                do {
                    try await self.run(text: text, into: continuation)
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: TextEngineError.generationFailed(reason: "\(error)"))
                }
            }
            // Cooperative cancellation: draining stops → onTermination → task.cancel() → the
            // `for try await` below observes cancellation between chunks and stops generation.
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Actor-isolated generation loop. Fresh session per call = stateless one-shot generation.
    private func run(text: String, into continuation: AsyncThrowingStream<String, Error>.Continuation) async throws {
        let session = ChatSession(container)
        for try await chunk in session.streamResponse(to: text) {
            try Task.checkCancellation()
            continuation.yield(chunk)
        }
    }

    public func countTokens(_ text: String) async -> Int {
        await container.encode(text).count
    }
}
