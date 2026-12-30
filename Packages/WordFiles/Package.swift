// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "WordFiles",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "WordFiles", targets: ["WordFiles"]),
    ],
    dependencies: [
        .package(path: "../ProjectCore"),
    ],
    targets: [
        // Word files in and out. No interface, no network, nothing beyond what macOS brings.
        .target(name: "WordFiles", dependencies: [.product(name: "ProjectCore", package: "ProjectCore")]),
        .testTarget(
            name: "WordFilesTests",
            dependencies: ["WordFiles", .product(name: "ProjectCore", package: "ProjectCore")],
            resources: [.copy("Fixtures")]
        ),
    ],
    swiftLanguageModes: [.v6]
)
