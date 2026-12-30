// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ProjectEditor",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "ProjectEditor", targets: ["ProjectEditor"]),
    ],
    dependencies: [.package(path: "../ProjectCore"), .package(path: "../ProjectSession")],
    targets: [
        // The page: one section at a time, shown and edited. It knows a session and nothing about windows.
        .target(name: "ProjectEditor", dependencies: [
            .product(name: "ProjectCore", package: "ProjectCore"),
            .product(name: "ProjectSession", package: "ProjectSession"),
        ]),
        .testTarget(name: "ProjectEditorTests", dependencies: [
            "ProjectEditor", .product(name: "InventedText", package: "ProjectSession"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
