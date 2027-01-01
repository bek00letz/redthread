import Foundation
import InventedText
import ProjectModel
import Testing
@testable import ProjectSession

@Suite("Labels and word counts", .serialized) @MainActor
struct LabelAndCountTests {
    private func open(_ project: Project? = nil) throws -> ProjectSession {
        let desk = try Desk()
        return try desk.open(try desk.save(try project ?? InventedText.novel(), as: "Book"))
    }

    private func rows(_ items: [ContentsItem]) -> [ContentsItem] { items.flatMap { [$0] + rows($0.children) } }

    private func item(_ title: String, _ session: ProjectSession) throws -> ContentsItem {
        try #require(rows(Contents(session.project).zones).first { $0.title == title })
    }

    // MARK: Names

    @Test("The app's number stays beside a title until the title says one itself")
    func namesBesideTitles() throws {
        let session = try open(), before = try item("The crossing", session), id = try #require(before.id.section)
        #expect(before.nameBeside == before.name && before.titleFieldName == "Title of \(before.name)")
        #expect(SectionNames.full(before.name, id, in: session.project) == "\(before.name) · The crossing")
        for title in ["Chapter 7: The crossing", "Chapter Seven", "VII"] {
            try session.rename(before, to: title)
            let now = try item(title, session)
            #expect(now.nameBeside == nil && now.name == before.name && now.titleFieldName == "Title")
            #expect(SectionNames.full(now.name, id, in: session.project) == title)
        }
        try session.rename(before, to: "Seven bells")
        #expect(try item("Seven bells", session).nameBeside == before.name)
        try session.rename(before, to: "")
        let bare = try item(before.name, session)
        #expect(bare.nameBeside == nil && bare.titleFieldName == "Title of \(before.name)")
        #expect(SectionNames.full(before.name, id, in: session.project) == before.name)
    }

    /// The sidebar speaks the app's language, and a book its own. The number is the same everywhere.
    @Test("In a book in another language lists name a chapter as always, and the book has only its number")
    func namesInAnotherLanguage() throws {
        var project = try InventedText.novel()
        project.language = "ro"
        let session = try open(project), row = try item("The crossing", session), id = try #require(row.id.section)
        let number = try #require(session.project.sectionNumbers[id])
        #expect(row.nameBeside == "Chapter \(number)" && SectionNames.full(row.name, id, in: session.project) == "Chapter \(number) · The crossing")
        #expect(SectionRole.chapter.lineAboveTitle("The crossing", number: number, language: "ro") == "\(number)")
        // A title that says it in the book's language stands alone in both.
        let title = "Capitolul \(number): Farul"
        try session.rename(row, to: title)
        #expect(try item(title, session).nameBeside == nil && SectionNames.full(row.name, id, in: session.project) == title)
        #expect(SectionRole.chapter.lineAboveTitle(title, number: number, language: "ro") == nil)
    }

    // MARK: Labels

    @Test("A label shows on its row, and a change to it shows on every row that has it")
    func showing() throws {
        let session = try open(), label = session.project.labels[0]
        var contents = Contents(session.project)
        #expect(rows(contents.zones).allSatisfy { $0.label == nil })
        for title in ["The crossing", "The lamp house, before", "Cut: the auction"] {
            try session.setLabel(label.id, of: try item(title, session).id)
        }
        // The same list brought up to date, as the sidebar does it.
        contents.update(session.project)
        #expect(contents.count(of: label.id) == 3)
        try session.renameLabel(label.id, to: "  Read\nagain ")
        try session.colorLabel(label.id, .palette("sky"))
        contents.update(session.project)
        let shown = rows(contents.zones).compactMap(\.label)
        #expect(shown.count == 3 && shown.allSatisfy { $0.name == "Read again" && $0.color == .palette("sky") })
        try session.removeLabel(label.id)
        contents.update(session.project)
        #expect(rows(contents.zones).allSatisfy { $0.label == nil })
        session.undo()
        #expect(Contents(session.project).count(of: label.id) == 3)
    }

