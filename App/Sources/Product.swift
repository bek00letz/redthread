import Foundation
import ProjectSession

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

    /// The helper inside the app that alone goes online.
    static let onlineHelper = text("OnlineHelperIdentifier")

    private static func text(_ key: String) -> String {
        guard let text = Bundle.main.object(forInfoDictionaryKey: key) as? String, !text.isEmpty else {
            preconditionFailure("\(key) is missing from Info.plist")
        }
        return text
    }
}
