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
        #expect(desk.journals.isEmpty && desk.folders.unnamedProjects().isEmpty)

        // The very same file once more, on what was written after it.
        try land(book, isWholeFile: false)
        session = try desk.open(book.here)
        #expect(session.cameAfterAll?.isVersion == true && !session.text(book.late).contains("AFTER"))
        #expect(try versions(with: "AFTER", book).count == 1)
        await session.close()
        #expect(kept.isEmpty)
    }

    enum Landing: CaseIterable { case newerChapter, newerList, newerFile, deletedFile }

    @Test("Whatever lands, also something nobody announced: what was written is a version", arguments: Landing.allCases, [false, true])
    func anything(_ landing: Landing, isOpen: Bool) async throws {
        let book = try await book()
        var session = try desk.open(book.here)
        try await decide(.press, book, session)
        try await write("ONE", book, session)
        var other = try ProjectPackage.open(book.there), ids = IdentityMaker()
        if landing == .deletedFile {
            try other.project.deleteSection(book.late)
        } else {
            try other.project.type("NEWEST ", replacing: 0..<0, in: book.late, ids: &ids)
        }
        try other.save()
        if !isOpen { await session.close() }
        func notice() async throws {
            if !isOpen { return session = try desk.open(book.here) }
            let fresh = try ProjectPackage.open(book.here)
            if session.hasToBeKept(before: fresh) { try await session.goBack(to: fresh, keeping: "Before") } else { #expect(session.reload(fresh)) }
        }
        if landing == .newerList {
            // The list first, and the chapter is still the one from here.
            let mine = try Data(contentsOf: book.here.appending(path: book.path))
            try land(book, isWholeFile: true)
            try mine.write(to: book.here.appending(path: book.path))
            try await notice()
            #expect(session.package.isWaiting && session.text(book.late).contains("ONE"))
            if !isOpen { await session.close() }
        }
        try land(book, isWholeFile: landing == .newerFile || landing == .deletedFile)
        try await notice()
        #expect(try versions(with: "ONE", book).count == 1)
        if landing == .deletedFile {
            #expect(session.project.sections[book.late] == nil)
        } else {
            #expect(session.text(book.late).hasPrefix("NEWEST") && session.cameAfterAll?.isVersion == true)
        }
        #expect(!session.isHeldUp && !session.hasUnsavedChanges)
        await session.close()
        #expect(kept.isEmpty)
        session = try desk.open(book.here)
        #expect(session.cameAfterAll == nil && kept.isEmpty)
        #expect(try versions(with: "ONE", book).count == 1, "Once is enough")
        await session.close()
    }

    @Test("What is left open stays open, in what lands and in the version of what was here", arguments: [false, true])
    func holes(isWholeFile: Bool) async throws {
        let book = try await book(), session = try desk.open(book.here)
        try await decide(.press, book, session)
        try session.type(" ONE [her aunt's name] wrote [sic].", in: book.late)
        let ordinary = try #require(session.project.sections[book.late]?.holes.last)
        #expect(ordinary.words == "sic")
        try session.change("Not a hole") { project, _ in try project.setHole(false, ordinary); return nil }
        try await session.save(to: book.here)
        await session.close()
        var other = try ProjectPackage.open(book.there), ids = IdentityMaker()
        try other.project.type("[what the yard smells like] ", replacing: 0..<0, in: book.late, ids: &ids)
        try other.save()
        try land(book, isWholeFile: isWholeFile)

        let again = try desk.open(book.here)
        #expect(again.project.holes.map(\.words) == ["what the yard smells like"])
        let version = try #require(try versions(with: "ONE", book).first), package = try ProjectPackage.open(book.here)
        let before = try #require(package.project(in: version).project.sections[book.late])
        #expect(before.holes.map(\.words) == ["her aunt's name"] && before.blocks.flatMap(\.ordinaryBrackets).count == 1)
        await again.close()
    }

    @Test("The app is gone before the save is done: the file is still this Mac's own, so there is nothing to say")
    func killedSave() async throws {
        let book = try await book(), session = try desk.open(book.here)
        try await decide(.press, book, session)
        try await write("ONE", book, session)
        try session.type(" UNSAVED", in: book.late)
        let copy = await session.snapshot()
        try KeptParts(copy.project.id, at: book.here, in: desk.folders).write(copy)
        await desk.crash(session)
        let again = try desk.open(book.here)
        #expect(again.cameAfterAll == nil && again.text(book.late).contains("UNSAVED"))
        #expect(try versions(with: "UNSAVED", book).isEmpty && versions(with: "ONE", book).isEmpty)
        await again.close(isQuitting: true)
        // And if it lands now, all of it is there.
        try land(book, isWholeFile: false)
        let last = try desk.open(book.here)
        #expect(try versions(with: "UNSAVED", book).count == 1)
        await last.close()
    }

    @Test("A chapter the author deletes here doesn't come back", arguments: [false, true])
    func deletedHere(isReopened: Bool) async throws {
        let book = try await book()
        var session = try desk.open(book.here)
        try await decide(.press, book, session)
        try await write("ONE", book, session)
        if isReopened {
            await session.close()
            session = try desk.open(book.here)
        }
        try session.change("Delete") { project, _ in try project.deleteSection(book.late); return nil }
        try await session.save(to: book.here)
        await session.close()
        #expect(kept.isEmpty)
        let again = try desk.open(book.here)
        #expect(again.cameAfterAll == nil && again.project.sections[book.late] == nil)
        #expect(try versions(with: "ONE", book).isEmpty)
        await again.close()
    }

    @Test("This Mac's copy couldn't be written: nobody says that everything is a version", arguments: [false, true])
    func copyFails(isWholeFile: Bool) async throws {
        let book = try await book(), session = try desk.open(book.here)
        try await decide(.press, book, session)
        try await write("ONE", book, session)
        let list = try #require(kept.first { $0.hasSuffix("parts.json") })
        let folder = desk.folders.root.appending(path: "Kept").appending(path: list).deletingLastPathComponent().path
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder)
        try await write("TWO", book, session)
        await session.close()
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder)
        try land(book, isWholeFile: isWholeFile)
        let again = try desk.open(book.here)
        #expect(again.cameAfterAll?.count == 1 && again.cameAfterAll?.isVersion == false)
        #expect(try versions(with: "ONE", book).count == 1, "What there is of it is brought back")
        await again.close()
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
