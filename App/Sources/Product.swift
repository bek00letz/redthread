import AppleReading
import Foundation
import ProjectSession
import StoryReading

/// What the product is called and how its files are named. All of it comes from Config/Product.xcconfig,
/// through the app's Info.plist.
nonisolated enum Product {
    static let name = text("CFBundleDisplayName")
    static let fileExtension = text("ProjectFileExtension")
    static let projectType = text("ProjectIdentifierPrefix") + ".project"
    static let clipboardType = text("ProjectIdentifierPrefix") + ".fragment"

    static let folders: WorkFolders = {
        #if DEBUG
        // A rehearsal keeps everything to itself, also what it throws away.
        if let name = Rehearsal.folderName {
            return WorkFolders(
                root: .applicationSupportDirectory.appending(path: name, directoryHint: .isDirectory), fileExtension: fileExtension
            )
        }
        #endif
        let root = URL.applicationSupportDirectory.appending(path: "Work", directoryHint: .isDirectory)
        return WorkFolders(root: root, fileExtension: fileExtension, trash: .system)
    }()

    /// What helps with reading the book. A rehearsal goes without, so that it finds the same on every Mac.
    @MainActor static var readingModel: ReadingModel? {
        #if DEBUG
        if Rehearsal.folderName != nil { return Rehearsal.model }
        #endif
        return .apple
    }

    private static func text(_ key: String) -> String {
        guard let text = Bundle.main.object(forInfoDictionaryKey: key) as? String, !text.isEmpty else {
            preconditionFailure("\(key) is missing from Info.plist")
        }
        return text
    }
}
