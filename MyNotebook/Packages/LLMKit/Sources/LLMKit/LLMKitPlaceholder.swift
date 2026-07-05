import Foundation

/// Placeholder marking LLMKit as scaffolded. Real backends (MLXTextEngine via mlx-swift-lm
/// ChatSession + AppleFMTextEngine via SystemLanguageModel) land in Phase 3, where MLX runtime
/// is exercised from the app target (SwiftPM CLI cannot build Metal shaders — see Spike A).
public enum LLMKit {
    public static let scaffolded = true
}
