// swift-tools-version: 6.2
import PackageDescription

let core: Target.Dependency = .product(name: "ProjectCore", package: "ProjectCore")

let package = Package(
    name: "LanguageModels",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "LanguageModels", targets: ["LanguageModels"]),
        .library(name: "AppleLanguageModel", targets: ["AppleLanguageModel"]),
        .library(name: "PracticeModel", targets: ["PracticeModel"]),
    ],
    dependencies: [
        .package(path: "../ProjectCore"),
    ],
    targets: [
        // The one door to every language model: a question, an answer, what can go wrong, whose turn it is, and whether
        // words it gives are really in the text. No model, no interface, no files, no network.
        .target(name: "LanguageModels", dependencies: [core]),
        // Apple's on-device model behind it. Nothing else talks to Apple's model.
        .target(name: "AppleLanguageModel", dependencies: ["LanguageModels", core]),
        // A model that gives recorded answers to exactly the questions they were given for. Used by the tests of the jobs.
        .target(name: "PracticeModel", dependencies: ["LanguageModels", core]),
        .testTarget(name: "LanguageModelsTests", dependencies: ["LanguageModels"]),
        // What Apple's errors mean. The model itself is never asked here.
        .testTarget(name: "AppleLanguageModelTests", dependencies: ["AppleLanguageModel", "LanguageModels"]),
    ],
    swiftLanguageModes: [.v6]
)
