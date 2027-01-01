import Foundation
import PracticeBook
import ProjectModel
import ProjectSession
import StoryCards
import StoryFacts
import StoryMemory
import Testing
@testable import StoryReading

/// Somebody the book calls by two names, whom the author makes one and two again.
@MainActor @Suite(.serialized)
struct JoiningTests {
    let desk: Desk
    init() throws { desk = try Desk() }

    private static let chapters = [
        "They saw Mika swim. Mika had red hair.",
        "They heard Микан sing. Микан’s brother Tom slept. Nobody saw Mika there.",
        "They came to Larkhouse. Merrow slept.",
    ]

    private func open(_ chapters: [String] = Self.chapters, _ names: [Suggestion.Name] = [
        .init("Mika", .person), .init("Микан", .person), .init("Tom", .person), .init("Larkhouse", .place), .init("Merrow", as: .unknown),
    ]) async throws -> BookReader {
        var ids = IdentityMaker(Dice(.random(in: 0...(.max)))), project = Project(id: ids.make(), title: "Trial")
        for text in chapters {
            let id = try project.addSection(role: .chapter, ids: &ids)
            try project.type(text, replacing: 0..<0, in: id, ids: &ids)
        }
        let model = ReadingModel(names: Told(names: names), phrases: PracticeSorter(PracticeSuggester()))
        let reader = BookReader(try desk.open(project), model: model, conditions: Weather(), pace: .hurried)
        try await wait { reader.isAtRest }
        return reader
    }

