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

    /// Writing that never reached its file, and a file that can't be opened: it is in a Trash of its own.
    private static func leaveUnsaved(_ url: URL, in shelf: URL) async throws {
        let session = ProjectSession(try OpenedProject.open(url, folders: Product.folders))
        guard let chapter = session.project.outline[.body].first?.section else { return }
        try session.change("Typing") { project, ids in
            try project.type("Only on this Mac. ", replacing: 0..<0, in: chapter, ids: &ids)
            return nil
        }
        await session.close(isQuitting: true)
        let trash = shelf.appending(path: ".Trash", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: url, to: trash.appending(path: url.lastPathComponent))
    }

    /// Real files in the app's own folder.
    private static func makeFiles(_ kind: String, _ app: AppDelegate) async throws {
        let shelf = Product.folders.root.appending(path: "Books", directoryHint: .isDirectory)
        var urls: [URL] = []
        for project in [try InventedText.long(chapters: 1, wordsPerChapter: 300), try InventedText.novel()] {
            let url = try file(ProjectPackage(project: project), named: project.title.string, in: shelf)
            try await app.library.add(url)
            if kind == "lost and open" { app.openFiles.note(url, project: "\(project.id)", earlier: nil) }
            urls.append(url)
        }
        if kind == "unsaved" { try await leaveUnsaved(urls[1], in: shelf) }
        guard kind.hasPrefix("lost") else { return app.newProject(nil) }
        // Moved, it would be followed. Copied and deleted, only the author knows where it is.
        let lost = kind == "lost and open" ? urls : [urls[1]]
        for url in lost {
            let name = "\(url.deletingPathExtension().lastPathComponent) again.\(Product.fileExtension)"
            try FileManager.default.copyItem(at: url, to: shelf.appending(path: name, directoryHint: .isDirectory))
            try FileManager.default.removeItem(at: url)
        }
        // A check that uses the system's panel has to know where to go.
        let files = try FileManager.default.contentsOfDirectory(at: shelf, includingPropertiesForKeys: nil)
        let board = NSPasteboard(name: NSPasteboard.Name("Rehearsal"))
        board.clearContents()
        board.setString(files.map { $0.path(percentEncoded: false) }.joined(separator: "\n"), forType: .string)
        if kind == "lost and open" { app.reopen() } else { app.newProject(nil) }
    }
}
#endif
