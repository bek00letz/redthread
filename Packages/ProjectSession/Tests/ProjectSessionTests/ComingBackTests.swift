import Foundation
import InventedText
import ProjectModel
import Testing
@testable import ProjectSession

/// Notes in the author's head, and "Where was I?".
@Suite("Coming back", .serialized) @MainActor
struct ComingBackTests {
    private let desk: Desk
    private let hands: WritingDayTests.Hands

    init() throws {
        desk = try Desk()
        hands = try WritingDayTests.Hands("2031-04-02T10:00:00Z", "UTC")
    }

    private func open(_ url: URL? = nil) throws -> ProjectSession {
        let session = try desk.open(try url ?? desk.save(try InventedText.novel(), as: "Book")), hands = hands
        session.clock = WritingClock(now: { hands.date }, timeZone: { hands.zone })
        return session
    }

    private func wait(_ days: Double) { hands.date += days * 86400 }

    private func section(_ title: ExactString, _ session: ProjectSession) throws -> ProjectSection {
        try #require(session.project.sections.values.first { $0.title == title })
    }

    /// Types at the end of a scene.
    private func write(_ text: String, _ scene: Int, _ chapter: ExactString, _ session: ProjectSession) throws {
        let section = try section(chapter, session), block = try #require(section.scenes[scene].blocks.last)
        let end = try #require(section.position(of: block.id)) + block.length, id = section.id
        try session.change("Typing", at: .init(section: id, range: end..<end), isWriting: true) { project, ids in
            try project.type(text, replacing: end..<end, in: id, ids: &ids)
            let after = end + text.utf16.count
            return .init(section: id, range: after..<after)
        }
    }

    private func jot(_ note: String, _ scene: Int, _ chapter: ExactString, _ session: ProjectSession) throws {
        let section = try section(chapter, session)
        try session.setNote(note, of: .scene(section.scenes[scene].id), at: nil)
    }

    // MARK: Notes

