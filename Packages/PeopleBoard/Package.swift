// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "PeopleBoard",
    platforms: [.macOS(.v26)],
    products: [.library(name: "PeopleBoard", targets: ["PeopleBoard"])],
    dependencies: [
        .package(path: "../BoardSurface"), .package(path: "../PinboardPage"), .package(path: "../ProjectCore"), .package(path: "../ProjectEditor"),
        .package(path: "../ProjectSession"), .package(path: "../StoryFacts"), .package(path: "../StoryMemory"), .package(path: "../StoryReading"), .package(path: "../StoryTime"),
    ],
    targets: [
        // The people of a book and what they are to each other, drawn from the reading. It knows a reader and nothing of windows.
        .target(name: "PeopleBoard", dependencies: [
            .product(name: "BoardSurface", package: "BoardSurface"), .product(name: "PinboardPage", package: "PinboardPage"),
            .product(name: "ProjectCore", package: "ProjectCore"), .product(name: "ProjectEditor", package: "ProjectEditor"),
            .product(name: "ProjectSession", package: "ProjectSession"), .product(name: "StoryFacts", package: "StoryFacts"),
            .product(name: "StoryMemory", package: "StoryMemory"), .product(name: "StoryReading", package: "StoryReading"),
            .product(name: "StoryCards", package: "StoryReading"), .product(name: "StoryTime", package: "StoryTime"),
        ]),
        .testTarget(name: "PeopleBoardTests", dependencies: [
            "PeopleBoard", .product(name: "PracticeBook", package: "StoryReading"), .product(name: "OffScreen", package: "ProjectEditor"), .product(name: "InventedText", package: "ProjectSession"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
