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
        var root = URL.applicationSupportDirectory.appending(path: "Work", directoryHint: .isDirectory)
        #if DEBUG
        if let name = Rehearsal.folderName {
            root = .applicationSupportDirectory.appending(path: name, directoryHint: .isDirectory)
        }
        #endif
        return WorkFolders(root: root, fileExtension: fileExtension)
    }()

    private static func text(_ key: String) -> String {
        guard let text = Bundle.main.object(forInfoDictionaryKey: key) as? String, !text.isEmpty else {
            preconditionFailure("\(key) is missing from Info.plist")
        }
        return text
    }
}
