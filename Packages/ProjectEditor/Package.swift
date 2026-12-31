// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ProjectEditor",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "ProjectEditor", targets: ["ProjectEditor"]),
        // For the tests of whoever shows something beside the page.
        .library(name: "OffScreen", targets: ["OffScreen"]),
    ],
    dependencies: [.package(path: "../ProjectCore"), .package(path: "../ProjectSession"), .package(path: "../WordFiles")],
    targets: [
        // The page: one section at a time, shown and edited. It knows a session and nothing about windows.
        .target(name: "ProjectEditor", dependencies: [
            .product(name: "ProjectCore", package: "ProjectCore"),
            .product(name: "ProjectSession", package: "ProjectSession"),
            // What other apps put on the clipboard is read by whoever reads their files.
            .product(name: "WordFiles", package: "WordFiles"),
        ]),
        // Keeps the tests off a person's screen and away from their clipboard, only by being linked.
        .target(name: "OffScreen", path: "Tests/OffScreen", linkerSettings: [.linkedFramework("AppKit")]),
        .testTarget(name: "ProjectEditorTests", dependencies: [
            "ProjectEditor", "OffScreen", .product(name: "InventedText", package: "ProjectSession"), .product(name: "WordFiles", package: "WordFiles"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
