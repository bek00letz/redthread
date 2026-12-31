// swift-tools-version: 6.2
import PackageDescription

let core: Target.Dependency = .product(name: "ProjectCore", package: "ProjectCore")

let packing: Target.Dependency = .product(name: "Packing", package: "ProjectCore")

let package = Package(
    name: "PrintedPages",
    platforms: [.macOS(.v26)],
    products: [.library(name: "PrintedPages", targets: ["PrintedPages", "PagePrinting", "EBook"])],
    dependencies: [
        .package(path: "../ProjectCore"),
        // For a test only: what stays in the project stays there in every kind of file.
        .package(path: "../WordFiles"),
    ],
    targets: [
        // A project as pages, for paper, PDF and the screen. No interface, no network, nothing beyond what macOS brings.
        .target(name: "PrintedPages", dependencies: [core]),
        // The author's choice of pages, and printing them. AppKit, but no windows of its own.
        .target(name: "PagePrinting", dependencies: ["PrintedPages", core]),
        // A project as an e-book. What is in it and how paragraphs follow each other comes from the pages.
        .target(name: "EBook", dependencies: ["PrintedPages", core, packing]),
        // Draws pages of an invented chapter, and measures a whole novel. Run by hand.
        .executableTarget(name: "TryPages", dependencies: ["PrintedPages", "PagePrinting", core]),
        // Invented books and pictures, for the tests only.
        .target(name: "BookSamples", dependencies: ["PrintedPages", core], path: "Tests/BookSamples"),
        .testTarget(name: "PrintedPagesTests", dependencies: ["PrintedPages", "BookSamples", core]),
        .testTarget(name: "PagePrintingTests", dependencies: ["PagePrinting", "PrintedPages", core]),
        .testTarget(name: "EBookTests", dependencies: ["EBook", "PrintedPages", "BookSamples", core, packing]),
        .testTarget(name: "OnlyTheBookTests", dependencies: [
            "PagePrinting", "PrintedPages", "EBook", "BookSamples", core, packing, .product(name: "WordFiles", package: "WordFiles"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
