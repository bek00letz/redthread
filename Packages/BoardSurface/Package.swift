// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "BoardSurface",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "BoardSurface", targets: ["BoardSurface"]),
    ],
    // Only for the tests, which show that the surface goes with the app's own colours.
    dependencies: [.package(path: "../ProjectEditor")],
    targets: [
        // Things and threads on an open surface. It knows nothing of books, people or files.
        // What is in `Plain` is arithmetic on plain values, without a view.
        .target(name: "BoardSurface"),
        // An invented board of any size. Used by the tests and to measure.
        .target(name: "PracticeBoard", dependencies: ["BoardSurface"]),
        // How long a large board takes to draw. Off screen, in an optimised build.
        .executableTarget(name: "MeasureBoard", dependencies: ["BoardSurface", "PracticeBoard"]),
        .testTarget(name: "BoardSurfaceTests", dependencies: [
            "BoardSurface", "PracticeBoard", .product(name: "ProjectEditor", package: "ProjectEditor"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
