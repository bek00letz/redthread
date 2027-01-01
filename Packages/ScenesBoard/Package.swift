// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ScenesBoard",
    platforms: [.macOS(.v26)],
    products: [.library(name: "ScenesBoard", targets: ["ScenesBoard"])],
    dependencies: [
        .package(path: "../BoardSurface"), .package(path: "../PeopleBoard"), .package(path: "../PinboardPage"), .package(path: "../ProjectCore"), .package(path: "../ProjectEditor"),
        .package(path: "../ProjectSession"), .package(path: "../StoryFacts"), .package(path: "../StoryMemory"), .package(path: "../StoryReading"), .package(path: "../StoryTime"),
    ],
    targets: [
        // Who is where in the book, and with whom, as lines like those of a subway. Drawn from the reading. It also holds the page
        // the boards share, with the switch between them.
        .target(name: "ScenesBoard", dependencies: [
            .product(name: "BoardSurface", package: "BoardSurface"), .product(name: "PeopleBoard", package: "PeopleBoard"), .product(name: "PinboardPage", package: "PinboardPage"),
            .product(name: "ProjectCore", package: "ProjectCore"), .product(name: "ProjectEditor", package: "ProjectEditor"),
            .product(name: "ProjectSession", package: "ProjectSession"), .product(name: "StoryFacts", package: "StoryFacts"),
            .product(name: "StoryMemory", package: "StoryMemory"), .product(name: "StoryReading", package: "StoryReading"),
            .product(name: "StoryCards", package: "StoryReading"), .product(name: "StoryTime", package: "StoryTime"),
        ]),
        .testTarget(name: "ScenesBoardTests", dependencies: [
            "ScenesBoard", .product(name: "PracticeBook", package: "StoryReading"), .product(name: "OffScreen", package: "ProjectEditor"), .product(name: "InventedText", package: "ProjectSession"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
