import Foundation

/// Role of a catalog entry. Red-team fix: embedder is a first-class entry with its own
/// arch-validation, and import must reject an embedder into the chat slot (and vice versa).
public enum ModelRole: String, Sendable, Codable {
    case llm
    case embedder
}

/// Device tier a model targets, used to pick a sensible default by RAM.
public enum DeviceTier: String, Sendable, Codable {
    case iphone
    case ipad
    case mac
}

/// A curated model entry. `hfRepo` is the mlx-community repo id; `revision` is pinned to an
/// immutable commit for integrity; `fileHashes` (SHA-256 per file) are baked into the app and
/// verified after download/import — never trust a repo-supplied manifest (circular).
public struct ModelEntry: Sendable, Identifiable, Codable {
    public let id: String            // stable key, e.g. "qwen3-1.7b-4bit"
    public let displayName: String
    public let hfRepo: String
    public let revision: String
    public let role: ModelRole
    public let sizeGB: Double
    public let minRAMGB: Int
    public let tier: DeviceTier
    /// SHA-256 hex per weight/tokenizer file. Empty in MVP-dev until populated from a trusted
    /// first download; MUST be filled before Phase 10 distribution (integrity gate).
    public let fileHashes: [String: String]

    public init(id: String, displayName: String, hfRepo: String, revision: String,
                role: ModelRole, sizeGB: Double, minRAMGB: Int, tier: DeviceTier,
                fileHashes: [String: String] = [:]) {
        self.id = id
        self.displayName = displayName
        self.hfRepo = hfRepo
        self.revision = revision
        self.role = role
        self.sizeGB = sizeGB
        self.minRAMGB = minRAMGB
        self.tier = tier
        self.fileHashes = fileHashes
    }
}

/// The curated catalog. Model ids map to real `LLMRegistry`/`EmbedderRegistry` configs verified
/// present in Spike A. Revisions are placeholders ("main") until pinned before distribution.
public enum ModelCatalog {
    public static let llms: [ModelEntry] = [
        ModelEntry(id: "qwen3-1.7b-4bit", displayName: "Qwen3 1.7B (nhỏ, cho iPhone)",
                   hfRepo: "mlx-community/Qwen3-1.7B-4bit", revision: "main",
                   role: .llm, sizeGB: 1.0, minRAMGB: 6, tier: .iphone),
        // minRAMGB tuned for Apple Silicon unified memory (efficient): ~2× the 4-bit weight
        // size + headroom for KV cache, the e5 embedder, and the OS. The earlier 8/16/32 values
        // were Mac-desktop-conservative and wrongly blocked an 8GB iPad Pro M4 from Gemma E2B /
        // Qwen 4B, which it runs comfortably. The 0.6 RAM-budget fraction is the real ceiling.
        ModelEntry(id: "gemma4-e2b-4bit", displayName: "Gemma 4 E2B (cân bằng)",
                   hfRepo: "mlx-community/gemma-4-e2b-it-4bit", revision: "main",
                   role: .llm, sizeGB: 1.6, minRAMGB: 6, tier: .iphone),
        ModelEntry(id: "qwen3-4b-4bit", displayName: "Qwen3 4B (chất lượng cao)",
                   hfRepo: "mlx-community/Qwen3-4B-4bit", revision: "main",
                   role: .llm, sizeGB: 2.3, minRAMGB: 8, tier: .ipad),
        ModelEntry(id: "qwen3-8b-4bit", displayName: "Qwen3 8B (mạnh nhất)",
                   hfRepo: "mlx-community/Qwen3-8B-4bit", revision: "main",
                   role: .llm, sizeGB: 4.5, minRAMGB: 16, tier: .mac),
    ]

    /// Embedder shipped alongside the chat model (installed as one bundle in onboarding).
    /// `multilingual_e5_small` is confirmed present in MLXEmbedders (Spike A) and multilingual —
    /// the Spike B benchmark default for Vietnamese.
    public static let embedders: [ModelEntry] = [
        ModelEntry(id: "multilingual-e5-small", displayName: "Bộ nhúng đa ngôn ngữ (E5 small)",
                   hfRepo: "intfloat/multilingual-e5-small", revision: "main",
                   role: .embedder, sizeGB: 0.5, minRAMGB: 4, tier: .iphone),
    ]

    public static var all: [ModelEntry] { llms + embedders }

    /// Tiny model for smoke tests only (not user-facing) — keeps CI downloads small while still
    /// exercising the real MLX Metal path end-to-end.
    public static let smokeTestLLM = ModelEntry(
        id: "smollm-135m-4bit", displayName: "SmolLM 135M (test)",
        hfRepo: "mlx-community/SmolLM-135M-Instruct-4bit", revision: "main",
        role: .llm, sizeGB: 0.1, minRAMGB: 2, tier: .iphone)

    /// Default LLM for a machine with `ramGB` physical memory. Picks the largest entry the RAM
    /// tier supports; falls back to the smallest.
    public static func defaultLLM(forRAMGB ramGB: Int) -> ModelEntry {
        let affordable = llms.filter { $0.minRAMGB <= ramGB }
        // Largest model the RAM supports; else the smallest catalog entry; else the smoke model
        // (only reachable if `llms` were ever emptied — no force-unwrap trap for future edits).
        return affordable.max(by: { $0.minRAMGB < $1.minRAMGB })
            ?? llms.min(by: { $0.minRAMGB < $1.minRAMGB })
            ?? smokeTestLLM
    }

    /// The single MVP embedder.
    public static var defaultEmbedder: ModelEntry { embedders[0] }
}
