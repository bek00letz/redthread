// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "WordFiles",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "WordFiles", targets: ["WordFiles"]),
        .library(name: "WordOpening", targets: ["WordOpening"]),
        .library(name: "PagesLink", targets: ["PagesLink"]),
    ],
    dependencies: [
        .package(path: "../ProjectCore"),
        .package(path: "../ProjectSession"),
    ],
    targets: [
        // Word files in and out. No interface, no network, nothing beyond what macOS brings.
        .target(name: "WordFiles", dependencies: [
            .product(name: "ProjectCore", package: "ProjectCore"), .product(name: "Packing", package: "ProjectCore"),
        ]),
        // What the author sees and decides on the way in and out: what was found, looking it over, and what is kept
        // about it. No interface code.
        .target(name: "WordOpening", dependencies: [
            "WordFiles", .product(name: "ProjectCore", package: "ProjectCore"), .product(name: "ProjectSession", package: "ProjectSession"),
        ]),
        // Asks the real Pages. Nothing else on the Mac is asked for anything.
        .target(name: "PagesLink", dependencies: ["WordFiles", "WordOpening"]),
        .testTarget(name: "PagesLinkTests", dependencies: ["PagesLink", "WordOpening"]),
        .testTarget(
            name: "WordOpeningTests",
            dependencies: ["WordOpening", "WordFiles", .product(name: "ProjectSession", package: "ProjectSession")]
        ),
        .testTarget(
            name: "WordFilesTests",
            dependencies: ["WordFiles", .product(name: "ProjectCore", package: "ProjectCore")],
            resources: [.copy("Fixtures")]
        ),
    ],
    swiftLanguageModes: [.v6]
)