    @Test("A label always keeps a name, and trying colours is one undo")
    func editing() throws {
        let session = try open(), before = session.project, label = before.labels[1]
        #expect(try !session.renameLabel(label.id, to: " \n"))
        #expect(session.project == before)
        for name in ["sky", "rose", "peach"] as [ExactString] { try session.colorLabel(label.id, .palette(name)) }
        session.undo()
        #expect(session.project == before)
        let new = try #require(try session.addLabel(named: "Check a fact", .palette("rose")))
        try session.moveLabel(new, to: 0)
        #expect(session.project.labels.map(\.name) == ["Check a fact", "Needs work", "Done"])
    }

    @Test("A scene standing alone wears one label, whichever of the two the file keeps it on, also after it moves")
    func looseScene() throws {
        let session = try open(), labels = session.project.labels.map(\.id)
        let row = try item("The lamp house, before", session)
        try session.setLabel(labels[0], of: row.id)
        let aside = try #require(Moves(row.id, in: session.project, Contents(session.project)))
        try session.move(aside, to: try #require(aside.aside))
        let alone = try item("The lamp house, before", session)
        #expect(alone.label?.id == labels[0])
        try session.setLabel(labels[1], of: alone.id)
        #expect(try item("The lamp house, before", session).label?.id == labels[1])
        try session.setLabel(nil, of: alone.id)
        #expect(try item("The lamp house, before", session).label == nil)
        try session.setTarget(300, for: .section(try #require(alone.id.section)))
        #expect(session.project.words(aimedAt: .section(try #require(alone.id.section))) == 300)
        try session.setTarget(nil, for: .section(try #require(alone.id.section)))
        #expect(session.project.words(aimedAt: .section(try #require(alone.id.section))) == nil)
    }

    @Test("The only scene of a chapter is listed once it has a label of its own")
    func onlyScene() throws {
        let session = try open(), chapter = try item("A letter under the chair", session), id = try #require(chapter.id.section)
        #expect(chapter.children.isEmpty)
        let scene = try #require(session.project.sections[id]?.scenes.first).id
        try session.setLabel(session.project.labels[1].id, of: .scene(scene, in: id))
        #expect(try item("A letter under the chair", session).children.map(\.label?.name) == ["Done"])
    }

    @Test("Only one label: its rows, what they are inside of, and nothing else")
    func filtering() throws {
        let session = try open(), label = session.project.labels[0].id
        #expect(Contents(session.project).only(label) == [])
        try session.setLabel(label, of: try item("The lamp house, before", session).id)
        try session.setLabel(label, of: try item("Three bells for the door", session).id)
        let titles = rows(Contents(session.project).only(label)).map(\.title)
        #expect(titles == ["Manuscript", "Low water", "The crossing", "The lamp house, before", "High water", "Three bells for the door"])
    }

    @Test("A row knows all its storylines, each is found under all of them, and choosing one again takes it off")
    func storylines() throws {
        let session = try open(), work = session.project.labels[0].id, done = session.project.labels[1].id
        let boat = try #require(try session.addStoryline(named: "  The\nboat ", .palette("sky")))
        let letter = try #require(try session.addStoryline(named: "The letter", .palette("rose")))
        #expect(try session.addStoryline(named: " ", .palette("rose")) == nil)
        #expect(try session.addStoryline(named: "The boat", .palette("rose")) == boat && session.project.labels.count == 4)
        let row = try item("The lamp house, before", session).id
        func worn() throws -> [String] { try item("The lamp house, before", session).labels.map(\.name.string) }
        try session.chooseLabel(work, of: [row])
        try session.chooseLabel(boat, of: [row])
        try session.setEnd(of: letter, row)
        #expect(try worn() == ["Needs work", "The boat", "The letter"])
        #expect(Contents(session.project).count(of: letter) == 1 && !Contents(session.project).only(boat).isEmpty)
        try session.chooseLabel(done, of: [row])
        #expect(try worn() == ["Done", "The boat", "The letter"])
        try session.chooseLabel(letter, of: [row])
        #expect(try worn() == ["Done", "The boat"] && session.project.end(of: letter) == nil)
        session.undo()
        #expect(try worn() == ["Done", "The boat", "The letter"] && session.project.end(of: letter) == row.subject)
    }

    // MARK: Counts

    /// The counter against counting everything, after many changes of every kind.
    @Test("Counting only what changed gives the same as counting everything", arguments: 0..<6)
    func counting(_ seed: UInt64) async throws {
        let session = try open(), counter = WordCounter()
        var random = RandomChanges(seed, session)
        for _ in 0..<12 {
            try random.make(3)
            let project = session.project, counts = await counter.count(project)
            #expect(counts.words(in: .book) == project.wordCount)
            for id in project.outline.all {
                let all = project.outline.node(id)?.all ?? []
                #expect(counts.words(in: .section(id)) == all.reduce(0) { $0 + (project.sections[$1]?.wordCount ?? 0) })
                for scene in project.sections[id]?.scenes ?? [] {
                    #expect(counts.words(in: .scene(scene.id)) == scene.blocks.reduce(0) { $0 + $1.wordCount })
                }
            }
        }
    }

    @Test("A letter in a long book makes one paragraph be counted")
    func onlyWhatChanged() async throws {
        let session = try open(try InventedText.long(chapters: 6, wordsPerChapter: 2_000)), counter = WordCounter()
        _ = await counter.count(session.project)
        #expect(await counter.read > 100)
        try session.type("x")
        _ = await counter.count(session.project)
        #expect(await counter.read == 1)
    }

    @Test("The line names what the author is in by its own word")
    func words() async throws {
        let session = try open(), counter = WordCounter()
        func line(_ title: String) async throws -> WordLine {
            WordLine(await counter.count(session.project), in: session.project, at: try item(title, session).id.section)
        }
        #expect(try await line("A letter under the chair").text == "10 words in this chapter")
        #expect(try await line("A letter under the chair").short == "10 words")
        #expect(try await line("Dedication").text == "6 words in the dedication")
        #expect(try await line("Acknowledgements").text == "9 words in the acknowledgements")
        #expect(try await line("Chapter 5").text == "No words in this chapter")
        #expect(try await line("Cut: the auction").text.hasSuffix("words in this scene"))
        // A part is as long as its chapters.
        #expect(try await line("High water").text == "12 words in this part")
        #expect(WordLine(await counter.count(session.project), in: session.project, at: nil).text.hasSuffix(" words in the book"))

        let letter = try #require(try item("A letter under the chair", session).id.section)
        try session.setTarget(2_000, for: .section(letter))
        #expect(try await line("A letter under the chair").text == "10 of \(2_000.formatted())")
        #expect(try await line("A letter under the chair").spoken == "10 of \(2_000.formatted()) words in this chapter")
        try session.setTarget(0, for: .section(letter))
        #expect(try await line("A letter under the chair").text == "10 words in this chapter")
        #expect(SectionNames.whole(.stagePlay) == "play" && SectionNames.whole(.shortStory) == "story" && SectionNames.whole("new") == "book")
    }

    @Test("A play counts its acts")
    func play() async throws {
        let session = try open(try InventedText.play()), counts = await WordCounter().count(session.project)
        let body = session.project.outline[.body][0].section
        let role = try #require(session.project.sections[body]?.header.role)
        #expect(WordLine(counts, in: session.project, at: body).text.hasSuffix("words in this \(SectionNames.name(of: role).lowercased())"))
        #expect(role != .chapter)
    }

    @Test("Today in words")
    func today() {
        #expect(WordLine.today(WordChange(added: 320)) == "320 written")
        #expect(WordLine.today(WordChange(added: 320, removed: 40)) == "320 written, 40 deleted")
        #expect(WordLine.words(1) == "1 word")
    }
}
