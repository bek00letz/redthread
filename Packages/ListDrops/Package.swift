// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ListDrops",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "ListDrops", targets: ["ListDrops"]),
    ],
    targets: [
        // Dragging rows of a list that scrolls. It knows nothing of books or of what the rows are.
        .target(name: "ListDrops"),
        .testTarget(name: "ListDropsTests", dependencies: ["ListDrops"]),
    ],
    swiftLanguageModes: [.v6]
)
