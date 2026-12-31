import Foundation
import InventedText
@testable import ProjectFile
import ProjectModel
import Testing
@testable import ProjectSession

/// One Mac, and a file with something wrong in it. What the app offers to put it right has to work right there.
@Suite("Putting a damaged file right") @MainActor
struct RepairTests {
    let desk: Desk
    init() throws { desk = try Desk() }

    enum Loss: String, CaseIterable { case missing, empty }

    /// What is brought back, and whether this Mac had read the file before.
    enum Way: CaseIterable { case chapter, version, chapterUnread, versionUnread }

    private struct Book {
        let url: URL
        /// As it was at the version "Early".
        let earlier: URL
        let chapters: [SectionID]
    }

    /// A book with an older version, saved once more since.
    private func book() async throws -> Book {
        let url = try desk.save(InventedText.novel(), as: "Novel"), session = try desk.open(url), ids = session.chapters
        try session.type(" EARLY", in: ids[0])
        try await session.saveVersion(named: "Early")
        let earlier = desk.file("Earlier")
        try FileManager.default.copyItem(at: url, to: earlier)
        for id in ids.prefix(2) { try session.type(" LATER", in: id) }
        try session.change("Title") { project, _ in
            project.title = "Another title"
            return nil
        }
        try await session.save(to: url)
        await session.close()
        desk.letGo()
        return Book(url: url, earlier: earlier, chapters: ids)
    }

    private func lose(_ id: SectionID, _ loss: Loss, at url: URL) throws {
        let file = url.appending(path: "sections/\(id).json")
        try FileManager.default.removeItem(at: file)
        if loss == .empty { try Data().write(to: file) }
    }

    /// The same book as a file this Mac doesn't know: the author wrote on in the other one since.
    private func unread(_ book: Book) async throws -> URL {
        let copy = desk.file("From a backup")
        try FileManager.default.copyItem(at: book.url, to: copy)
        let session = try desk.open(book.url)
        try session.type(" SINCE", in: book.chapters[2])
        try await session.save(to: book.url)
        await session.close()
        desk.letGo()
        return copy
    }

    private func bringBack(_ id: SectionID, _ session: ProjectSession, isWhole: Bool) async throws {
        let version = try #require(try await session.versions().versions.first { $0.version.name == "Early" }).version
        let contents = try await session.contents(of: version)
        if isWhole {
            try await session.restore(contents, undoName: "Bring back version", keeping: "Before")
        } else {
            try await session.restore(id, from: contents, undoName: "Bring back chapter", keeping: "Before")
        }
    }

    @Test("A lost chapter that is brought back is an ordinary one", arguments: Loss.allCases, Way.allCases)
    func lostChapter(_ loss: Loss, _ way: Way) async throws {
        let isWhole = way == .version || way == .versionUnread, isUnread = way == .chapterUnread || way == .versionUnread
        let book = try await book(), id = book.chapters[0], url = isUnread ? try await unread(book) : book.url
        try lose(id, loss, at: url)
        let session = try desk.open(url)
        #expect(!session.package.notices.isEmpty)
        try await bringBack(id, session, isWhole: isWhole)
        #expect(!session.isHeldUp)
        try session.type(" ONE", in: id)
        try await session.save(to: url)
        #expect(session.package.notices.allSatisfy { $0.kind == .setAside }, "\(session.package.notices)")
        await session.close()
        desk.letGo()

        let again = try desk.open(url)
        #expect(again.package.notices.allSatisfy { $0.kind == .setAside }, "\(again.package.notices)")
        #expect(again.text(id).contains("EARLY") && again.text(id).contains("ONE"))
        try again.type(" TWO", in: id)
        try await again.save(to: url)
        #expect(desk.folders.unnamedProjects().isEmpty)
    }

