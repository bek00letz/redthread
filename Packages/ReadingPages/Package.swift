// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ReadingPages",
    platforms: [.macOS(.v26)],
    products: [.library(name: "ReadingPages", targets: ["ReadingPages"])],
    dependencies: [
        .package(path: "../PrintedPages"), .package(path: "../ProjectCore"), .package(path: "../ProjectEditor"), .package(path: "../ProjectSession"),
    ],
    targets: [
        // The book as pages on the screen, in the place of the writing page. Only for looking. It knows nothing of windows.
        .target(name: "ReadingPages", dependencies: [
            .product(name: "PrintedPages", package: "PrintedPages"), .product(name: "ProjectCore", package: "ProjectCore"),
            .product(name: "ProjectEditor", package: "ProjectEditor"), .product(name: "ProjectSession", package: "ProjectSession"),
        ]),
        .testTarget(name: "ReadingPagesTests", dependencies: [
            "ReadingPages", .product(name: "OffScreen", package: "ProjectEditor"), .product(name: "InventedText", package: "ProjectSession"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
