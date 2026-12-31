import Foundation
import PracticeBook
import ProjectModel
import ProjectSession
import StoryMemory
import Testing
@testable import StoryReading

/// What is pinned to somebody, and what the author noted about them, when two with one name are told apart and joined.
@MainActor @Suite(.serialized)
struct PinnedPeopleTests {
    let desk: Desk
    init() throws { desk = try Desk() }

    private func open(_ chapters: [String]) async throws -> BookReader {
        var ids = IdentityMaker(Dice(5)), project = Project(id: ids.make(), title: "Trial")
        for text in chapters {
            let id = try project.addSection(role: .chapter, ids: &ids)
            try project.type(text, replacing: 0..<0, in: id, ids: &ids)
        }
        let model = ReadingModel(names: Told(names: [.init("Tom", .person)]), phrases: PracticeSorter(PracticeSuggester()))
        let reader = BookReader(try desk.open(project), model: model, conditions: Weather(), pace: .hurried)
        try await wait { reader.isAtRest }
        return reader
    }

    private func tom(_ reader: BookReader) throws -> ItemID { try #require(reader.reading?.record.entities.first { $0.names.contains { $0.text == "Tom" } }).id }

    /// A note that belongs to them, and their own card beside it.
    private func pin(_ words: ExactString, to id: ItemID, _ reader: BookReader) throws -> (note: PinID, card: PinID) {
        try reader.confirm(id, as: .person)
        let note = try reader.session.addPin(.note(words), at: PinPlace(x: 0, y: 0), belongingTo: [.item(id)])
        let card = try reader.session.addPin(.card(.item(id)), at: PinPlace(x: 300, y: 0))
        return (try #require(note), try #require(card))
    }

    private func pins(of id: ItemID, _ reader: BookReader) -> Set<PinID> { Set(reader.session.project.belongings.pins(of: .item(id)).map(\.id)) }
    private func shown(by pin: PinID, _ reader: BookReader) -> Subject? {
        let project = reader.session.project
        return project.board?.pin(pin).flatMap { project.belongings.shown(by: $0) }
    }

    /// - Parameter pinned: who has pins, and so is an item of the project: the first, the second or both.
    @Test(arguments: [[0], [1], [0, 1]])
    func theOneWhoIsLeftHasAllOfIt(pinned: [Int]) async throws {
        let reader = try await open(["Tom had red hair.", "They saw Tom swim. Tom had black hair."])
        var separation = try #require(reader.separation(of: try tom(reader)))
        separation.say(1, at: [1])
        let people = try reader.keep(separation)
        try await wait { reader.isAtRest }
        var all: [(note: PinID, card: PinID)] = []
        for person in pinned { all.append(try pin(ExactString("Idea \(person)"), to: people[person], reader)) }
        for person in pinned { try reader.session.change("Note") { project, _ in try project.updateItem(people[person]) { $0.note = ExactString("Head \(person)") }; return nil } }
        try await wait { reader.isAtRest }
        // Being pinned changes nothing about who is meant where.
        #expect(reader.reading!.record.shared.first?.people == people)
        let before = reader.session.project

        try reader.join(people[1])
        try await wait { reader.isAtRest }
        let one = try tom(reader)
        #expect(pins(of: one, reader) == Set(all.map(\.note)) && all.allSatisfy { shown(by: $0.card, reader) == .item(one) })
        #expect(reader.session.project.board == before.board, "Nobody touched the board")
        #expect(reader.reading!.record.entities.count == 1 && reader.reading!.record.shared.isEmpty, "Nobody stays behind")
        #expect(reader.reading!.entity(one)?.mentions.count == 3 && reader.session.project.problems() == [])
        let joined = reader.session.project

        // Told apart again: whoever had the card keeps all of it, and whoever is new begins with nothing.
        var again = try #require(reader.separation(of: one))
        again.say(1, at: [1])
        let now = try reader.keep(again)
        try await wait { reader.isAtRest }
        #expect(now[0] == one && pins(of: one, reader) == Set(all.map(\.note)) && pins(of: now[1], reader).isEmpty)
        #expect(reader.reading!.record.shared.first?.people == now)

        reader.session.undo()
        #expect(reader.session.project == joined)
        reader.session.undo()
        #expect(reader.session.project == before)
        for (person, pins) in zip(pinned, all) { #expect(self.pins(of: people[person], reader) == [pins.note] && shown(by: pins.card, reader) == .item(people[person])) }
        await reader.close()
    }

    @Test func whomTheTextToldApart() async throws {
        let reader = try await open(["They saw old Tom scold young Tom. Old Tom had grey hair."])
        let old = try #require(reader.reading!.record.entities.first { $0.label == "old Tom" }).id
        let his = try pin("Lost his boat", to: old, reader)
        try await wait { reader.isAtRest }
        try reader.join(old)
        try await wait { reader.isAtRest }
        let one = try tom(reader)
        #expect(pins(of: one, reader) == [his.note] && shown(by: his.card, reader) == .item(one))
        #expect(reader.reading!.record.entities.count == 1)
        await reader.close()
    }

    @Test func twoOfThree() async throws {
        let reader = try await open(["They saw Tom swim. Tom had red hair.", "They heard Tom sing.", "They found Tom asleep.", "Nobody missed Tom."])
        var separation = try #require(reader.separation(of: try tom(reader)))
        separation.say(1, at: [2])
        separation.say(2, at: [3])
        let people = try reader.keep(separation)
        try await wait { reader.isAtRest }
        let pinned = try people.map { try pin("Idea", to: $0, reader) }
        try await wait { reader.isAtRest }
        #expect(reader.reading!.record.shared.first?.people == people)
        try reader.join(people[2], with: people[1])
        try await wait { reader.isAtRest }
        #expect(reader.reading!.record.shared.first?.people == [people[0], people[1]] && reader.reading!.record.entities.count == 2)
        #expect(pins(of: people[1], reader) == [pinned[1].note, pinned[2].note] && pins(of: people[0], reader) == [pinned[0].note])
        #expect(shown(by: pinned[2].card, reader) == .item(people[1]))
        await reader.close()
    }
}
