import Foundation
import InventedText
@testable import ProjectFile
import ProjectModel
import Testing
@testable import ProjectSession

/// The author stopped waiting for a newer part, wrote on and closed the book. Then it lands on theirs after all, and the
/// file has nothing left of what they wrote. This Mac has.
@Suite("What was written after deciding not to wait") @MainActor
struct KeptPartsTests {
    let desk: Desk
    init() throws { desk = try Desk() }

    enum Decision: CaseIterable { case press, chapterBack, everythingBack }

    private struct Book {
        let here: URL, there: URL, late: SectionID, other: SectionID
        var path: String { "sections/\(late).json" }
    }

    /// The list of the other Mac's save is here, and one chapter is still the older one.
    private func book() async throws -> Book {
        let here = try desk.save(InventedText.novel(), as: "Novel"), there = desk.file("There"), first = try desk.open(here)
        let book = Book(here: here, there: there, late: first.chapters[1], other: first.chapters[0])
        try first.type(" EARLY", in: book.late)
        try await first.saveVersion(named: "Early")
        try first.type(" OLD", in: book.late)
        try await first.save(to: here)
        await first.close()
        try FileManager.default.copyItem(at: here, to: there)
        var package = try ProjectPackage.open(there), ids = IdentityMaker()
        try package.project.type("NEWER ", replacing: 0..<0, in: book.late, ids: &ids)
        try package.save()
        let old = try Data(contentsOf: here.appending(path: book.path))
        try land(book, isWholeFile: true)
        try old.write(to: here.appending(path: book.path))
        return book
    }

    private func land(_ book: Book, isWholeFile: Bool, at url: URL? = nil) throws {
        let path = isWholeFile ? "" : book.path, to = (url ?? book.here).appending(path: path)
        try FileManager.default.removeItem(at: to)
        try FileManager.default.copyItem(at: book.there.appending(path: path), to: to)
    }

    private func decide(_ decision: Decision, _ book: Book, _ session: ProjectSession) async throws {
        #expect(session.package.isWaiting)
        if decision == .press { return try await session.keepWhatIsHere(naming: ProjectSession.keptName) }
        let early = try #require(try await session.versions().versions.first { $0.version.name == "Early" }).version
        let version = try await session.contents(of: early)
        if decision == .chapterBack {
            _ = try await session.restore(book.late, from: version, undoName: "Back", keeping: "Before")
        } else {
            _ = try await session.restore(version, undoName: "Back", keeping: "Before")
        }
    }

    private func write(_ word: String, _ book: Book, _ session: ProjectSession) async throws {
        try session.type(" \(word)", in: book.late)
        try await session.save(to: session.package.location ?? book.here)
    }

    private func versions(with word: String, _ book: Book, at url: URL? = nil) throws -> [ProjectVersion] {
        let package = try ProjectPackage.open(url ?? book.here)
        return package.versions().versions.filter { package.project(in: $0).project.sections[book.late]?.plainText.contains(word) == true }
    }

    private var kept: [String] {
        (FileManager.default.subpaths(atPath: desk.folders.root.appending(path: "Kept").path) ?? []).filter { !$0.hasSuffix("/") }
    }

    @Test("It is a version in the file before the author sees the book, once, and the bar tells the truth", arguments: Decision.allCases, [false, true])
    func lands(_ decision: Decision, isWholeFile: Bool) async throws {
        let book = try await book()
        var session = try desk.open(book.here)
        try await decide(decision, book, session)
        try await write("ONE", book, session)
        await session.close()
        // Another day, with nothing new from the other Mac.
        session = try desk.open(book.here)
        #expect(session.cameAfterAll == nil && !kept.isEmpty)
        try await write("TWO", book, session)
        await session.close()
        try land(book, isWholeFile: isWholeFile)

        session = try desk.open(book.here)
        #expect(session.text(book.late).hasPrefix("NEWER") && session.package.notices.isEmpty && !session.isHeldUp)
        #expect(session.cameAfterAll?.count == 1 && session.cameAfterAll?.isVersion == true && !session.hasUnsavedChanges)
        let found = try versions(with: "ONE TWO", book)
        #expect(found.count == 1 && found.first?.reason == .replaced && found.first?.name == ExactString(ProjectSession.keptName))
        #expect(kept.isEmpty, "The file has it now")
        try await write("AFTER", book, session)
        await session.close()
        session = try desk.open(book.here)
        #expect(session.cameAfterAll == nil && session.text(book.late).contains("AFTER"))
        #expect(try versions(with: "ONE TWO", book).count == 1)
        await session.close()
        #expect(desk.journals.isEmpty && desk.folders.unnamedProjects().isEmpty && kept.isEmpty)
    }

