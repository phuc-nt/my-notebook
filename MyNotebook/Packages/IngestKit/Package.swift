// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "IngestKit",
    platforms: [.macOS(.v26), .iOS(.v26)],
    products: [
        .library(name: "IngestKit", targets: ["IngestKit"]),
    ],
    dependencies: [
        .package(path: "../NotebookCore"),
    ],
    targets: [
        .target(name: "IngestKit", dependencies: ["NotebookCore"]),
        .testTarget(
            name: "IngestKitTests",
            dependencies: ["IngestKit", "NotebookCore"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