    private func id(_ name: String, _ reader: BookReader) throws -> ItemID { try #require(reader.reading?.record.entities.first { $0.isCalled(name) }, "\(name)").id }
    private func names(_ reader: BookReader) -> [[String]] { reader.reading!.record.entities.map { $0.names.map(\.text) }.sorted { $0[0] < $1[0] } }

    private func join(_ one: String, onto other: String, _ reader: BookReader) async throws {
        try reader.join(try id(one, reader), with: try id(other, reader))
        try await wait { reader.isAtRest }
    }

    /// What the card offers on the row of a name.
    private func part(_ name: String, _ reader: BookReader) async throws {
        let card = try #require(StoryCard(try id(name, reader), in: reader.reading!, questions: [], follow: reader.place) { _ in "Chapter" })
        let row = card.rows.lazy.compactMap { if case .words(let words) = $0, words.id == .name(name) { words } else { nil } }.first
        let correction = try #require(row?.corrections.first { $0.title == "“\(name)” is somebody else" })
        guard case .who(let answer) = correction.answer else {
            Issue.record("Another answer")
            return
        }
        try reader.keep(answer)
        try await wait { reader.isAtRest }
    }

    @Test(arguments: [("Mika", "Микан"), ("Микан", "Mika")])
    func theNameOfTheOneTheyAreDroppedOnStays(one: String, other: String) async throws {
        let reader = try await open(), before = reader.session.project, apart = names(reader), old = try [id(one, reader), id(other, reader)]
        #expect(reader.reading!.others(for: old[0]).first == old[1], "Who sounds alike comes first")
        try await join(one, onto: other, reader)
        let both = try #require(reader.reading!.entity(old[0]))
        #expect(both.names.map(\.text) == [other, one] && both.mentions.count == 5)
        #expect(both.id == reader.reading!.entity(old[1])?.id)
        // The same on a Mac that never saw the book, and after the file was written.
        let fresh = try await readingFromNothing(reader.session.project, nil)
        #expect(fresh.record.entities.contains { $0.names.map(\.text) == [other, one] })

        reader.session.undo()
        #expect(reader.session.project == before, "One undo")
        reader.session.redo()
        try await wait { reader.isAtRest }
        try await part(one, reader)
        #expect(names(reader) == apart)
        #expect(try [id(one, reader), id(other, reader)] == old, "Everybody is who they were")
        #expect(reader.reading!.entity(old[0])?.mentions.allSatisfy { $0.passage.quote.string == one } == true)
        // The newest word counts.
        try await join(one, onto: other, reader)
        #expect(reader.reading!.entity(old[0])?.names.count == 2)
        await reader.close()
    }

    @Test func everythingGoesAlongAndBack() async throws {
        let reader = try await open(), mika = try id("Mika", reader), other = try id("Микан", reader), tom = try id("Tom", reader)
        var notes: [ItemID: PinID] = [:]
        for (one, words) in [(mika, "Swims"), (other, "Sings")] {
            try reader.confirm(one, as: .person)
            notes[one] = try #require(try reader.session.addPin(.note("An idea"), at: PinPlace(x: 0, y: 0), belongingTo: [.item(one)]))
            try reader.session.change("Note") { project, _ in try project.updateItem(one) { $0.note = ExactString(words) }; return nil }
        }
        try reader.put([OnBoard(mika): PinPlace(x: 10, y: 10), OnBoard(tom): PinPlace(x: 50, y: 10)], on: .people)
        try reader.put([OnBoard(other): PinPlace(x: 90, y: 10)], on: .people)
        try reader.setDead(other, true)
        try await wait { reader.isAtRest }
        let facts = [mika, other].map { reader.reading!.facts(about: $0).map(\.words) }, dead = reader.dead, places = reader.places(on: .people), before = reader.session.project
        #expect(!facts[0].isEmpty && !facts[1].isEmpty && places.count == 3)

        try await join("Микан", onto: "Mika", reader)
        let reading = reader.reading!
        #expect(reading.current(other) == mika && Set(reading.facts(about: mika).map(\.words)) == Set(facts[0] + facts[1]))
        #expect(reading.family(of: mika).map(\.id) == [tom])
        #expect(Set(reader.session.project.belongings.pins(of: .item(mika)).map(\.id)) == Set(notes.values))
        #expect(reader.session.project.item(mika)?.note == "Swims\nSings")
        #expect(reader.dead == [mika] && reader.places(on: .people) == [OnBoard(mika): PinPlace(x: 10, y: 10), OnBoard(tom): PinPlace(x: 50, y: 10)])
        #expect(reading.record.entities.count == 4 && reader.lostAnswers.isEmpty && reader.session.project.problems() == [])

        try await part("Микан", reader)
        #expect([mika, other].map { reader.reading!.facts(about: $0).map(\.words) } == facts)
        #expect(reader.dead == dead && reader.places(on: .people) == places)
        for one in [mika, other] {
            #expect(reader.session.project.belongings.pins(of: .item(one)).map(\.id) == [notes[one]!])
            #expect(reader.session.project.item(one)?.note == before.item(one)?.note)
        }
        #expect(reader.session.project.problems() == [])
        await reader.close()
    }

    /// Only one of them is an item, so the other one has to become one to hold what was theirs.
    @Test func whoHasPinsGoesToWhoHasNone() async throws {
        let reader = try await open(), mika = try id("Mika", reader), other = try id("Микан", reader)
        try reader.confirm(other, as: .person)
        try await wait { reader.isAtRest }
        try await join("Микан", onto: "Mika", reader)
        #expect(try id("Mika", reader) == mika && reader.session.project.item(other)?.id == mika && reader.session.project.item(mika)?.name == "Mika")
        #expect(reader.reading!.entity(other)?.label == "Mika" && reader.reading!.record.entities.count == 4)
        try await part("Микан", reader)
        #expect(try id("Mika", reader) == mika && id("Микан", reader) == other)
        await reader.close()
    }

    @Test func threeComeApartWhereTheyWereJoined() async throws {
        let all = [["Larkhouse"], ["Merrow"], ["Mika"], ["Tom"], ["Микан"]]
        for isPinned in [false, true] {
            let reader = try await open()
            if isPinned { for name in ["Mika", "Микан", "Tom"] { try reader.confirm(try id(name, reader), as: .person) } }
            try await wait { reader.isAtRest }
            try await join("Микан", onto: "Mika", reader)
            try await join("Mika", onto: "Tom", reader)
            #expect(names(reader) == [["Larkhouse"], ["Merrow"], ["Tom", "Mika", "Микан"]])
            let joined = reader.session.project
            try await part("Микан", reader)
            #expect(names(reader) == [["Larkhouse"], ["Merrow"], ["Tom", "Mika"], ["Микан"]])
            try await part("Mika", reader)
            #expect(names(reader) == all)
            reader.session.undo()
            reader.session.undo()
            #expect(reader.session.project == joined)
            try await wait { reader.isAtRest }
            // Whoever came along goes along.
            try await part("Mika", reader)
            #expect(names(reader) == [["Larkhouse"], ["Merrow"], ["Mika", "Микан"], ["Tom"]])
            #expect(reader.session.project.problems() == [])
            await reader.close()
        }
    }

    @Test func aShortNameComesAlongWithItsLongOne() async throws {
        let reader = try await open(["They saw Mika swim. Микан Вейл slept. Nobody woke Микан."], [.init("Mika", .person), .init("Микан Вейл", .person), .init("Микан", .person)])
        #expect(names(reader) == [["Mika"], ["Микан Вейл", "Микан"]])
        try await join("Микан", onto: "Mika", reader)
        #expect(names(reader) == [["Mika", "Микан Вейл", "Микан"]], "What they are dropped on is chosen, and not the longest name")
        try await part("Микан", reader)
        #expect(names(reader) == [["Mika"], ["Микан Вейл", "Микан"]])
        await reader.close()
    }

    @Test func whoCanBeOne() async throws {
        let reader = try await open(), mika = try id("Mika", reader), house = try id("Larkhouse", reader), merrow = try id("Merrow", reader)
        let reading = reader.reading!
        #expect(!reading.canBeOne(mika, house) && !reading.canBeOne(house, mika) && !reading.canBeOne(mika, mika))
        #expect(reading.canBeOne(merrow, mika) && reading.canBeOne(merrow, house) && reading.canBeOne(house, merrow))
        #expect(throws: AnswerProblem.notAnAnswer) { try reader.join(mika, with: house) }
        try await join("Merrow", onto: "Larkhouse", reader)
        #expect(reader.reading!.entity(merrow)?.kind == .known(.place) && !reader.reading!.canBeOne(merrow, mika))
        try await part("Merrow", reader)
        try await join("Mika", onto: "Merrow", reader)
        #expect(reader.reading!.entity(merrow)?.kind == .known(.person) && reader.reading!.entity(mika)?.label == "Merrow")
        await reader.close()
    }

    /// A tie between the two says nothing once they are one, and is there again when they are two.
    @Test func whatTheyWereToEachOther() async throws {
        let reader = try await open(["They saw Mika swim. Mika’s brother Tom slept. They heard Tom sing."]), tom = try id("Tom", reader), mika = try id("Mika", reader)
        #expect(reader.reading!.family(of: tom).map(\.id) == [mika])
        try await join("Tom", onto: "Mika", reader)
        #expect(reader.reading!.family(of: mika).isEmpty && reader.reading!.ties.isEmpty)
        try await part("Tom", reader)
        #expect(reader.reading!.family(of: tom).map(\.id) == [mika])
        await reader.close()
    }

    /// A new name for the one leaves the heading where the author put it.
    @Test func theHeadingFollowsANewName() async throws {
        let reader = try await open()
        try await join("Микан", onto: "Mika", reader)
        try reader.session.change("Rename") { project, ids in
            for decision in project.decisions where decision.kind == .sameThing {
                project.removeDecision(decision.id)
                project.addDecision(.sameThing, answer: decision.answer, names: ["Zoran", "Микан"], in: decision.world, ids: &ids)
            }
            return nil
        }
        try await wait { reader.isAtRest }
        #expect(names(reader).contains(["Zoran", "Микан"]))
        await reader.close()
    }

    // MARK: What the author sees of it

    private func card(_ name: String, _ reader: BookReader, _ times: [String: Int] = [:]) throws -> StoryCard {
        try #require(StoryCard(try id(name, reader), in: reader.reading!, questions: [], follow: reader.place, times: { times[$0] }) { _ in "Chapter 1" })
    }

    private func nameRows(_ card: StoryCard) -> [StoryCard.Words] { card.rows.compactMap { if case .words(let words) = $0, words.name != nil { words } else { nil } } }

    @Test func oneNameIsNoSectionAndTwoAre() async throws {
        let reader = try await open()
        let one = try #require(nameRows(try card("Mika", reader)).first)
        #expect(one.text == "First in Chapter 1" && one.line.isEmpty && one.name == "Mika" && one.corrections.isEmpty)
        #expect(nameRows(try card("Mika", reader, ["Mika": 3])).first?.text == "3 times, first in Chapter 1")
        #expect(nameRows(try card("Mika", reader, ["Mika": 1])).first?.text == "Once, in Chapter 1")
        #expect(!(try card("Mika", reader)).rows.contains { $0 == .heading("Name") || $0 == .heading("Names") })

        try await join("Микан", onto: "Mika", reader)
        let both = try card("Mika", reader, ["Mika": 3, "Микан": 2]), rows = nameRows(both)
        #expect(both.rows.contains(.heading("Names")) && rows.map(\.text) == ["Mika", "Микан"])
        #expect(rows.map(\.line) == ["3 times, first in Chapter 1", "2 times, first in Chapter 1"])
        #expect(rows[1].corrections.map(\.title) == ["“Микан” is somebody else"])
    }

    @Test func aCardOffersWhomSomebodyIsTheSameAs() async throws {
        let reader = try await open(), reading = try #require(reader.reading)
        #expect(try card("Mika", reader).corrections.map(\.title) == [
            "This is a place", "This is the same person as…", "Somebody else is called Mika too…", "This is no person and no place",
        ])
        // Somebody of whom nobody knows more than one mention.
        #expect(try card("Merrow", reader).corrections.map(\.title) == ["This is a person", "This is a place", "This is the same as…", "This is no person and no place"])
        #expect(Set(reading.sameAs(try id("Mika", reader)) { _ in "" }.map(\.name)) == ["Микан", "Tom", "Merrow"], "And no place")
        // The only place there is can be nobody but the one whose kind is open.
        #expect(reading.sameAs(try id("Larkhouse", reader)) { _ in "" }.map(\.name) == ["Merrow"])
        let mika = try #require(reading.sameAs(try id("Tom", reader)) { _ in "" }.first { $0.name == "Mika" })
        let other = try #require(reading.sameAs(mika.item!) { _ in "" }.first { $0.name == "Микан" })
        #expect(mika.taking(other) == "Will also be called Микан")
    }

    /// Another name for somebody isn't another one for the nickname, and the list says so before anything changes.
    @Test func renamingOneNameLeavesTheOtherAndSaysSo() async throws {
        let reader = try await open(), session = reader.session
        try await join("Микан", onto: "Mika", reader)
        func list(_ draft: RenameDraft) -> RenameList { RenameList(draft, after: nil, in: reader.reading!, project: session.project) { _ in "Chapter" } }
        var draft = RenameDraft(try id("Mika", reader))
        draft.name = "Mara"
        draft.everyone["Mika"] = true
        for row in list(draft).rows { if case .place(let place) = row, place.canChange { draft.answers[place.id] = .change } }
        let list = list(draft)
        #expect(list.rows.contains(.note("“Микан” stays as it is in 2 places.")), "\(list.rows)")
        #expect(list.forms.first { $0.old == "Микан" }?.new.isEmpty == true, "There is a field for it")
        try await session.rename(list, undoName: "Rename", keeping: "Before")
        try await wait { reader.isCurrent && reader.isAtRest }
        let words = session.project.outline.all.compactMap { session.project.sections[$0] }.flatMap(\.blocks).map(\.plainText).joined(separator: "\n")
        #expect(!words.contains("Mika") && words.contains("They heard Микан sing. Микан’s brother"))
        #expect(names(reader).contains(["Mara", "Микан"]), "They are still one: \(names(reader))")
    }
}
