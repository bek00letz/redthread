// swift-tools-version: 6.2
import PackageDescription

let core: Target.Dependency = .product(name: "ProjectCore", package: "ProjectCore")
let session: Target.Dependency = .product(name: "ProjectSession", package: "ProjectSession")
let models: Target.Dependency = .product(name: "LanguageModels", package: "LanguageModels")
let memory: Target.Dependency = .product(name: "StoryMemory", package: "StoryMemory")
let facts: Target.Dependency = .product(name: "StoryFacts", package: "StoryFacts")
let renaming: Target.Dependency = .product(name: "Renaming", package: "Renaming")
let time: Target.Dependency = .product(name: "StoryTime", package: "StoryTime")

let package = Package(
    name: "StoryReading",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "StoryReading", targets: ["StoryReading"]),
        .library(name: "AppleReading", targets: ["AppleReading"]),
        .library(name: "StoryCards", targets: ["StoryCards"]),
        .library(name: "PracticeBook", targets: ["PracticeBook"]),
    ],
    dependencies: [
        .package(path: "../LanguageModels"), .package(path: "../ProjectCore"), .package(path: "../ProjectSession"), .package(path: "../StoryMemory"),
        .package(path: "../StoryFacts"), .package(path: "../StoryTime"), .package(path: "../Renaming"),
    ],
    targets: [
        // Reads an open project in the background and says what is known. No model of its own, no interface, no network.
        .target(name: "StoryReading", dependencies: [core, session, models, memory, facts, time]),
        // The jobs of the reading, asked of one model. Apple's is the one there is.
        .target(name: "AppleReading", dependencies: [
            "StoryReading", core, models, .product(name: "AppleLanguageModel", package: "LanguageModels"),
            .product(name: "AskingNames", package: "StoryMemory"), .product(name: "AskingPhrases", package: "StoryFacts"), .product(name: "AskingTies", package: "StoryFacts"),
            .product(name: "AskingFacts", package: "StoryFacts"),
        ]),
        // What the cards of people and places say, in words and in order. No interface.
        .target(name: "StoryCards", dependencies: ["StoryReading", core, session, memory, facts, time, renaming]),
        // An invented book of any length and models that behave badly. Used by the tests and the trial.
        .target(name: "PracticeBook", dependencies: ["StoryReading", core, models, memory, facts]),
        // Run by hand on a Mac with Apple's model, on invented text.
        .executableTarget(name: "TryReading", dependencies: ["StoryReading", "AppleReading", "PracticeBook", core, session, facts]),
        .testTarget(name: "StoryReadingTests", dependencies: [
            "StoryReading", "AppleReading", "StoryCards", "PracticeBook", core, session, models, .product(name: "InventedText", package: "ProjectSession"), memory, facts, time, renaming,
            .product(name: "PracticeModel", package: "LanguageModels"),
        ], exclude: ["Fixtures"]),
    ],
    swiftLanguageModes: [.v6]
)
