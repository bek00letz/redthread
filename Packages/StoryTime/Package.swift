// swift-tools-version: 6.2
import PackageDescription

let core: Target.Dependency = .product(name: "ProjectCore", package: "ProjectCore")
let memory: Target.Dependency = .product(name: "StoryMemory", package: "StoryMemory")

let package = Package(
    name: "StoryTime",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "StoryTime", targets: ["StoryTime"]),
    ],
    dependencies: [
        .package(path: "../ProjectCore"),
        .package(path: "../StoryMemory"),
    ],
    targets: [
        // Dates, ages and distances in the text, and what follows when one moves. No model, no interface, no files.
        .target(name: "StoryTime", dependencies: [core, memory]),
        .testTarget(name: "StoryTimeTests", dependencies: ["StoryTime", core, memory], exclude: ["Fixtures"]),
    ],
    swiftLanguageModes: [.v6]
)