    @Test("Letters typed into a note are one undo, count as no words, and are in the journal")
    func jotting() async throws {
        let url = try desk.save(try InventedText.novel(), as: "Book"), session = try open(url)
        let chapter = try section("The crossing", session), scene = NoteOwner.scene(chapter.scenes[1].id)
        var note = ""
        for letter in "The letter is from her" {
            note.append(letter)
            try session.setNote(note, of: scene, typed: (note.count - 1, note.count), isWordEnd: letter == " ", at: .init(section: chapter.id, range: 9..<9))
        }
        #expect(session.project.note(of: scene) == "The letter is from her")
        #expect(session.package.writing.isEmpty)
        #expect(session.undoName == "Note")
        // Elsewhere is another undo.
        try session.setNote("x", of: .scene(chapter.scenes[0].id), typed: (note.count, note.count + 1), at: nil)
        #expect(session.history.past.count == 2)
        await session.flush()
        await desk.crash(session)

        let again = try desk.open(url)
        guard case .broughtBack = again.recovery else { return #expect(Bool(false), "The journal had nothing") }
        #expect(again.project.note(of: scene) == "The letter is from her")
        session.undo()
        #expect(session.project.note(of: scene) == "The letter is from her")
        session.undo()
        #expect(session.project.note(of: scene) == "")
    }

    @Test("A note doesn't go anywhere but to its scene, also when that is gone")
    func goneScene() throws {
        let session = try open(), chapter = try section("The crossing", session), scene = chapter.scenes[1].id
        try session.change("Delete") { project, ids in
            try project.deleteScene(scene, ids: &ids)
            return nil
        }
        let before = session.project
        #expect(throws: EditError.noSuchNote) { try session.setNote("late", of: .scene(scene), at: nil) }
        #expect(session.project == before)
        #expect(session.memory.recent.isEmpty)
    }

    // MARK: How long it was

    @Test("After seven days the author is asked, not after six, and not once they write or say no")
    func absence() throws {
        let session = try open()
        #expect(session.absence == nil, "Nothing was ever written here")
        #expect(session.lastDay == nil)
        try write(" And so on.", 0, "The crossing", session)
        wait(6)
        #expect(session.absence == nil)
        wait(1)
        #expect(session.absence?.description == "2031-04-02")
        #expect(session.words(for: try #require(CalendarDay("2031-04-02")), locale: Locale(identifier: "en_GB")) == "2 April")
        session.putAwayAbsence()
        #expect(session.absence == nil)
        wait(30)
        #expect(session.absence == nil, "Still the same absence")
        try write(" More.", 0, "The crossing", session)
        wait(300)
        #expect(session.absence?.description == "2031-05-09", "Another absence")
        #expect(session.words(for: try #require(CalendarDay("2031-05-09")), locale: Locale(identifier: "en_GB")) == "9 May 2031")
        // Half a word, or a letter put right, is no new word and still writing.
        try write("s", 0, "The crossing", session)
        #expect(session.absence == nil)
    }

    @Test("What was put away and what was worked on are there after another launch")
    func remembered() async throws {
        let url = try desk.save(try InventedText.novel(), as: "Book"), session = try open(url)
        try write(" And so on.", 1, "The crossing", session)
        try await session.save(to: url)
        wait(9)
        session.putAwayAbsence()
        session.memory.isInspectorOpen = true
        await session.close()
        let again = try open(url)
        #expect(again.absence == nil)
        #expect(again.lastDay?.description == "2031-04-02")
        #expect(again.memory.isInspectorOpen)
        #expect(again.lastPlaces().map(\.id) == [.scene(try section("The crossing", again).scenes[1].id)])
    }

    // MARK: Where it was

    @Test("The last three scenes, newest first, with their names, last sentences and notes")
    func lastPlaces() throws {
        let session = try open()
        #expect(session.lastPlaces().isEmpty)
        try write(" Nobody had asked.", 0, "Three bells for the door", session)
        try write(" He sat down.", 1, "The crossing", session)
        try write(" It was hers.", 2, "The crossing", session)
        try jot("  The log is a lie.\n", 2, "The crossing", session)
        try write(" Then it tore.", 0, "A letter under the chair", session)
        let places = session.lastPlaces()
        #expect(places.map(\.name) == [
            PlaceName(title: "Chapter 2 · A letter under the chair"),
            PlaceName(title: "The lamp house, before", chapter: "Chapter 1 · The crossing"),
            PlaceName(title: "Scene 2", chapter: "Chapter 1 · The crossing"),
        ])
        #expect(places[0].words == "It took him until dark to work the letter free. Then it tore.")
        #expect(places[1].words.hasSuffix("On the last page there was a different hand. It was hers."))
        #expect(places.map(\.note) == ["", "The log is a lie.", ""])
        for place in places {
            let section = try #require(session.project.sections[place.place.section])
            let text = Array(section.plainText.utf16.prefix(place.place.range.lowerBound))
            #expect(String(decoding: text, as: UTF16.self).hasSuffix(String(place.words.suffix(9))), "It leads to where they stopped")
        }
        // Working there again brings it to the front, and nothing twice.
        try write(" Again.", 1, "The crossing", session)
        #expect(session.lastPlaces().map(\.name.title) == ["Scene 2", "Chapter 2 · A letter under the chair", "The lamp house, before"])
    }

    @Test("A scene that was moved, joined or set aside is found where it is now, and a deleted one is not")
    func afterChanges() throws {
        let session = try open(), crossing = try section("The crossing", session), bells = try section("Three bells for the door", session)
        try write(" One.", 0, "Three bells for the door", session)
        try write(" Two.", 1, "The crossing", session)
        try write(" Three.", 2, "The crossing", session)
        try session.change("Move") { project, ids in
            try project.moveScene(crossing.scenes[2].id, to: bells.id, at: 0, ids: &ids)
            try project.joinSceneToPrevious(crossing.scenes[1].id)
            return nil
        }
        var places = session.lastPlaces()
        #expect(places.map(\.id) == [.scene(crossing.scenes[2].id), .scene(crossing.scenes[0].id), .scene(bells.scenes[0].id)])
        #expect(places.map(\.place.section) == [bells.id, crossing.id, bells.id])
        #expect(places[0].words.hasSuffix("Three.") && places[1].words.hasSuffix("Two.") && places[2].words.hasSuffix("One."))
        try session.change("Delete") { project, ids in
            try project.deleteScene(crossing.scenes[2].id, ids: &ids)
            return nil
        }
        places = session.lastPlaces()
        #expect(places.map(\.id) == [.scene(crossing.scenes[0].id), .scene(bells.scenes[0].id)], "Its old chapter doesn't stand in for it")
        try session.change("Set aside") { project, ids in
            try project.setAside(crossing.scenes[0].id, ids: &ids)
            return nil
        }
        #expect(session.lastPlaces().first?.id == .scene(crossing.scenes[0].id))
    }

    @Test("On a second Mac there are the chapters from the file, and what is newer wins")
    func secondMac() async throws {
        let url = try desk.save(try InventedText.novel(), as: "Book"), first = try open(url)
        try write(" Here.", 1, "The crossing", first)
        wait(1)
        try write(" There.", 0, "Three bells for the door", first)
        try await first.save(to: url)
        await first.close()
        let mine = first.lastPlaces()

        let other = try Desk(), hands = hands
        let second = ProjectSession(try OpenedProject.open(url, folders: other.folders))
        second.clock = WritingClock(now: { hands.date }, timeZone: { hands.zone })
        #expect(second.memory.recent.isEmpty)
        #expect(second.lastDay?.description == "2031-04-03")
        let places = second.lastPlaces()
        // A chapter with one scene is that scene. In one with several, only the chapter is certain.
        #expect(places.map(\.name) == [PlaceName(title: "Chapter 4 · Three bells for the door"), PlaceName(title: "Chapter 1 · The crossing")])
        #expect(places[0].words == mine[0].words)
        #expect(places[1].words.hasSuffix("a different hand."), "The end of the chapter")
        wait(1)
        try write(" Later.", 0, "A letter under the chair", second)
        try await second.save(to: url)
        await second.close()

        // Back on the first one: its own scenes, and the chapter from the other Mac in front.
        let back = try open(url)
        #expect(back.lastPlaces().map(\.name.title) == ["Chapter 2 · A letter under the chair", "Chapter 4 · Three bells for the door", "Scene 2"])
    }

    @Test("Text outside every scene, and a planned scene with only a note, can be gone back to")
    func withoutScenes() throws {
        let session = try open(), thanks = try #require(session.project.sections.values.first { $0.header.role == .dedication })
        let end = thanks.length - 1
        try session.change("Typing", at: nil, isWriting: true) { project, ids in
            try project.type(" And for the cat.", replacing: end..<end, in: thanks.id, ids: &ids)
            return .init(section: thanks.id, range: (end + 17)..<(end + 17))
        }
        let third = try #require(session.project.sections.values.first { $0.scenes.count == 2 && $0.title.isEmpty })
        try session.setNote("The hat blows off", of: .scene(third.scenes[1].id), at: nil)
        let places = session.lastPlaces()
        #expect(places.map(\.id) == [.scene(third.scenes[1].id), .section(thanks.id)])
        #expect(places[0].words.isEmpty && places[0].note == "The hat blows off")
        #expect(places[1].name == PlaceName(title: "Dedication"))
        #expect(places[1].words == "For whoever kept the lamp lit. And for the cat.")
    }

    @Test("Last sentences end where the author stopped, take in short lines, and are never long")
    func sentences() throws {
        var ids = IdentityMaker(InventedText.Dice(5))
        func blocks(_ texts: String...) -> [TextBlock] { texts.map { TextBlock(id: ids.make(), text: ExactString($0)) } }
        func words(_ blocks: [TextBlock], _ index: Int, _ offset: Int) -> String {
            LastWords(in: blocks, at: .init(block: blocks[index].id, offset: offset)).words
        }
        let talk = blocks("The door was shut and had been shut since the winter. Nobody knocked.", "“Well?”", "“No.”", "")
        #expect(words(talk, 0, 60) == "The door was shut and had been shut since the winter. Nobody knocked.")
        #expect(words(talk, 0, 10) == "The door was shut and had been shut since the winter.")
        #expect(words(talk, 2, 5) == "Nobody knocked.\n“Well?”\n“No.”", "Two short lines alone say too little")
        #expect(words(talk, 3, 0).hasSuffix("“Well?”\n“No.”"), "After Return, the paragraph before")
        #expect(LastWords(in: talk, at: nil).words == words(talk, 2, 5), "Without a place, the end")
        #expect(LastWords(in: blocks(""), at: nil).words.isEmpty)
        let long = LastWords(in: blocks(String(repeating: "word ", count: 400) + "end"), at: nil).words
        #expect(long.hasPrefix("…word") && long.hasSuffix("word end") && long.count <= 281)
    }
}
