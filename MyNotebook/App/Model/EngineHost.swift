import Foundation
import Observation
import LLMKit

/// App-level owner of the loaded on-device models. Loads the chat LLM (+ embedder) via LLMKit
/// (which downloads on first use), tracks state for the UI, enforces the RAM guard, and exposes the
/// engine + embedder to the chat/artifact layers. One instance for the app session.
@MainActor
@Observable
public final class EngineHost {
    public enum State: Equatable {
        case idle                    // nothing loaded
        case loading(String)         // status message
        case downloading(String, Double)  // status + 0...1 progress
        case ready(modelID: String)  // chat engine ready
        case failed(String)          // error message (VN)
    }

    public private(set) var state: State = .idle
    public private(set) var engine: (any TextEngine)?
    public private(set) var embedder: MLXEmbeddingProvider?
    public private(set) var loadedModelID: String?

    /// Count of in-flight interactive (chat) turns. The EnrichmentCoordinator yields (pauses
    /// between chunks) while this is > 0 so background work never starves chat. ChatViewModel
    /// brackets each run with begin/endInteractiveTurn using `defer` so error/cancel paths always
    /// decrement.
    public private(set) var interactiveTurns = 0
    public func beginInteractiveTurn() { interactiveTurns += 1 }
    public func endInteractiveTurn() { interactiveTurns = max(0, interactiveTurns - 1) }

    /// Set by the app to the EnrichmentCoordinator's cancelAll — awaited before a model swap so
    /// old + new weights are never resident together (RAM guard bypass) and no enrichment writes
    /// against a swapped engine.
    public var beforeReload: (@MainActor () async -> Void)?

    private let lifecycle = EngineLifecycle()
    public var capabilities: DeviceCapabilities { lifecycle.capabilities }

    public init() {
        // Cap MLX's GPU buffer cache so it doesn't grow unbounded on RAM-limited iOS devices.
        MLXRuntime.setCacheLimit(mb: 512)
    }

    /// The device's recommended default chat model.
    public var recommendedModel: ModelEntry { lifecycle.defaultLLM() }

    /// Whether this device admits `entry` alongside the default embedder (RAM/arch guard) —
    /// used by the model manager to grey out too-big models WITH a reason instead of hiding them.
    public func lifecycleAdmits(_ entry: ModelEntry) -> Bool {
        if case .admit = lifecycle.admit(entry, alongside: ModelCatalog.defaultEmbedder) { return true }
        return false
    }

    /// Load a catalog chat model (+ the default embedder) for use. Downloads on first run.
    /// Enforces the combined-RAM guard before loading.
    public func load(_ entry: ModelEntry) async {
        // RAM guard: chat + embedder must fit the tier budget.
        let embedderEntry = ModelCatalog.defaultEmbedder
        switch lifecycle.admit(entry, alongside: embedderEntry) {
        case .rejectNotAppleSilicon:
            state = .failed("Cần máy Apple Silicon để chạy mô hình.")
            return
        case .rejectInsufficientRAM:
            state = .failed("Máy không đủ bộ nhớ cho mô hình này. Hãy chọn bản nhỏ hơn.")
            return
        case .admit:
            break
        }

        // Cancel any in-flight enrichment before swapping engines (RAM-guard + stale-write safety).
        if engine != nil { await beforeReload?() }

        // RELEASE the current engine + embedder BEFORE downloading/loading the new one. On iOS the
        // per-app memory limit is tight (~a few GB); keeping the old model resident while loading
        // the new one pushed 4B + a second model past the limit → jetsam (the "đổi sang crash").
        // Dropping the strong refs lets the old model's memory free first.
        if engine != nil {
            self.engine = nil
            self.embedder = nil
            self.loadedModelID = nil
            state = .loading("Đang giải phóng bộ nhớ…")
            // CRITICAL on iOS: dropping the Swift refs does NOT immediately return the old model's
            // memory — the MLXTextEngine actor / ModelContainer is freed by ARC asynchronously (an
            // in-flight stream can still retain it), and MLX's GPU buffer cache is not returned to
            // the OS on ref drop. Loading the next 4B model while the old one is still resident
            // co-resides two models past the per-app limit → jetsam (the "đổi qua lại … crash").
            // A fixed sleep is a guess; instead WAIT for live weight memory to actually drop below
            // ~0.5GB (embedder-sized headroom) before loading, so the two models never overlap.
            // Wait for the old model's live weights to actually leave MLX activeMemory before
            // loading the next one, so two multi-GB models never co-reside → jetsam. A fixed sleep
            // is a guess (ARC frees the actor asynchronously); polling the real number is not.
            _ = await MLXRuntime.drainAfterRelease(settleBytes: 500 * 1024 * 1024, timeout: 12)
        }

        // Disk-space precheck: need ~1.2× the model size free.
        if let free = Self.freeDiskBytes(), free < Int64(entry.sizeGB * 1.2 * 1_000_000_000) {
            state = .failed("Không đủ dung lượng đĩa cho mô hình (\(String(format: "%.1f", entry.sizeGB))GB).")
            return
        }

        state = .downloading("Đang tải \(entry.displayName)…", 0)
        do {
            let eng = try await MLXTextEngine(entry: entry, contextWindow: 8192, onProgress: { [weak self] p in
                Task { @MainActor in
                    if let self, case .downloading = self.state { self.state = .downloading("Đang tải \(entry.displayName)…", p) }
                }
            })
            state = .loading("Đang tải bộ nhúng…")
            let emb = try await MLXEmbeddingProvider.loadDefaultVietnamese()
            self.engine = eng
            self.embedder = emb
            self.loadedModelID = entry.id
            UserDefaults.standard.set(entry.id, forKey: Self.lastModelKey)   // remember for autoload
            state = .ready(modelID: entry.id)
        } catch {
            state = .failed("Không tải được mô hình: \(error.localizedDescription)")
        }
    }

    private static let lastModelKey = "lastLoadedModelID"

    /// On app launch, if a model was loaded before AND its files are already in the hub cache,
    /// load it automatically so the user doesn't see "Cần cài mô hình AI" every time. If it isn't
    /// cached (or download would be needed), stay idle — never auto-download without consent.
    public func autoloadLastModelIfCached() async {
        guard case .idle = state,
              let id = UserDefaults.standard.string(forKey: Self.lastModelKey),
              let entry = ModelCatalog.llms.first(where: { $0.id == id }) else { return }
        guard MLXTextEngine.isCached(entry) else { return }
        await load(entry)
    }

    /// Whether a chat engine is ready.
    public var isReady: Bool { if case .ready = state { return true }; return false }

    /// Free space on the app-support volume, for the download disk precheck.
    static func freeDiskBytes() -> Int64? {
        let url = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                appropriateFor: nil, create: false)) ?? URL.temporaryDirectory
        let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }

    /// Test seam: inject a (possibly fake) engine + real embedder without downloading a chat model.
    public func loadForTest(engine: any TextEngine, embedder: MLXEmbeddingProvider) async throws {
        self.engine = engine
        self.embedder = embedder
        self.loadedModelID = "test"
        state = .ready(modelID: "test")
    }
}
