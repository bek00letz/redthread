// swift-tools-version: 6.2
import PackageDescription

let core: Target.Dependency = .product(name: "ProjectCore", package: "ProjectCore")
let session: Target.Dependency = .product(name: "ProjectSession", package: "ProjectSession")
let models: Target.Dependency = .product(name: "LanguageModels", package: "LanguageModels")
let memory: Target.Dependency = .product(name: "StoryMemory", package: "StoryMemory")

let package = Package(
    name: "Wording",
    platforms: [.macOS(.v26)],
    products: [.library(name: "Wording", targets: ["Wording"])],
    dependencies: [.package(path: "../LanguageModels"), .package(path: "../ProjectCore"), .package(path: "../ProjectSession"), .package(path: "../StoryMemory")],
    targets: [
        // Help with words the author selected: what goes to a model, what of its answer may be shown, and putting one version
        // in their place. No interface, no files, no network.
        .target(name: "Wording", dependencies: [core, session, models, memory]),
        .testTarget(name: "WordingTests", dependencies: [
            "Wording", core, session, models, memory, .product(name: "InventedText", package: "ProjectSession"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
