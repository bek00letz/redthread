import AppKit
@testable import PinboardPage
import ProjectModel
import ProjectSession
import StoryCards
@testable import StoryReading
import Testing
@testable import AskMe

/// Somebody gets another name everywhere while a question is open. It is still the same question and the same note.
@Suite("A new name while a question is open", .serialized) @MainActor
struct RenamedTests {
    /// A book that says next to nothing about Marek, read by the rules alone.
    @MainActor
    private final class Boats: PinboardGuide {
        let evening: Evening, reader: BookReader, page: AskMeController
        var session: ProjectSession { evening.session }

        /// - Parameter isHole: asks about the hole, and otherwise about Marek.
        init(isHole: Bool) async throws {
            evening = try Evening()
            let session = evening.session
            try session.change("Sample") { project, ids in
                project = Project(id: project.id, title: "Boats")
                let section = try project.addSection(role: .chapter, title: "One", ids: &ids), header = project.sections[section]!.header
                let scenes = [
                    ["“You are late,” said Marek.", "The door was open, and Marek did not look up.", "In the evening Marek counted the boats."],
                    ["“Not tonight,” said Marek.", "On the wall hung [what does Marek keep on the wall?]."],
                ]
                try project.setSection(ProjectSection(header: header, scenes: scenes.map { ProjectScene(id: ids.make(), blocks: $0.map { TextBlock(id: ids.make(), text: ExactString($0)) }) }))
                return nil
            }
            reader = BookReader(session, model: nil)
            page = AskMeController(evening.desk, isHole ? [HoleQuestions(session)] : [LittleKnownQuestions(reader)], dice: Dice(7))
            evening.desk.guide = self
            try await read()
            page.view.frame = CGRect(x: 0, y: 0, width: 860, height: 620)
            page.appear()
        }

        func read() async throws {
            for _ in 0..<6000 where !(reader.isCurrent && reader.isAtRest) { try await Task.sleep(for: .milliseconds(5)) }
            try #require(reader.isCurrent && reader.isAtRest)
        }

        /// As the app does it.
        func rename(_ old: String, to new: String) async throws {
            let reading = try #require(reader.reading)
            var draft = RenameDraft(try #require(reading.record.entities.first { $0.label == old }).id)
            draft.name = new
            draft.everyone[old] = true
            let list = RenameList(draft, after: nil, in: reading, project: session.project) { _ in "" }
            try await session.rename(list, undoName: "Rename everywhere", keeping: "Before")
            page.renamed(draft.item, to: list.newName, list.wordChanges)
        }

        func jot(_ words: String) throws {
            let paper = try #require(page.note.page)
            paper.insertText(words, replacementRange: paper.selectedRange())
        }

        var choices: [SubjectChoice] { [] }
        /// A scene, where a hole is, needs nobody to confirm it.
        func confirm(_ subject: Subject) throws { if subject.form == .item { try reader.confirm(ItemID(subject.uuid), as: .person) } }
        func open(_ subject: Subject) {}
    }

    @Test("A question about them has the new name, and a note goes to whoever that is now")
    func somebody() async throws {
        let boats = try await Boats(isHole: false), page = boats.page
        #expect(page.question?.words == "Tell me more about Marek")
        try await boats.rename("Marek", to: "Soren")
        let now = try #require(page.question)
        #expect(now.words == "Tell me more about Soren" && page.column.question.stringValue == now.words && page.column.never.words == "Don’t ask about Soren")
        #expect(now.raisedBy.quote == "Soren" && boats.session.project.stillReads(now.raisedBy))
        try await boats.read()
        page.readingChanged()
        #expect(page.question?.words == now.words && boats.reader.littleKnown.map(\.name) == ["Soren"] && page.question?.id == "more \(boats.reader.littleKnown[0].id)")
        try boats.jot("He mends nets.")
        let pin = try #require(boats.session.project.board?.pins.first), item = try #require(boats.session.project.items.first)
        #expect(item.name == "Soren" && boats.session.project.belongings.pins(of: .item(item.id)).map(\.id) == [pin.id])
        await boats.session.close()
    }

    @Test("A hole asks with the new name, and the note that was begun has it too and goes on")
    func hole() async throws {
        let boats = try await Boats(isHole: true), page = boats.page
        #expect(page.question?.words == "What does Marek keep on the wall?")
        try boats.jot("Marek has a map")
        try await boats.rename("Marek", to: "Soren")
        let now = try #require(page.question)
        #expect(now.words == "What does Soren keep on the wall?" && boats.session.project.stillReads(now.raisedBy) && page.column.question.stringValue == now.words)
        #expect(page.note.words == "Soren has a map" && page.note.page?.string == "Soren has a map")
        try boats.jot(" there.")
        #expect(boats.session.project.board?.pins.map(\.shows) == [.note("Soren has a map there.")])
        // Something else has the window for a while. It is still this one.
        page.disappear()
        page.appear()
        #expect(page.question?.id == now.id && page.note.words == "Soren has a map there.")
        await boats.session.close()
    }
}
