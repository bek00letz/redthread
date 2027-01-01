// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "AskMe",
    platforms: [.macOS(.v26)],
    products: [.library(name: "AskMe", targets: ["AskMe"])],
    dependencies: [
        .package(path: "../PeopleBoard"), .package(path: "../PinboardPage"), .package(path: "../ProjectCore"), .package(path: "../ProjectEditor"),
        .package(path: "../ProjectSession"), .package(path: "../ReadingPages"), .package(path: "../StoryReading"),
    ],
    targets: [
        // One question from the author's own book, when they ask for one, and a place to jot. It knows nothing of windows.
        .target(name: "AskMe", dependencies: [
            .product(name: "PinboardPage", package: "PinboardPage"), .product(name: "ProjectCore", package: "ProjectCore"),
            .product(name: "ProjectEditor", package: "ProjectEditor"), .product(name: "ProjectSession", package: "ProjectSession"),
            .product(name: "StoryReading", package: "StoryReading"),
        ]),
        .testTarget(name: "AskMeTests", dependencies: [
            "AskMe", .product(name: "OffScreen", package: "ProjectEditor"), .product(name: "InventedText", package: "ProjectSession"),
            .product(name: "StoryReading", package: "StoryReading"), .product(name: "StoryCards", package: "StoryReading"),
            // Everything that can stand in the page's place is tried together.
            .product(name: "ReadingPages", package: "ReadingPages"), .product(name: "PeopleBoard", package: "PeopleBoard"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
