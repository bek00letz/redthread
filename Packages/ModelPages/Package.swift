// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ModelPages",
    platforms: [.macOS(.v26)],
    products: [.library(name: "ModelPages", targets: ["ModelPages"])],
    dependencies: [
        .package(path: "../LanguageModels"), .package(path: "../OnlineModels"), .package(path: "../ProjectCore"), .package(path: "../ProjectEditor"),
        .package(path: "../ProjectSession"),
        .package(path: "../StoryReading"), .package(path: "../Wording"),
    ],
    targets: [
        // Which model does which job, adding one, and the question before a book is sent. It has no network and no keychain:
        // both are handed in, and tests hand in invented ones.
        .target(name: "ModelPages", dependencies: [
            .product(name: "LanguageModels", package: "LanguageModels"), .product(name: "OnlineModels", package: "OnlineModels"),
            .product(name: "OnlineClient", package: "OnlineModels"), .product(name: "ProjectCore", package: "ProjectCore"),
            .product(name: "ProjectEditor", package: "ProjectEditor"), .product(name: "ProjectSession", package: "ProjectSession"), .product(name: "StoryReading", package: "StoryReading"),
            .product(name: "AppleReading", package: "StoryReading"), .product(name: "Wording", package: "Wording"),
        ]),
        .testTarget(name: "ModelPagesTests", dependencies: [
            "ModelPages", .product(name: "OnlineHelper", package: "OnlineModels"), .product(name: "OffScreen", package: "ProjectEditor"),
            .product(name: "InventedText", package: "ProjectSession"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
