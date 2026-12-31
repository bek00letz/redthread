// swift-tools-version: 6.2
import PackageDescription

let core: Target.Dependency = .product(name: "ProjectCore", package: "ProjectCore")

let package = Package(
    name: "PrintedPages",
    platforms: [.macOS(.v26)],
    products: [.library(name: "PrintedPages", targets: ["PrintedPages", "PagePrinting"])],
    dependencies: [.package(path: "../ProjectCore")],
    targets: [
        // A project as pages, for paper, PDF and the screen. No interface, no network, nothing beyond what macOS brings.
        .target(name: "PrintedPages", dependencies: [core]),
        // The author's choice of pages, and printing them. AppKit, but no windows of its own.
        .target(name: "PagePrinting", dependencies: ["PrintedPages", core]),
        // Draws pages of an invented chapter, and measures a whole novel. Run by hand.
        .executableTarget(name: "TryPages", dependencies: ["PrintedPages", "PagePrinting", core]),
        .testTarget(name: "PrintedPagesTests", dependencies: ["PrintedPages", core]),
        .testTarget(name: "PagePrintingTests", dependencies: ["PagePrinting", "PrintedPages", core]),
    ],
    swiftLanguageModes: [.v6]
)
