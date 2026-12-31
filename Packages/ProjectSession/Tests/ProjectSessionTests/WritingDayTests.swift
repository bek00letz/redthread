import Foundation
import InventedText
import ProjectModel
import Testing
@testable import ProjectSession

/// What is counted as written, and on which day. docs/FORMAT.md says what counts.
@Suite("Words written in a day", .serialized) @MainActor
struct WritingDayTests {
    /// Kept, because the files go away with it.
    private let desk: Desk

    init() throws { desk = try Desk() }

    /// A clock the test sets.
    final class Hands: @unchecked Sendable {
        var date: Date
        var zone: TimeZone
        init(_ date: String, _ zone: String) throws {
            self.date = try Date(date, strategy: .iso8601)
            self.zone = try #require(TimeZone(identifier: zone))
        }
    }

    private func open(_ date: String = "2031-04-02T10:00:00Z", _ zone: String = "UTC") throws -> (session: ProjectSession, hands: Hands) {
        let hands = try Hands(date, zone)
        let session = try desk.open(try desk.save(try InventedText.novel(), as: "Book"))
        session.clock = WritingClock(now: { hands.date }, timeZone: { hands.zone })
        return (session, hands)
    }

    private func today(_ session: ProjectSession) -> WordChange { session.package.writing.words(on: session.clock.today) }

    private func chapter(_ session: ProjectSession, _ title: ExactString = "The crossing") throws -> SectionID {
        try #require(session.project.sections.values.first { $0.title == title }).id
    }

    @Test("Letters typed one after the other count as the words they make")
    func typing() throws {
        let (session, _) = try open(), id = try chapter(session)
        for letter in " Then the lamp went out." { try session.type(String(letter), in: id) }
        #expect(today(session) == WordChange(added: 5))
        #expect(session.package.writing.sections == [id])
        // Every step of undo takes its own words back, and leaves no trace at the end.
        while session.undo() {}
        #expect(session.package.writing.isEmpty)
        while session.redo() {}
        #expect(today(session) == WordChange(added: 5))
    }

