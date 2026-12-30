// swift-tools-version: 6.2

import PackageDescription

// The library comes in two builds. "shipping" is the one an app embeds.
// "faults" adds operations that misbehave on purpose, for the tests here.
let variant = Context.environment["ENGINE_VARIANT"] ?? "shipping"

let package = Package(
    name: "EngineService",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "EngineService", targets: ["EngineService"]),
        .executable(name: "EngineTestHost", targets: ["EngineTestHost"]),
    ],
    dependencies: [
        .package(path: "../../Packages/EngineClient")
    ],
    targets: [
        .binaryTarget(name: "EngineLibrary", path: "Artifacts/\(variant)/EngineLibrary.xcframework"),
        .target(
            name: "EngineHosting",
            dependencies: ["EngineLibrary", .product(name: "EngineTransport", package: "EngineClient")],
            // Go's networking code, which only the fault build contains.
            linkerSettings: variant == "faults" ? [.linkedLibrary("resolv")] : []
        ),
        .executableTarget(name: "EngineService", dependencies: ["EngineHosting"]),
        .target(name: "HostReports"),
        .executableTarget(
            name: "EngineTestHost",
            dependencies: ["HostReports", .product(name: "EngineClient", package: "EngineClient")]
        ),
        .testTarget(name: "EngineServiceTests", dependencies: ["HostReports"]),
    ],
    swiftLanguageModes: [.v6]
)
