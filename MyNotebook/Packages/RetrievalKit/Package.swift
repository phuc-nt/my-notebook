// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "RetrievalKit",
    platforms: [.macOS(.v26), .iOS(.v26)],
    products: [
        .library(name: "RetrievalKit", targets: ["RetrievalKit"]),
    ],
    dependencies: [
        .package(path: "../NotebookCore"),
    ],
    targets: [
        .target(name: "RetrievalKit", dependencies: ["NotebookCore"]),
        .testTarget(name: "RetrievalKitTests", dependencies: ["RetrievalKit"]),
    ]
)