    @Test("Nothing else is writing: a new, moved, renamed or deleted part, a label, a target, a big change")
    func notWriting() async throws {
        let (session, _) = try open(), id = try chapter(session)
        try session.type(" Two words", in: id)
        let before = today(session)
        #expect(before == WordChange(added: 2))
        func contents() -> Contents { Contents(session.project) }

        let new = try session.add(ProjectForm.named(.novel).usualSection, from: id)
        let scene = try #require(session.project.sections[id]?.scenes.first)
        let row = try #require(contents().item(.scene(scene.id, in: id)))
        try session.rename(row, to: "Four words of title")
        let moves = try #require(Moves(row.id, in: session.project, contents()))
        let aside = try #require(moves.aside)
        try session.move(moves, to: aside)
        try session.setLabel(session.project.labels[0].id, of: .section(id))
        try session.setTarget(500, for: .day)
        try session.delete(try #require(contents().item(.section(id))))
        try session.delete(try #require(contents().item(.section(new))))
        // How an import, a replacement everywhere and a renamed person arrive.
        try await session.largeChange("Replace", keeping: "Before") { project, ids in
            let other = project.outline[.body][0].children[0].section
            try project.type("Many new words ", replacing: 0..<0, in: other, ids: &ids)
            return nil
        }
        let version = try await session.saveVersion(named: "Kept")
        try session.type(" Three more words", in: try chapter(session, "Three bells for the door"))
        try await session.restore(session.contents(of: version), undoName: "Restore", keeping: "Before")
        #expect(today(session) == WordChange(added: 5))
        // Going back over all of it takes away what was written, and nothing twice.
        while session.undo() {}
        #expect(session.package.writing.isEmpty)
    }

    @Test("Looking at an older version, bringing a chapter back and undoing that count nothing as written")
    func lookingBack() async throws {
        let (session, _) = try open(), id = try chapter(session), counter = WordCounter()
        let version = try await session.saveVersion(named: "Kept")
        try session.type(" Three more words", in: id)
        let written = session.package.writing, counts = await counter.count(session.project), now = session.project
        #expect(today(session) == WordChange(added: 3))

        let compared = try await session.compare(with: version)
        let looking = ProjectSession(lookingAt: now, folders: session.folders, besides: session)
        looking.look(at: compared.contents.project)
        looking.look(atBoth: await compared.marked(id))
        #expect(looking.text(id) == now.sections[id]?.plainText && looking.package.writing.isEmpty)
        looking.look(atBoth: nil)
        #expect(looking.isLooking(at: compared.contents.project) && looking.project == compared.contents.project)
        #expect(session.project == now && session.package.writing == written)
        #expect(await counter.count(session.project) == counts)

        // The book is as long as it was then. What was written today is still what was written.
        try await session.restore(id, from: compared.contents, undoName: "Bring back", keeping: "Before")
        #expect(await counter.count(session.project).book == counts.book - 3)
        #expect(session.package.writing == written)
        session.undo()
        #expect(session.project == now && session.package.writing == written)
        session.redo()
        #expect(session.package.writing == written)
    }

    @Test("Several changes made as one, such as dragging words, are not writing")
    func together() throws {
        let (session, _) = try open(), id = try chapter(session)
        try session.together("Move text") { try session.type(" and three more", in: id) }
        #expect(session.package.writing.isEmpty)
        session.undo()
        session.redo()
        #expect(session.package.writing.isEmpty)
    }

    /// Puts words at the beginning, the way pasting does.
    private func paste(_ text: String, in id: SectionID, broughtIn: Bool, _ session: ProjectSession) throws {
        try session.change("Paste", broughtIn: broughtIn) { project, ids in
            try project.type(text, replacing: 0..<0, in: id, ids: &ids)
            return nil
        }
    }

    @Test("Pasted words are in the day as brought in, and never count for its target")
    func pasting() throws {
        let (session, _) = try open(), id = try chapter(session)
        try paste("Three pasted words ", in: id, broughtIn: true, session)
        #expect(today(session) == WordChange(brought: 3))
        #expect(WordLine.today(today(session)) == "0 written")
        // Pasting is no reason to say that the author was here writing.
        #expect(session.lastDay == nil)
        try session.type(" and two", in: id)
        // Words of the book itself, only moved.
        try paste("They were here already ", in: id, broughtIn: false, session)
        #expect(today(session) == WordChange(added: 2, brought: 3))
        while session.undo() {}
        #expect(session.package.writing.isEmpty)
        while session.redo() {}
        #expect(today(session) == WordChange(added: 2, brought: 3))
    }

    @Test("Words dragged in from another app are brought in, and words dragged within the book are not")
    func dropping() throws {
        let (session, _) = try open(), id = try chapter(session)
        #expect(session.drag { (try? paste("Four words came along ", in: id, broughtIn: true, session)) != nil })
        #expect(today(session) == WordChange(brought: 4))
        #expect(session.drag { (try? paste("And these only moved ", in: id, broughtIn: false, session)) != nil })
        #expect(today(session) == WordChange(brought: 4))
        session.undo()
        #expect(today(session) == WordChange(brought: 4))
        session.undo()
        #expect(session.package.writing.isEmpty)
        // Refused halfway, so nothing came.
        struct Refused: Error {}
        #expect(throws: Refused.self) {
            try session.together("Move text") {
                try paste("Four words came along ", in: id, broughtIn: true, session)
                throw Refused()
            }
        }
        #expect(session.package.writing.isEmpty)
    }

    @Test("What is typed over midnight belongs to the day it began, and the next words to the new day")
    func midnight() throws {
        let (session, hands) = try open("2031-04-02T23:59:58Z"), id = try chapter(session)
        let first = session.clock.today
        for letter in " just before" { try session.type(String(letter), in: id) }
        hands.date += 3
        let second = session.clock.today
        #expect(second > first)
        for letter in "hand" { try session.type(String(letter), in: id) }
        #expect(session.package.writing.words(on: first) == WordChange(added: 2))
        session.endRun()
        try session.type(" and after", in: id)
        #expect(session.package.writing.words(on: second) == WordChange(added: 2))
        // Undone the next day, it is still taken off its own.
        session.undo()
        session.undo()
        #expect(session.package.writing.isEmpty)
    }

    @Test("The day is the author's own, and travelling moves nothing")
    func timeZones() throws {
        // The same moment is already the 3rd in Auckland and still the 2nd in Honolulu.
        let (session, hands) = try open("2031-04-02T20:00:00Z", "Pacific/Auckland"), id = try chapter(session)
        let there = try #require(CalendarDay("2031-04-03")), here = try #require(CalendarDay("2031-04-02"))
        try session.type(" one two three", in: id)
        #expect(session.package.writing.words(on: there) == WordChange(added: 3))
        hands.zone = try #require(TimeZone(identifier: "Pacific/Honolulu"))
        session.endRun()
        try session.type(" four", in: id)
        #expect(session.package.writing.words(on: there) == WordChange(added: 3))
        #expect(session.package.writing.words(on: here) == WordChange(added: 1))
        #expect(session.package.writing.days == [here, there])
    }

    @Test("It is saved with the words, found again, and survives a crash")
    func kept() async throws {
        let url = try desk.save(try InventedText.novel(), as: "Book")
        var session = try desk.open(url)
        let id = try chapter(session)
        try session.type(" Four words were typed", in: id)
        await session.flush()
        await desk.crash(session)
        session = try desk.open(url)
        #expect(today(session) == WordChange(added: 4))
        try await session.save(to: url)
        await session.close()
        session = try desk.open(url)
        #expect(today(session) == WordChange(added: 4))
        #expect(!session.hasUnsavedChanges)
    }
}
