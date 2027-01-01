import Foundation
import InventedText
import ProjectModel
import Testing
@testable import ProjectSession

/// What the author says about the spelling of a word belongs to the book.
@Suite("Words the book knows", .serialized) @MainActor
struct KnownWordsTests {
    private final class Ear { var heard: [KnownWords.Change] = [] }

    @Test("A word to ignore is known at once, in every form, and there when the book is opened again")
    func isKept() async throws {
        let desk = try Desk(), url = try desk.save(try InventedText.novel(), as: "Book")
        var session = try desk.open(url)
        let ear = Ear()
        session.knownWords.observe(ear) { [unowned ear] in ear.heard.append($0) }
        try session.ignoreSpelling(of: ["vlenn’s"])
        #expect(["vlenn", "Vlenn", "vlenns", "VLENN’S"].allSatisfy(session.knownWords.contains) && !session.knownWords.contains("vlen"))
        #expect(ear.heard == [.ignored] && session.hasUnsavedChanges && session.undoName == "Ignore spelling")
        // Again, in another form, is nothing new.
        let history = session.undoName, said = session.project
        try session.ignoreSpelling(of: ["Vlenns"])
        #expect(session.project == said && session.undoName == history && ear.heard.count == 1)
        try await session.save(to: url)
        session = try desk.open(url)
        #expect(session.knownWords.ignored == ["vlenn"] && session.knownWords.contains("vlenns"))
        #expect(ProjectSession(lookingAt: session.project, folders: session.folders).knownWords.contains("vlenn"))
    }

    @Test("Undo takes it back, and so does the author later")
    func isTakenBack() throws {
        let desk = try Desk(), session = try desk.open(try desk.save(try InventedText.novel(), as: "Book")), before = session.project
        try session.ignoreSpelling(of: ["vlenn", "orvane"])
        session.undo()
        #expect(session.project == before && !session.knownWords.contains("vlenn"))
        session.redo()
        #expect(session.knownWords.ignored == ["vlenn", "orvane"])
        try session.stopIgnoringSpelling(of: "Vlenn’s")
        #expect(session.knownWords.ignored == ["orvane"] && session.undoName == "Stop ignoring spelling")
        session.undo()
        #expect(session.knownWords.contains("vlenn"))
    }

    @Test("A name of the book is right without being ignored, and nobody has to take that back")
    func names() throws {
        let desk = try Desk(), session = try desk.open(try desk.save(try InventedText.novel(), as: "Book")), known = session.knownWords
        try session.ignoreSpelling(of: ["Kamrik", "vlenn"])
        #expect(known.isOnlyIgnored("Kamriks"))
        known.names = ["Kamrik Vole"]
        #expect(!known.isOnlyIgnored("Kamrik") && known.isOnlyIgnored("vlenn") && !known.isOnlyIgnored("slept"))
        #expect(known.words == ["Kamrik Vole", "Kamrik", "Vole", "vlenn"])
    }
}
