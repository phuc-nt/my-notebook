// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ArtifactKit",
    platforms: [.macOS(.v26), .iOS(.v26)],
    products: [
        .library(name: "ArtifactKit", targets: ["ArtifactKit"]),
    ],
    dependencies: [
        .package(path: "../NotebookCore"),
    ],
    targets: [
        .target(name: "ArtifactKit", dependencies: ["NotebookCore"]),
        .testTarget(name: "ArtifactKitTests", dependencies: ["ArtifactKit"]),
    ]
)
