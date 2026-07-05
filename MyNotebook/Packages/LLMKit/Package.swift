// swift-tools-version: 6.2
import PackageDescription

// LLMKit wraps the on-device inference engine. Per Spike A: raw mlx-swift-lm ChatSession is the
// primary backend (the FM LanguageModel/MLXLanguageModel protocol does not exist in SDK 26.5);
// Apple SystemLanguageModel + @Generable is an optional zero-download backend used directly from
// FoundationModels (no package dependency needed).
//
// NOTE: MLX Metal shaders only build under xcodebuild (app target), not `swift build`. This
// package therefore builds/type-checks at the CLI but its MLX runtime paths execute only when
// linked into the app target. Pure-logic pieces (catalog, hashing, importer validation) are
// CLI-testable.
let package = Package(
    name: "LLMKit",
    platforms: [.macOS(.v26), .iOS(.v26)],
    products: [
        .library(name: "LLMKit", targets: ["LLMKit"]),
    ],
    dependencies: [
        .package(path: "../NotebookCore"),
        .package(url: "https://github.com/ml-explore/mlx-swift-lm", .upToNextMajor(from: "3.31.3")),
        .package(url: "https://github.com/ml-explore/mlx-swift", from: "0.31.0"),
        .package(url: "https://github.com/huggingface/swift-huggingface", from: "0.9.0"),
        .package(url: "https://github.com/huggingface/swift-transformers", from: "1.3.0"),
    ],
    targets: [
        .target(
            name: "LLMKit",
            dependencies: [
                "NotebookCore",
                .product(name: "MLX", package: "mlx-swift"),
                .product(name: "MLXLLM", package: "mlx-swift-lm"),
                .product(name: "MLXLMCommon", package: "mlx-swift-lm"),
                .product(name: "MLXEmbedders", package: "mlx-swift-lm"),
                .product(name: "MLXHuggingFace", package: "mlx-swift-lm"),
                .product(name: "HuggingFace", package: "swift-huggingface"),
                .product(name: "Tokenizers", package: "swift-transformers"),
            ]
        ),
        .testTarget(name: "LLMKitTests", dependencies: ["LLMKit"]),
    ]
)
