import Foundation
@testable import ProjectFile
import ProjectModel
import Testing

/// Every form of a word the book knows is right, and a slip of it is not.
@Suite("Words of the book's own")
struct OwnWordsTests {
    private let words = OwnWords(["Ilse Fenn", "Jones", "Marx", "Brandt", "Anne-Marie", "O’Brennic", "Straußl", "vlenn", "de Vosk"])

    @Test("The name, each of its words, its possessives and its plurals, with either apostrophe", arguments: [
        "Ilse Fenn", "Ilse", "Fenn", "Ilse’s", "Ilse's", "Fenn’ll", "Fenns", "Fenns’", "Fenns'", "Ilse Fenn’s",
        "Jones", "Jones’", "Jones’s", "Joneses", "Joneses’", "Marxes", "Brandts", "Anne-Marie’s", "Fenn-Vosk", "Jones-Brandt’s", "O'Brennic", "O’Brennics",
        "FENN", "FENN’S", "FENNS", "ILSE FENN", "JONESES", "STRAUSSL", "O'BRENNIC", "vlenn", "Vlenn", "VLENN", "vlenns", "De", "Vosk",
    ])
    func forms(_ word: String) { #expect(words.contains(word)) }

    @Test("Small letters, other letters and endings that are none stay as they are", arguments: [
        "", "s", "’s", "’", "ilse", "fenns", "Fen", "Fennn", "Fennes", "Fenn’x", "Joness", "Marxs", "Ilsa", "Anne", "Fenn-like", "Fenn-", "-", "VLEN", "FeNN", "Brennic",
    ])
    func slips(_ word: String) { #expect(!words.contains(word)) }

    @Test("It says which word it means, as that was given")
    func origin() {
        #expect(words.known(as: "O'BRENNIC'S") == ["O’Brennic"])
        #expect(words.known(as: "Vlenn’s") == ["vlenn"])
        #expect(OwnWords(["Fenn", "fenn"]).known(as: "FENNS") == ["Fenn", "fenn"])
        #expect(OwnWords([]).known(as: "Fenn") == [])
    }

    // MARK: What the author said to ignore

    private func book(_ text: String) throws -> (Project, SectionID, IdentityMaker) {
        var ids = IdentityMaker.repeatable(31), project = Project(id: ids.make())
        let chapter = try project.addSection(role: .chapter, ids: &ids)
        try project.type(text, replacing: 0..<0, in: chapter, ids: &ids)
        return (project, chapter, ids)
    }

    @Test("A word is said once, in the form the others come from, and taken back from any of them")
    func ignoring() throws {
        var (project, _, ids) = try book("A vlenn’s nest.")
        let before = project
        for word in ["vlenn’s", "Vlenn", " vlenns ", "VLENN", "", "  "] { project.setSpelledRight(word, ids: &ids) }
        #expect(project.wordsSpelledRight == ["vlenn"] && project.decisions.count == 1)
        #expect(project.decisions[0].kind == .spelledRight && project.decisions[0].world == nil && project.problems() == [])
        project.setSpelledRight("orvane", ids: &ids)
        project.takeBackSpelledRight("Vlenns’")
        #expect(project.wordsSpelledRight == ["orvane"])
        project.takeBackSpelledRight("orvane")
        #expect(project == before)
    }

    @Test("It stays said when the author goes back to a version without the word, and stays taken back")
    func versions() throws {
        var (project, chapter, ids) = try book("The tide turned.")
        let old = project
        try project.type("A vlenn. ", replacing: 0..<0, in: chapter, ids: &ids)
        project.setSpelledRight("vlenn", ids: &ids)
        let new = project
        project.goBack(to: old)
        #expect(project.wordsSpelledRight == ["vlenn"] && project.sections == old.sections)
        project.takeBackSpelledRight("vlenn")
        project.goBack(to: new)
        #expect(project.wordsSpelledRight == [] && project.sections == new.sections)
    }

    @Test("It is in the book's file, which needs no newer version for it")
    func file() throws {
        var (project, _, ids) = try book("A vlenn.")
        for word in ["vlenn", "Straußl", "マラ"] { project.setSpelledRight(word, ids: &ids) }
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        var package = ProjectPackage(project: project)
        try package.save(to: folder)
        #expect(try ProjectPackage.open(folder).project.wordsSpelledRight == ["vlenn", "Straußl", "マラ"])
        let manifest = try Manifest(json: JSON(data: Data(contentsOf: folder.appending(path: "manifest.json"))))
        #expect(manifest.format == FormatVersion(major: 1, minor: 2))
    }
}
