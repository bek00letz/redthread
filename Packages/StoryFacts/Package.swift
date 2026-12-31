// swift-tools-version: 6.2
import PackageDescription

let core: Target.Dependency = .product(name: "ProjectCore", package: "ProjectCore")
let memory: Target.Dependency = .product(name: "StoryMemory", package: "StoryMemory")
let time: Target.Dependency = .product(name: "StoryTime", package: "StoryTime")

let package = Package(
    name: "StoryFacts",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "StoryFacts", targets: ["StoryFacts"]),
        .library(name: "AppleSorter", targets: ["AppleSorter"]),
    ],
    dependencies: [
        .package(path: "../ProjectCore"),
        .package(path: "../StoryMemory"),
        .package(path: "../StoryTime"),
    ],
    targets: [
        // What the text says about people and places. No model, no interface, no files, no network.
        .target(name: "StoryFacts", dependencies: [core, memory, time]),
        // Apple's on-device model, which says what kind of thing a phrase is.
        .target(name: "AppleSorter", dependencies: ["StoryFacts", core]),
        // The practice stories with their marks. Used only by the tests and the recorder.
        .target(name: "PracticeFacts", dependencies: ["StoryFacts", core, memory, time]),
        // Run by hand on a Mac with Apple's model, to record its raw answers for the tests.
        .executableTarget(name: "RecordFacts", dependencies: ["StoryFacts", "AppleSorter", "PracticeFacts", memory]),
        .testTarget(name: "StoryFactsTests", dependencies: ["StoryFacts", "PracticeFacts", core, memory, time], exclude: ["Fixtures"]),
    ],
    swiftLanguageModes: [.v6]
)
