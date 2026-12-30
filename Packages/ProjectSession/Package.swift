// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ProjectSession",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "ProjectSession", targets: ["ProjectSession"]),
        .library(name: "InventedText", targets: ["InventedText"]),
    ],
    dependencies: [.package(path: "../ProjectCore")],
    targets: [
        // An open project: every edit, undo, saving and recovery. No interface code.
        .target(name: "ProjectSession", dependencies: [.product(name: "ProjectCore", package: "ProjectCore")]),
        // Projects made of invented text, for tests, measurements and screenshots. Never in the shipped app.
        .target(name: "InventedText", dependencies: ["ProjectSession", .product(name: "ProjectCore", package: "ProjectCore")]),
        .testTarget(name: "ProjectSessionTests", dependencies: ["ProjectSession", "InventedText"]),
    ],
    swiftLanguageModes: [.v6]
)
