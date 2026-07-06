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
        case ready(modelID: String)  // chat engine ready
        case failed(String)          // error message (VN)
    }

    public private(set) var state: State = .idle
    public private(set) var engine: (any TextEngine)?
    public private(set) var embedder: MLXEmbeddingProvider?
    public private(set) var loadedModelID: String?

    private let lifecycle = EngineLifecycle()
    public var capabilities: DeviceCapabilities { lifecycle.capabilities }

    public init() {}

    /// The device's recommended default chat model.
    public var recommendedModel: ModelEntry { lifecycle.defaultLLM() }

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

        state = .loading("Đang tải \(entry.displayName)…")
        do {
            let eng = try await MLXTextEngine(entry: entry, contextWindow: 8192)
            state = .loading("Đang tải bộ nhúng…")
            let emb = try await MLXEmbeddingProvider.loadDefaultVietnamese()
            self.engine = eng
            self.embedder = emb
            self.loadedModelID = entry.id
            state = .ready(modelID: entry.id)
        } catch {
            state = .failed("Không tải được mô hình: \(error.localizedDescription)")
        }
    }

    /// Whether a chat engine is ready.
    public var isReady: Bool { if case .ready = state { return true }; return false }
}
