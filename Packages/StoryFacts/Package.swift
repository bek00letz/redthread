// swift-tools-version: 6.2
import PackageDescription

let core: Target.Dependency = .product(name: "ProjectCore", package: "ProjectCore")
let models: Target.Dependency = .product(name: "LanguageModels", package: "LanguageModels")
let memory: Target.Dependency = .product(name: "StoryMemory", package: "StoryMemory")
let time: Target.Dependency = .product(name: "StoryTime", package: "StoryTime")

let package = Package(
    name: "StoryFacts",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "StoryFacts", targets: ["StoryFacts"]),
        .library(name: "AskingPhrases", targets: ["AskingPhrases"]),
        .library(name: "AskingTies", targets: ["AskingTies"]),
        .library(name: "AskingFacts", targets: ["AskingFacts"]),
    ],
    dependencies: [
        .package(path: "../LanguageModels"),
        .package(path: "../ProjectCore"),
        .package(path: "../StoryMemory"),
        .package(path: "../StoryTime"),
    ],
    targets: [
        // What the text says about people and places. No model, no interface, no files, no network.
        .target(name: "StoryFacts", dependencies: [core, models, memory, time]),
        // Asks a language model what kind of thing a phrase is. Which one is for others to say.
        .target(name: "AskingPhrases", dependencies: ["StoryFacts", core, models, memory]),
        // Asks a language model how the people of a chapter are tied to each other.
        .target(name: "AskingTies", dependencies: ["StoryFacts", core, models]),
        // Asks a language model what a chapter says about its people and places.
        .target(name: "AskingFacts", dependencies: ["StoryFacts", core, models, memory]),
        // The practice stories with their marks. Used only by the tests and the recorder.
        .target(name: "PracticeFacts", dependencies: ["StoryFacts", core, models, memory, time]),
        // Run by hand on a Mac with Apple's model, to record its raw answers for the tests.
        .executableTarget(name: "RecordFacts", dependencies: [
            "StoryFacts", "AskingPhrases", "PracticeFacts", memory, models, .product(name: "AppleLanguageModel", package: "LanguageModels"),
        ]),
        .testTarget(name: "StoryFactsTests", dependencies: ["StoryFacts", "AskingTies", "AskingFacts", "PracticeFacts", core, models, memory, time], exclude: ["Fixtures"]),
    ],
    swiftLanguageModes: [.v6]
)
