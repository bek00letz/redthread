// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "EngineClient",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "EngineClient", targets: ["EngineClient"]),
        // What the app and the service agree on, and nothing more.
        .library(name: "EngineTransport", targets: ["EngineTransport"]),
    ],
    targets: [
        .target(name: "EngineTransport"),
        .target(name: "EngineClient", dependencies: ["EngineTransport"]),
        .testTarget(name: "EngineClientTests", dependencies: ["EngineClient", "EngineTransport"]),
    ],
    swiftLanguageModes: [.v6]
)
