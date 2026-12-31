// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "IdeaReader",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "IdeaReader", targets: ["IdeaReader"]),
        .library(name: "AppleIdeaModel", targets: ["AppleIdeaModel"]),
    ],
    dependencies: [
        // Only for the one way to ask the Mac about words.
        .package(path: "../StoryMemory"),
    ],
    targets: [
        // Sorts what an author said into people, places and scenes. No model, no interface, no files, no network.
        .target(name: "IdeaReader", dependencies: [.product(name: "StoryMemory", package: "StoryMemory")]),
        // Apple's on-device model, as the one that does the sorting.
        .target(name: "AppleIdeaModel", dependencies: ["IdeaReader"]),
        // The invented ideas, what a good result would be, and the scoring. Used by the tests and the trial.
        .target(name: "PracticeIdeas", dependencies: ["IdeaReader"]),
        // Run by hand on a Mac with Apple's model, to try it and record its raw answers for the tests.
        .executableTarget(name: "TryIdeas", dependencies: ["IdeaReader", "AppleIdeaModel", "PracticeIdeas"]),
        .testTarget(
            name: "IdeaReaderTests", dependencies: ["IdeaReader", "PracticeIdeas"], exclude: ["Fixtures"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
