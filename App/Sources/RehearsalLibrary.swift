#if DEBUG
import AppKit
import InventedText
import ProjectFile
import ProjectModel
import ProjectSession

/// Starts the app with a library to look at.
extension Rehearsal {
    /// - Returns: true if this launch is about the library.
    static func startLibrary() -> Bool {
        guard let kind = UserDefaults.standard.string(forKey: "RehearsalLibrary"), let app = AppDelegate.shared else { return false }
        switch kind {
        case "every state": app.libraryWindow.show(invented: InventedText.everyLibraryState())
        case "many": app.libraryWindow.show(invented: InventedText.manyLibraryProjects())
        case "titles": app.libraryWindow.show(invented: InventedText.unusualLibraryTitles())
        case "one": app.libraryWindow.show(invented: Array(InventedText.everyLibraryState().prefix(1)))
        case "empty": app.libraryWindow.show()
        default:
            Task {
                do { try await makeFiles(kind, app) } catch { fatalError("The library can't be made: \(error)") }
            }
        }
        return true
    }

    /// Real files in the app's own folder.
    private static func makeFiles(_ kind: String, _ app: AppDelegate) async throws {
        let shelf = Product.folders.root.appending(path: "Books", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: shelf, withIntermediateDirectories: true)
        func file(_ name: String) -> URL { shelf.appending(path: "\(name).\(Product.fileExtension)", directoryHint: .isDirectory) }
        var urls: [URL] = []
        for project in [try InventedText.long(chapters: 1, wordsPerChapter: 300), try InventedText.novel()] {
            let url = file(project.title.string)
            var package = ProjectPackage(project: project)
            try package.save(to: url)
            try await app.library.add(url)
            if kind == "lost and open" { app.openFiles.note(url, project: "\(project.id)") }
            urls.append(url)
        }
        guard kind.hasPrefix("lost") else { return app.newProject(nil) }
        // Moved, it would be followed. Copied and deleted, only the author knows where it is.
        let lost = kind == "lost and open" ? urls : [urls[1]]
        for url in lost {
            try FileManager.default.copyItem(at: url, to: file("\(url.deletingPathExtension().lastPathComponent) again"))
            try FileManager.default.removeItem(at: url)
        }
        if kind == "lost and open" { app.reopen() } else { app.newProject(nil) }
    }
}
#endif
