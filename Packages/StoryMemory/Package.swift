// swift-tools-version: 6.2
import PackageDescription

let core: Target.Dependency = .product(name: "ProjectCore", package: "ProjectCore")
let models: Target.Dependency = .product(name: "LanguageModels", package: "LanguageModels")

let package = Package(
    name: "StoryMemory",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "StoryMemory", targets: ["StoryMemory"]),
        .library(name: "AskingNames", targets: ["AskingNames"]),
    ],
    dependencies: [
        .package(path: "../LanguageModels"),
        .package(path: "../ProjectCore"),
    ],
    targets: [
        // Who and where, worked out from the text. No model, no interface, no files, no network.
        .target(name: "StoryMemory", dependencies: [core, models]),
        // Asks a language model for names. Which one is for others to say.
        .target(name: "AskingNames", dependencies: ["StoryMemory", core, models]),
        // The practice stories as projects. Used only by the tests and the recorder.
        .target(name: "PracticeStories", dependencies: ["StoryMemory", core, models]),
        // Run by hand on a Mac with Apple's model, to record its raw answers for the tests.
        .executableTarget(name: "RecordAnswers", dependencies: [
            "StoryMemory", "AskingNames", "PracticeStories", models, .product(name: "AppleLanguageModel", package: "LanguageModels"),
        ]),
        // What the plain rules find without a model. Run by hand.
        .executableTarget(name: "TryNames", dependencies: ["StoryMemory", "PracticeStories", core, models]),
        .testTarget(
            name: "StoryMemoryTests",
            dependencies: ["StoryMemory", "PracticeStories", core, models],
            exclude: ["Fixtures"]
        ),
        // How the answers are read. No model is asked here.
        .testTarget(name: "AskingNamesTests", dependencies: ["AskingNames", "StoryMemory", models]),
    ],
    swiftLanguageModes: [.v6]
)
