// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "PinboardPage",
    platforms: [.macOS(.v26)],
    products: [.library(name: "PinboardPage", targets: ["PinboardPage"])],
    dependencies: [
        .package(path: "../BoardSurface"), .package(path: "../ProjectCore"), .package(path: "../ProjectEditor"),
        .package(path: "../ProjectSession"), .package(path: "../WordFiles"),
        // For a test only: no picture leaves the app with its hidden details, whichever way it goes.
        .package(path: "../PrintedPages"),
    ],
    targets: [
        // The pinboard of a book: what a pin looks like, how things get there, and what belongs to whom. It knows a session
        // and nothing of windows, of the page or of how people are found.
        .target(name: "PinboardPage", dependencies: [
            .product(name: "BoardSurface", package: "BoardSurface"), .product(name: "ProjectCore", package: "ProjectCore"),
            .product(name: "ProjectEditor", package: "ProjectEditor"), .product(name: "ProjectSession", package: "ProjectSession"),
            .product(name: "WordFiles", package: "WordFiles"),
        ]),
        .testTarget(name: "PinboardPageTests", dependencies: [
            "PinboardPage", .product(name: "OffScreen", package: "ProjectEditor"), .product(name: "InventedText", package: "ProjectSession"),
            .product(name: "Packing", package: "ProjectCore"), .product(name: "PrintedPages", package: "PrintedPages"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
