// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "OnlineModels",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "OnlineModels", targets: ["OnlineModels"]),
        .library(name: "OnlineHelper", targets: ["OnlineHelper"]),
        .library(name: "OnlineClient", targets: ["OnlineClient"]),
        .library(name: "KeychainKeys", targets: ["KeychainKeys"]),
    ],
    dependencies: [
        .package(path: "../LanguageModels"),
        .package(path: "../ProjectCore"),
    ],
    targets: [
        // What the app and its helper agree on: services, questions, and what can go wrong. No network, no files.
        .target(name: "OnlineModels"),
        // The insides of the helper, the only part of the app with a network. It decides by itself whether anything may
        // leave this Mac. The app never links it.
        .target(name: "OnlineHelper", dependencies: ["OnlineModels"]),
        // The app's side: an online model behind the one door to all models, and where keys are kept.
        .target(name: "OnlineClient", dependencies: [
            "OnlineModels", .product(name: "LanguageModels", package: "LanguageModels"), .product(name: "ProjectCore", package: "ProjectCore"),
        ]),
        // The real keychain. It has no tests and none may use it: macOS could ask whoever runs them for a password.
        .target(name: "KeychainKeys", dependencies: ["OnlineClient", "OnlineModels"]),
        // Nothing here reaches a network. Every answer is recorded from the services' own pages or invented.
        .testTarget(name: "OnlineModelsTests", dependencies: ["OnlineModels", "OnlineHelper", "OnlineClient"]),
    ],
    swiftLanguageModes: [.v6]
)
