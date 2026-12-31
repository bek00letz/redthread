// swift-tools-version: 6.2
import PackageDescription

let models: Target.Dependency = .product(name: "LanguageModels", package: "LanguageModels")

let package = Package(
    name: "IdeaReader",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "IdeaReader", targets: ["IdeaReader"]),
        .library(name: "AskingIdeas", targets: ["AskingIdeas"]),
    ],
    dependencies: [
        .package(path: "../LanguageModels"),
        .package(path: "../ProjectCore"),
        // Only for the one way to ask the Mac about words.
        .package(path: "../StoryMemory"),
    ],
    targets: [
        // Sorts what an author said into people, places and scenes. No model, no interface, no files, no network.
        .target(name: "IdeaReader", dependencies: [models, .product(name: "StoryMemory", package: "StoryMemory")]),
        // Asks a language model to do the sorting. Which one is for others to say.
        .target(name: "AskingIdeas", dependencies: ["IdeaReader", models, .product(name: "ProjectCore", package: "ProjectCore")]),
        // The invented ideas, what a good result would be, and the scoring. Used by the tests and the trial.
        .target(name: "PracticeIdeas", dependencies: ["IdeaReader", models]),
        // Run by hand on a Mac with Apple's model, to try it and record its raw answers for the tests.
        .executableTarget(name: "TryIdeas", dependencies: [
            "IdeaReader", "AskingIdeas", "PracticeIdeas", models, .product(name: "AppleLanguageModel", package: "LanguageModels"),
        ]),
        .testTarget(
            name: "IdeaReaderTests", dependencies: ["IdeaReader", "PracticeIdeas", "AskingIdeas", models, .product(name: "PracticeModel", package: "LanguageModels")], exclude: ["Fixtures"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
