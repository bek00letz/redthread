// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ProjectCore",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "ProjectCore", targets: ["ProjectModel", "ProjectFile", "ProjectText"]),
        .library(name: "Packing", targets: ["Packing"]),
    ],
    targets: [
        // Archives, XML and web addresses, for every kind of file that is made of them. Knows nothing of projects.
        .target(name: "Packing"),
        // What a project is, and every edit that can be made to it. No files, no AppKit.
        .target(name: "ProjectModel"),
        // How a project is kept on disk: package, versions and crash journal.
        .target(name: "ProjectFile", dependencies: ["ProjectModel"]),
        // The view of one section as AppKit attributed text, and the way back.
        .target(name: "ProjectText", dependencies: ["ProjectModel"]),
        // Used only by the tests: a separate process that is killed in the middle of a save.
        .executableTarget(name: "SaveCrashHelper", dependencies: ["ProjectModel", "ProjectFile"]),
        .testTarget(
            name: "ProjectCoreTests",
            dependencies: ["ProjectModel", "ProjectFile", "ProjectText", "SaveCrashHelper"],
            exclude: ["Fixtures"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
