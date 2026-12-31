import Foundation
import InventedText
import ProjectFile
import ProjectModel
import Testing
@testable import ProjectSession

/// The app's working folders and the author's own, for one test.
final class Desk {
    let url: URL
    let folders: WorkFolders

    init() throws {
        url = FileManager.default.temporaryDirectory.appending(path: "session-\(UUID().uuidString)", directoryHint: .isDirectory)
        folders = WorkFolders(root: url.appending(path: "Work", directoryHint: .isDirectory), fileExtension: "project")
        try FileManager.default.createDirectory(at: folders.root, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: url) }

    func file(_ name: String) -> URL { url.appending(path: "\(name).project", directoryHint: .isDirectory) }

    func save(_ project: Project, as name: String) throws -> URL {
        var package = ProjectPackage(project: project)
        try package.save(to: file(name))
        return file(name)
    }

    @MainActor func new() throws -> ProjectSession {
        var ids = IdentityMaker(InventedText.Dice(UInt64.random(in: 0...UInt64.max)))
        return ProjectSession(try OpenedProject.new(folders: folders, language: "en", ids: &ids))
    }

    @MainActor func open(_ url: URL) throws -> ProjectSession {
        ProjectSession(try OpenedProject.open(url, folders: folders))
    }

    /// Acts as if the app was gone: nothing is saved or tidied, and a new launch may use every journal.
    @MainActor func crash(_ session: ProjectSession) async {
        for name in journals { JournalClaims.release(folders.journals.appending(path: name, directoryHint: .isDirectory)) }
    }

    /// Something remembered of reading a project.
    func noteReading(_ id: ProjectID) throws -> URL {
        let url = folders.reading(id)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: url)
        return url
    }

    var journals: [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: folders.journals.path)) ?? []
    }
}

extension ProjectSession {
    var firstChapter: SectionID { project.outline[.body][0].section }

    func text(_ id: SectionID) -> String { project.sections[id]?.plainText ?? "" }

    /// Types at the end of a chapter, the way an editor does.
    func type(_ text: String, in id: SectionID? = nil) throws {
        let id = id ?? firstChapter
        let end = (project.sections[id]?.length ?? 1) - 1
        let after = end + text.utf16.count
        try change(
            "Typing", run: Run(.typing, in: id, from: end, to: after, isWordEnd: text.first == " "),
            at: Place(section: id, range: end..<end), isWriting: true
        ) { project, ids in
            try project.type(text, replacing: end..<end, in: id, ids: &ids)
            return Place(section: id, range: after..<after)
        }
    }

    /// Saves the way a document does.
    func save(to url: URL, isNewPlace: Bool = false) async throws {
        let copy = await snapshot(), file = self.file
        let result = try await Task.detached { try file.write(copy, to: url, isNewPlace: isNewPlace) }.value
        saved(result, isNamed: true)
    }
}