    @Test("The app is gone before the chapter that came back was saved: it is still decided", arguments: Loss.allCases, [false, true])
    func crash(_ loss: Loss, isUnread: Bool) async throws {
        let book = try await book(), id = book.chapters[0], url = isUnread ? try await unread(book) : book.url
        try lose(id, loss, at: url)
        let session = try desk.open(url)
        try await bringBack(id, session, isWhole: false)
        try session.type(" ONE", in: id)
        await session.flush()
        await desk.crash(session)
        let again = try desk.open(url)
        #expect(again.text(id).contains("EARLY") && again.text(id).contains("ONE"))
        #expect(!again.isHeldUp)
        try await again.save(to: url)
        #expect(try ProjectPackage.open(url).project.sections[id]?.plainText.contains("ONE") == true)
        #expect(desk.folders.unnamedProjects().isEmpty)
    }

    @Test("Undone again, the chapter is missing as before, and the rest can be saved", arguments: Loss.allCases, [false, true])
    func undone(_ loss: Loss, isUnread: Bool) async throws {
        let book = try await book(), id = book.chapters[0], url = isUnread ? try await unread(book) : book.url
        try lose(id, loss, at: url)
        let session = try desk.open(url)
        try await bringBack(id, session, isWhole: false)
        session.undo()
        try session.type(" ONE", in: book.chapters[1])
        try await session.save(to: url)
        await session.close()
        desk.letGo()
        let again = try desk.open(url)
        #expect(again.text(book.chapters[1]).contains("ONE"))
        #expect(again.package.notices.contains { $0.path == "sections/\(id).json" }, "An empty chapter never takes its place unseen")
    }

    /// What a tool that copies file by file makes of a book that is being saved.
    enum Mix: String, CaseIterable { case olderList, olderChapters, olderListAndOrder, olderOrder }

    @Test("A backup copied during a save: one press, and every chapter can be written in", arguments: Mix.allCases)
    func mixedBackup(_ mix: Mix) async throws {
        let book = try await book(), url = try await unread(book)
        let paths: [String] = switch mix {
        case .olderList: ["manifest.json"]
        case .olderChapters: book.chapters.prefix(2).map { "sections/\($0).json" }
        case .olderListAndOrder: ["manifest.json", "project.json"]
        case .olderOrder: ["project.json"]
        }
        for path in paths {
            try FileManager.default.removeItem(at: url.appending(path: path))
            try FileManager.default.copyItem(at: book.earlier.appending(path: path), to: url.appending(path: path))
        }
        let session = try desk.open(url), before = session.wholeText
        // The writing history is added up, so it never waits.
        #expect(session.package.notices.contains { $0.kind == .notAsListed })
        #expect(session.package.notices.allSatisfy { $0.kind == .notAsListed || $0.path.hasPrefix("history/") }, "\(session.package.notices)")
        try await session.keepWhatIsHere(naming: "Before")
        #expect(session.wholeText == before && !session.package.isWaiting)
        for id in session.chapters {
            try session.type(" ONE", in: id)
            try await session.save(to: url)
        }
        await session.close()
        desk.letGo()
        let again = try desk.open(url)
        #expect(again.package.notices.isEmpty && !again.isHeldUp)
        #expect(again.chapters.allSatisfy { again.text($0).contains("ONE") })
    }

    @Test("A chapter from a backup, or changed by hand, needs no decision on the Mac that had read the book", arguments: [false, true])
    func changedChapter(isByHand: Bool) async throws {
        let book = try await book(), id = book.chapters[0], file = book.url.appending(path: "sections/\(id).json")
        let data = try isByHand
            ? Data(String(decoding: Data(contentsOf: file), as: UTF8.self).replacing("LATER", with: "BYHAND").utf8)
            : Data(contentsOf: book.earlier.appending(path: "sections/\(id).json"))
        try data.write(to: file)
        let session = try desk.open(book.url)
        #expect(!session.isHeldUp && session.package.notices.map(\.kind) == [.changedOutside])
        try session.type(" ONE", in: id)
        try await session.save(to: book.url)
        #expect(try ProjectPackage.open(book.url).notices.isEmpty)
    }
}
