// swift-tools-version: 6.2
import PackageDescription

let core: Target.Dependency = .product(name: "ProjectCore", package: "ProjectCore")

let package = Package(
    name: "StoryMemory",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "StoryMemory", targets: ["StoryMemory"]),
        .library(name: "AppleSuggester", targets: ["AppleSuggester"]),
    ],
    dependencies: [
        .package(path: "../ProjectCore"),
    ],
    targets: [
        // Who and where, worked out from the text. No model, no interface, no files, no network.
        .target(name: "StoryMemory", dependencies: [core]),
        // Apple's on-device model as one source of suggestions.
        .target(name: "AppleSuggester", dependencies: ["StoryMemory"]),
        // The practice stories as projects. Used only by the tests and the recorder.
        .target(name: "PracticeStories", dependencies: ["StoryMemory", core]),
        // Run by hand on a Mac with Apple's model, to record its raw answers for the tests.
        .executableTarget(name: "RecordAnswers", dependencies: ["StoryMemory", "AppleSuggester", "PracticeStories"]),
        // What the plain rules find without a model. Run by hand.
        .executableTarget(name: "TryNames", dependencies: ["StoryMemory", "PracticeStories", core]),
        .testTarget(
            name: "StoryMemoryTests",
            dependencies: ["StoryMemory", "PracticeStories", core],
            exclude: ["Fixtures"]
        ),
        // How Apple's answers are read. The model itself is never asked here.
        .testTarget(name: "AppleSuggesterTests", dependencies: ["AppleSuggester", "StoryMemory"]),
    ],
    swiftLanguageModes: [.v6]
)
