// swift-tools-version: 6.2
import PackageDescription

let core: Target.Dependency = .product(name: "ProjectCore", package: "ProjectCore")
let memory: Target.Dependency = .product(name: "StoryMemory", package: "StoryMemory")

let package = Package(
    name: "Renaming",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "Renaming", targets: ["Renaming"]),
    ],
    dependencies: [
        .package(path: "../ProjectCore"),
        .package(path: "../StoryMemory"),
    ],
    targets: [
        // What changes when a person or place gets another name. No model, no interface, no files.
        .target(name: "Renaming", dependencies: [core, memory]),
        .testTarget(name: "RenamingTests", dependencies: ["Renaming", core, memory], exclude: ["Fixtures"]),
    ],
    swiftLanguageModes: [.v6]
)
