// swift-tools-version: 6.2
import PackageDescription

let core: Target.Dependency = .product(name: "ProjectCore", package: "ProjectCore")
let session: Target.Dependency = .product(name: "ProjectSession", package: "ProjectSession")
let memory: Target.Dependency = .product(name: "StoryMemory", package: "StoryMemory")
let facts: Target.Dependency = .product(name: "StoryFacts", package: "StoryFacts")
let time: Target.Dependency = .product(name: "StoryTime", package: "StoryTime")

let package = Package(
    name: "StoryReading",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "StoryReading", targets: ["StoryReading"]),
        .library(name: "AppleReading", targets: ["AppleReading"]),
    ],
    dependencies: [
        .package(path: "../ProjectCore"), .package(path: "../ProjectSession"), .package(path: "../StoryMemory"),
        .package(path: "../StoryFacts"), .package(path: "../StoryTime"),
    ],
    targets: [
        // Reads an open project in the background and says what is known. No model of its own, no interface, no network.
        .target(name: "StoryReading", dependencies: [core, session, memory, facts, time]),
        // Apple's on-device model, and whether it can be used.
        .target(name: "AppleReading", dependencies: [
            "StoryReading", core, .product(name: "AppleSuggester", package: "StoryMemory"), .product(name: "AppleSorter", package: "StoryFacts"),
        ]),
        // An invented book of any length and models that behave badly. Used by the tests and the trial.
        .target(name: "PracticeBook", dependencies: ["StoryReading", core, memory, facts]),
        // Run by hand on a Mac with Apple's model, on invented text.
        .executableTarget(name: "TryReading", dependencies: ["StoryReading", "AppleReading", "PracticeBook", core, session]),
        .testTarget(name: "StoryReadingTests", dependencies: ["StoryReading", "PracticeBook", core, session, memory, facts, time]),
    ],
    swiftLanguageModes: [.v6]
)
