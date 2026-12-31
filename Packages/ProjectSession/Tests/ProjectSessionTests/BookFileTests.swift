import Foundation
import ProjectFile
import ProjectModel
import Testing
@testable import ProjectSession

/// A yes to sending a book is for one file. A copy of it has the project's identity too, and must not be taken for it.
@MainActor struct BookFileTests {
    private let desk = try! Desk()

    /// A book whose file is known again, as after a yes.
    private func kept() async throws -> (session: ProjectSession, url: URL, id: String) {
        let url = try desk.save(try desk.new().project, as: "Book"), session = try desk.open(url)
        try session.type("The lamp was lit.")
        session.bookFile.keep()
        return (session, url, session.bookFile.id)
    }

    private func id(_ url: URL) async throws -> String {
        let session = try desk.open(url), id = session.bookFile.id
        await session.close()
        return id
    }

    @Test func aBookIsKnownAgainAlsoAfterSavingMovingAndRenaming() async throws {
        let (session, url, known) = try await kept()
        for _ in 0..<3 {
            try session.type(" More.")
            try await session.save(to: url)
            #expect(session.bookFile.id == known)
        }
        await session.close()
        #expect(try await id(url) == known)
        let folder = desk.url.appending(path: "Elsewhere", directoryHint: .isDirectory), moved = folder.appending(path: "Another name.project")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: url, to: moved)
        #expect(try await id(moved) == known)

        // Also while it is open.
        let open = try desk.open(moved)
        try FileManager.default.moveItem(at: moved, to: url)
        open.fileMoved(to: url)
        #expect(open.bookFile.id == known)
        try open.type(" And on.")
        try await open.save(to: url)
        #expect(open.bookFile.id == known)
        await open.close()
        #expect(try await id(url) == known)
    }

    @Test func aCopyIsAnotherBookAndTheFirstStaysTheOne() async throws {
        let (session, url, known) = try await kept()
        try await session.save(to: url)
        let copy = desk.file("Book copy")
        try FileManager.default.copyItem(at: url, to: copy)
        let other = try desk.open(copy)
        #expect(other.project.id == session.project.id && other.bookFile.id != known)
        await other.close()
        await session.close()
        #expect(try await id(copy) != known)
        #expect(try await id(url) == known)

        // The copy takes the place of the first one, under its name.
        try FileManager.default.removeItem(at: url)
        try FileManager.default.moveItem(at: copy, to: url)
        #expect(try await id(url) != known)
    }

    @Test func saveAsMakesAnotherBook() async throws {
        let (session, url, known) = try await kept()
        try await session.save(to: desk.file("Second"), isNewPlace: true)
        #expect(session.bookFile.id != known)
        await session.close()
        #expect(try await id(desk.file("Second")) != known)
        #expect(try await id(url) == known, "Nothing happened to the first")
    }

    @Test func aBackupPutBackIsAnotherBook() async throws {
        let (session, url, known) = try await kept()
        try await session.save(to: url)
        let backup = desk.file("Backup")
        try FileManager.default.copyItem(at: url, to: backup)
        await session.close()
        try FileManager.default.removeItem(at: url)
        try FileManager.default.copyItem(at: backup, to: url)
        #expect(try await id(url) != known)
    }

    /// While it is open, something else puts a copy in its place.
    @Test func aFileThatWasReplacedIsAnotherBook() async throws {
        let (session, url, known) = try await kept()
        try await session.save(to: url)
        let copy = desk.file("Copy")
        try FileManager.default.copyItem(at: url, to: copy)
        try FileManager.default.removeItem(at: url)
        try FileManager.default.moveItem(at: copy, to: url)
        try session.type(" On.")
        try await session.save(to: url)
        #expect(session.bookFile.id != known)
        await session.close()
        #expect(try await id(url) != known)
    }

    @Test func aVersionBroughtBackIsAnotherBook() async throws {
        let (session, url, known) = try await kept()
        try await session.save(to: url)
        let version = try await session.saveVersion(named: "First")
        #expect(session.bookFile.id == known, "Keeping a version changes nothing")
        try session.type(" Later.")
        try await session.save(to: url)
        let old = try await session.contents(of: version)
        #expect(try await session.restore(old, undoName: "Restore", keeping: "Before") != nil)
        let renewed = session.bookFile.id
        #expect(renewed != known)
        await session.close()
        #expect(![known].contains(try await id(url)), "Also after it was closed")
    }

    @Test func aBookKeepsItWhenItGetsItsFirstName() async throws {
        let session = try desk.new()
        try session.type("It has no name yet.")
        try await session.saveUnnamed()
        session.bookFile.keep()
        let known = session.bookFile.id
        try session.type(" Soon.")
        try await session.saveUnnamed()
        #expect(session.bookFile.id == known)
        try await session.save(to: desk.file("Named"), isNewPlace: true)
        #expect(session.bookFile.id == known)
        try await session.save(to: desk.file("Named again"), isNewPlace: true)
        #expect(session.bookFile.id != known)
        await session.close()
        #expect(try await id(desk.file("Named")) == known)
    }

    /// Nobody needs it before a yes, so nothing is written for it.
    @Test func withoutAYesNothingIsRemembered() async throws {
        let url = try desk.save(try desk.new().project, as: "Quiet"), session = try desk.open(url)
        try session.type("Nothing is sent.")
        try await session.save(to: url)
        let first = session.bookFile.id
        #expect(!FileManager.default.fileExists(atPath: desk.folders.files(session.project.id).path))
        await session.close()
        #expect(try await id(url) != first)
    }

    @Test func aListNobodyCanReadIsNoYes() async throws {
        let (session, url, known) = try await kept()
        try await session.save(to: url)
        await session.close()
        try Data("[{".utf8).write(to: desk.folders.files(session.project.id))
        #expect(try await id(url) != known)
    }
}