    @Test("A picture that was added since comes back with it")
    func picture() async throws {
        let book = try await book(), session = try desk.open(book.here), data = InventedText.drawing(width: 40, height: 30)
        let name = try #require(AssetName(data: data, fileExtension: "png"))
        try await decide(.press, book, session)
        try session.change("Paste", bringing: [name: data]) { project, ids in
            try project.paste(Fragment(lines: [.init(inlines: [.picture(Picture(id: ids.make(), asset: name))])]), replacing: 0..<0, in: book.late, ids: &ids)
            return nil
        }
        try await session.save(to: book.here)
        await session.close()
        try land(book, isWholeFile: true)
        let again = try desk.open(book.here)
        #expect(try again.package.picture(name) == data)
        #expect(try ProjectPackage.open(book.here).picture(name) == data)
        await again.close()
    }

    @Test("The version can't be written when the book opens: it comes with the next save, however long that takes")
    func fullDisk() async throws {
        let book = try await book()
        var session = try desk.open(book.here)
        try await decide(.press, book, session)
        try await write("ONE", book, session)
        await session.close()
        try land(book, isWholeFile: true)
        let folder = book.here.deletingLastPathComponent().path
        for _ in 0..<2 {
            try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder) }
            session = try desk.open(book.here)
            #expect(session.text(book.late).hasPrefix("NEWER") && !kept.isEmpty)
            #expect(try versions(with: "ONE", book).isEmpty)
            await session.close()
        }
        session = try desk.open(book.here)
        #expect(try versions(with: "ONE", book).count == 1)
        await session.close()
        #expect(kept.isEmpty)
    }

    @Test("Unsaved writing from a crash is there as well")
    func crash() async throws {
        let book = try await book(), session = try desk.open(book.here)
        try await decide(.press, book, session)
        try await write("ONE", book, session)
        try session.type(" UNSAVED", in: book.late)
        await session.flush()
        await desk.crash(session)
        try land(book, isWholeFile: true)
        let again = try desk.open(book.here)
        #expect(try versions(with: "ONE", book).count == 1)
        #expect((again.wholeText + desk.unnamedText()).contains("UNSAVED"))
        #expect((again.wholeText + (try versions(with: "NEWER", book).isEmpty ? "" : "NEWER")).contains("NEWER"))
        await again.close()
    }

    @Test("Renamed while it is open, the file keeps what was decided about it")
    func renamed() async throws {
        let book = try await book(), session = try desk.open(book.here), new = desk.file("Renamed")
        try await decide(.press, book, session)
        try await write("ONE", book, session)
        try FileManager.default.moveItem(at: book.here, to: new)
        session.fileMoved(to: new)
        await session.close()
        try land(book, isWholeFile: true, at: new)
        let again = try desk.open(new)
        #expect(again.cameAfterAll?.isVersion == true)
        #expect(try versions(with: "ONE", book, at: new).count == 1)
        await again.close()
    }

    @Test("Renamed while it is closed as well, before the newer one lands or after", arguments: [false, true])
    func renamedClosed(isOpenedBetween: Bool) async throws {
        let book = try await book(), session = try desk.open(book.here), new = desk.file("Renamed")
        try await decide(.press, book, session)
        try await write("ONE", book, session)
        await session.close()
        try FileManager.default.moveItem(at: book.here, to: new)
        if isOpenedBetween {
            let between = try desk.open(new)
            try await write("TWO", book, between)
            await between.close()
        }
        try land(book, isWholeFile: true, at: new)
        let again = try desk.open(new)
        #expect(again.cameAfterAll?.isVersion == true && again.text(book.late).hasPrefix("NEWER"))
        #expect(try versions(with: isOpenedBetween ? "ONE TWO" : "ONE", book, at: new).count == 1)
        await again.close()
        #expect(kept.isEmpty)
    }

    @Test("A copy beside it takes nothing away from the original")
    func copyBeside() async throws {
        let book = try await book(), session = try desk.open(book.here), copy = desk.file("Copy")
        try await decide(.press, book, session)
        try await write("ONE", book, session)
        await session.close()
        try FileManager.default.copyItem(at: book.here, to: copy)
        let beside = try desk.open(copy)
        try await write("BESIDE", book, beside)
        await beside.close()
        try land(book, isWholeFile: true)
        let again = try desk.open(book.here)
        #expect(try versions(with: "ONE", book).count == 1 && versions(with: "BESIDE", book).isEmpty)
        await again.close()
    }

    @Test("If this Mac's copy is gone, the bar doesn't say that it was kept")
    func withoutCopy() async throws {
        let book = try await book(), session = try desk.open(book.here)
        try await decide(.press, book, session)
        try await write("ONE", book, session)
        await session.close()
        try FileManager.default.removeItem(at: desk.folders.root.appending(path: "Kept"))
        try land(book, isWholeFile: false)
        let again = try desk.open(book.here)
        #expect(again.cameAfterAll?.count == 1 && again.cameAfterAll?.isVersion == false)
        await again.close()
    }

    @Test("Nothing is kept for a book in which nobody had to decide anything")
    func ordinary() async throws {
        let url = try desk.save(InventedText.novel(), as: "Novel"), session = try desk.open(url)
        try session.type(" ONE")
        try await session.save(to: url)
        #expect(kept.isEmpty)
        await session.close()
    }
}
