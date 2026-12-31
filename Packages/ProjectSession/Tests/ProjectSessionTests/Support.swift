import Foundation
import InventedText
@testable import ProjectFile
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
        session.vanish()
        letGo()
    }

    /// Ends every claim on a journal, as the end of the app does.
    func letGo() {
        for name in journals { JournalClaims.release(folders.journals.appending(path: name, directoryHint: .isDirectory)) }
    }

    /// Turns every journal into one from before it was written down which files were read, and which file it is for.
    func makeJournalsOld() throws {
        for name in journals {
            let folder = folders.journals.appending(path: name), file = folder.appending(path: "journal")
            try? FileManager.default.removeItem(at: folder.appending(path: "file"))
            var data = try Data(contentsOf: file), old = Data()
            while let lineEnd = data.firstIndex(of: 0x0A) {
                let count = Int(String(decoding: data[..<lineEnd], as: UTF8.self).split(separator: " ")[1]) ?? 0
                var json = try JSON(data: Data(data[(lineEnd + 1)...].prefix(count)))
                if case .object(var object) = json {
                    object["read"] = nil
                    json = .object(object)
                }
                let content = json.data
                old += Data("\(sha256(content)) \(content.count)\n".utf8) + content
                data = Data(data[(lineEnd + 1)...].dropFirst(count))
            }
            #expect(!String(decoding: old, as: UTF8.self).contains("\"sha256\""))
            try old.write(to: file)
        }
    }

    /// Every file under the desk that has these words in it.
    func files(with words: String) -> [String] {
        (FileManager.default.subpaths(atPath: url.path) ?? []).filter {
            (try? Data(contentsOf: url.appending(path: $0))).map { String(decoding: $0, as: UTF8.self).contains(words) } ?? false
        }
    }

    /// The text of every project without a name, as the next launch finds it.
    @MainActor func unnamedText() -> String {
        folders.unnamedProjects().compactMap { try? OpenedProject.openUnnamed($0, folders: folders) }
            .map { ProjectSession($0).wholeText }.joined()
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

    var wholeText: String { project.outline.all.map(text).joined() }

    /// The text, and what is written on the pinboard.
    var everyWord: String {
        wholeText + (project.board?.pins ?? []).map { if case .note(let words) = $0.shows { " \(words)" } else { "" } }.joined()
    }

    /// The sections with something in them, in order.
    var chapters: [SectionID] { project.outline.all.filter { (project.sections[$0]?.length ?? 0) > 20 } }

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

/// Waits for something that happens by itself, and says so if it never does. It counts how often it looked and not how
/// long it took: hundreds of tests share the main thread, and on a busy Mac seconds pass without a single look.
@MainActor func wait(
    for what: String, _ place: SourceLocation = #_sourceLocation, until isTrue: () throws -> Bool
) async throws {
    for _ in 0..<10_000 {
        if try isTrue() { return }
        try await Task.sleep(for: .milliseconds(5))
    }
    try #require(try isTrue(), "\(what)", sourceLocation: place)
}
