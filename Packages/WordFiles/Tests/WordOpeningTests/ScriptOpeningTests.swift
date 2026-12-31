import Foundation
import ProjectModel
import Testing
@testable import WordFiles
@testable import WordOpening

/// A Fountain file on the way every other file takes: found, looked over, kept.
@Suite("Opening a Fountain file") @MainActor
struct ScriptOpeningTests {
    private static let ferry = """
        Title: The late ferry
        Author: Orsolya Venn

        FADE IN:

        # Act One

        INT. FERRY HOUSE - NIGHT

        Rain. [[Or snow?]]

        ILSE
        Who left the lamp on?

        EXT. QUAY - DAY

        Nobody.
        """

    private func file(_ text: String) throws -> ReadFile {
        ReadFile(try WordManuscript.readFountain(Data(text.utf8)), name: "Ferry 3", source: .fountain)
    }

    @Test("the ending says what it is, in every sentence about it")
    func source() {
        #expect(BookSource(URL(filePath: "/a/Ferry.FOUNTAIN")) == .fountain && BookSource(URL(filePath: "/a/Ferry.docx")) == .word)
        #expect(BookSource(URL(filePath: "/a/Ferry.spmd")) == .fountain && BookSource(URL(filePath: "/a/Ferry.txt")) == .word)
        #expect(BookSource.fountain.openingTitle == "Opening a Fountain file")
        #expect(BookSource.fountain.reportNote == "The Fountain file itself is unchanged. This list stays with the book, on this Mac.")
        #expect(BookSource.word.reportNote == "The Word file itself is unchanged. This list stays with the book, on this Mac.")
    }

    /// Another app on the Mac may own the type. The Finder then offers this one only if it names that type too.
    @Test("the Finder is told the same types and endings as the open panel")
    func types() throws {
        let file = URL(filePath: #filePath).appending(path: "../../../../../App/Support/Info.plist").standardizedFileURL
        let info = try #require(PropertyListSerialization.propertyList(from: Data(contentsOf: file), format: nil) as? [String: Any])
        let documents = try #require(info["CFBundleDocumentTypes"] as? [[String: Any]])
        let one = try #require(documents.first { $0["CFBundleTypeName"] as? String == BookSource.fountain.name })
        #expect(one["LSItemContentTypes"] as? [String] == BookSource.fountainTypes)
        let declared = try #require(info["UTImportedTypeDeclarations"] as? [[String: Any]]), own = try #require(declared.first)
        #expect(declared.count == 1 && own["UTTypeIdentifier"] as? String == BookSource.fountainTypes[0])
        #expect((own["UTTypeTagSpecification"] as? [String: [String]])?["public.filename-extension"] == BookSource.fountainEndings)
    }

    @Test("from the disk, and what isn't one")
    func reading() throws {
        let desk = Desk(), folder = desk.folders.arrival(ProjectID(UUID()))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let good = folder.appending(path: "The quay.fountain"), bad = folder.appending(path: "Picture.fountain")
        try Data("INT. BOAT - DAY\n\nRain.".utf8).write(to: good)
        try Data([1, 0, 2, 0]).write(to: bad)
        let book = try ReadFile(from: good).book()
        #expect(book.source == .fountain && book.project.title == "The quay" && book.project.form == .screenplay && book.project.author.isEmpty)
        #expect(throws: WordFileError.notFountain) { try ReadFile(from: bad) }
        #expect(!WordFileError.notFountain.words(for: "Picture").advice.contains("Word"))
    }

    @Test("a script is counted in scenes, and the title page is trusted")
    func summary() throws {
        let file = try file(Self.ferry), book = try file.book()
        #expect(file.question == nil && book.project.title == "The late ferry" && book.project.author == "Orsolya Venn")
        #expect(book.summary.title == "3 scenes, \(book.project.wordCount) words")
        #expect(book.summary.details == "There is also 1 script and 1 act.")
        #expect(book.report.lossWords(from: .fountain) == "1 thing didn’t come across." && book.report.plainText.contains("Or snow?"))
        // As the window test opens it.
        let other = try self.file("Title: The late ferry\n\nINT. FERRY HOUSE - NIGHT\n\nRain on the window. [[Or snow?]]\n\nILSE\nWho left the lamp on?\n\nEXT. QUAY - DAY\n\nNobody.").book()
        #expect(other.summary.title.hasPrefix("2 scenes, ") && other.report.lossWords(from: .fountain) == "1 thing didn’t come across.")
        #expect(try self.file("INT. BOAT - DAY\n\nRain.").book().summary.details == nil)
    }

    @Test("a scene stays where its heading is")
    func arranging() throws {
        let book = try file(Self.ferry).book(), arrangement = Arrangement(book, Desk())
        let act = try #require(book.project.outline.sections(in: .body).last), scenes = try #require(book.project.sections[act]?.scenes.map(\.id))
        #expect(scenes.count == 2 && book.findings.scenes[scenes[1].uuid] == [.sceneHeading])
        let offer = try #require(arrangement.offers(for: [.scene(scenes[1], in: act)]).first { $0.command == .join })
        #expect(!offer.isEnabled && offer.help.contains("scene heading"))
        #expect(!arrangement.canJoin(scenes.map { .scene($0, in: act) }))
        #expect(arrangement.canJoin([.section(act)]))
    }

    @Test("going out speaks up about what has no place there")
    func goingOut() throws {
        var project = try file(Self.ferry).book().project, ids = IdentityMaker()
        #expect(FountainExport.make(from: project).report.surprises(in: "Ferry") == nil)
        let act = try #require(project.outline.sections(in: .body).last), section = try #require(project.sections[act])
        let note = Footnote(id: ids.make(), content: [TextBlock(id: ids.make(), text: "A kind of boat.")])
        let block = TextBlock(header: BlockHeader(id: ids.make(), kind: .action), inlines: [.text("Fog", .none), .footnote(note)])
        try project.setSection(ProjectSection(header: section.header, opening: section.opening, scenes: section.scenes + [ProjectScene(id: ids.make(), blocks: [block])]))
        let words = try #require(FountainExport.make(from: project).report.surprises(in: "Ferry"))
        #expect(words.advice == "1 footnote was left out. Fountain files have no place for it. Your book here is unchanged.")
    }
}
