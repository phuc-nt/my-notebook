// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "NotebookCore",
    platforms: [.macOS(.v26), .iOS(.v26)],
    products: [
        .library(name: "NotebookCore", targets: ["NotebookCore"]),
    ],
    targets: [
        .target(name: "NotebookCore"),
        .testTarget(name: "NotebookCoreTests", dependencies: ["NotebookCore"]),
    ]
)
