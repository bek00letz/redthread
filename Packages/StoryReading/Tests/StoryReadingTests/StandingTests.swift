import Foundation
import PracticeBook
import ProjectModel
import ProjectSession
import StoryFacts
import StoryMemory
import Testing
@testable import StoryReading

/// Where the author puts people on a board, who has died, and for whom the book keeps a place open.
@MainActor @Suite(.serialized)
struct StandingTests {
    let desk: Desk
    init() throws { desk = try Desk() }

    private func open(_ chapters: [String], _ names: [String]) async throws -> BookReader {
        var ids = IdentityMaker(Dice(5)), project = Project(id: ids.make(), title: "Trial")
        for text in chapters {
            let id = try project.addSection(role: .chapter, ids: &ids)
            try project.type(text, replacing: 0..<0, in: id, ids: &ids)
        }
        let model = ReadingModel(names: Told(names: names.map { .init($0, .person) }), phrases: PracticeSorter(PracticeSuggester()))
        let reader = BookReader(try desk.open(project), model: model, conditions: Weather(), pace: .hurried)
        try await wait { reader.isAtRest }
        return reader
    }

    private func id(_ name: String, _ reader: BookReader) throws -> ItemID { try #require(reader.reading!.record.entities.first { $0.label == name }, "\(name)").id }

    private func rename(_ old: String, _ new: String, _ reader: BookReader) throws {
        try reader.session.change("Rename") { project, _ in
            try project.rename(project.texts.compactMap { text in
                let parts = text.text.string.ranges(of: old).map { range in
                    Project.NameChange.Part(range.lowerBound.utf16Offset(in: text.text.string)..<range.upperBound.utf16Offset(in: text.text.string), ExactString(new))
                }
                return parts.isEmpty ? nil : .init(text.place, was: text.text, parts: parts)
            })
            return nil
        }
    }

    @Test func aPlaceIsKeptAndTakenBackAndReadsNothingAgain() async throws {
        let reader = try await open(["They saw Mara Voss and Tobin Hale. Mara Voss left."], ["Mara Voss", "Tobin Hale"])
        let mara = try id("Mara Voss", reader), tobin = try id("Tobin Hale", reader), before = reader.session.project
        try reader.put([OnBoard(mara): PinPlace(x: 12.5, y: -40), OnBoard(tobin): PinPlace(x: 300, y: 0), OnBoard(mara, "mother"): PinPlace(x: 1, y: 2)], on: .people)
        #expect(reader.isAtRest && reader.isCurrent, "Nothing in the book is another")
        #expect(reader.places(on: .people) == [OnBoard(mara): PinPlace(x: 12.5, y: -40), OnBoard(tobin): PinPlace(x: 300, y: 0), OnBoard(mara, "mother"): PinPlace(x: 1, y: 2)])
        #expect(reader.session.project.decisions.map(\.answer.string).sorted() == ["people 1 2 mother", "people 12.5 -40", "people 300 0"])

        try reader.put([OnBoard(mara): PinPlace(x: 7, y: 7)], on: .people)
        #expect(reader.places(on: .people)[OnBoard(mara)] == PinPlace(x: 7, y: 7) && reader.session.project.decisions.count == 3)
        reader.session.undo()
        #expect(reader.places(on: .people)[OnBoard(mara)] == PinPlace(x: 12.5, y: -40))
        try reader.forgetPlaces(on: .people)
        #expect(reader.places(on: .people).isEmpty)
        for _ in 0..<2 { reader.session.undo() }
        #expect(reader.session.project == before)
    }

    @Test func whoeverIsNamedRightAfterHasAName() async throws {
        let reader = try await open(["They saw Mara Voss. Mara Voss’s sister Edda Marsh had come for a week.", "They went home with Mara Voss, and Edda Marsh wrote to Mara Voss."], ["Mara Voss", "Edda Marsh"])
        #expect(try reader.reading!.record.entity(id("Edda Marsh", reader))?.kind != .known(.person), "A marsh could be a place, so the card asks")
        #expect(reader.reading!.facts.unnamedRelatives.map(\.word) == ["sister"] && reader.reading!.openPlaces.isEmpty)
    }

    @Test func whoHasDiedIsTheAuthorsWord() async throws {
        let reader = try await open(["They buried Mara Voss, who was dead. Tobin Hale wept."], ["Mara Voss", "Tobin Hale"])
        let mara = try id("Mara Voss", reader)
        #expect(reader.dead.isEmpty, "The book isn't read for it")
        try reader.setDead(mara, true)
        try reader.setDead(mara, true)
        #expect(reader.dead == [mara] && reader.session.project.decisions.count == 1 && reader.isAtRest)
        try reader.setDead(mara, false)
        #expect(reader.dead.isEmpty && reader.session.project.decisions.isEmpty)
        reader.session.undo()
        #expect(reader.dead == [mara])
    }

    /// Above their lines a script has everybody in capitals, and nowhere else.
    @Test(arguments: [false, true]) func allOfItStaysWhenTheAuthorGoesBack(_ isInCapitals: Bool) async throws {
        let text = ["Mara", "No, never.", "Tobin", "Yes, always.", "Mara", "Why?", "Tobin", "Because."].enumerated().map { $0 % 2 == 0 && isInCapitals ? $1.uppercased() : $1 }
        let reader = try await open([text.joined(separator: "\n")], []), session = reader.session, chapter = session.project.outline.all[0]
        try session.change("Form") { project, _ in
            for (index, block) in project.sections[chapter]!.blocks.enumerated() { try project.updateBlock(block.id, in: chapter) { $0.kind = index % 2 == 0 ? .cue : .dialogue } }
            return nil
        }
        _ = try await session.saveVersion(named: "First")
        try session.type("Oh. ", replacing: 5..<5, in: chapter)
        try await wait { reader.isAtRest && reader.isCurrent }
        let mara = try id("Mara", reader), tobin = try id("Tobin", reader)
        try reader.keep(FamilyAnswer(Tie(mara, tobin, .siblings, in: session.project.worlds[0].id, basis: .author), called: ["Mara", "Tobin"], isTrue: true))
        try reader.put([OnBoard(mara): PinPlace(x: 7, y: 7)], on: .people)
        try reader.setDead(tobin, true)
        for name in ["First", "Before"] {
            let version = try #require(await session.versions().versions.first { $0.version.name.string == name })
            try await session.restore(session.contents(of: version.version), undoName: "Back", keeping: "Before")
            try await wait { reader.isAtRest && reader.isCurrent }
            #expect(reader.dead == [tobin] && reader.places(on: .people).keys.map(\.person) == [mara], "\(name)")
            #expect(reader.reading!.ties.contains { $0.relation == .siblings && $0.basis == .author && Set([$0.one, $0.two]) == [mara, tobin] }, "\(name)")
        }
    }

    @Test func bothFollowANewName() async throws {
        let reader = try await open(["They saw Mara Voss and Tobin Hale. Mara Voss left."], ["Mara Voss", "Tobin Hale", "Ilse Brandt"]), mara = try id("Mara Voss", reader)
        try reader.put([OnBoard(mara): PinPlace(x: 5, y: 6)], on: .people)
        try reader.setDead(mara, true)
        try rename("Mara Voss", "Ilse Brandt", reader)
        try await wait { reader.isAtRest && reader.isCurrent }
        let ilse = try id("Ilse Brandt", reader)
        #expect(reader.places(on: .people) == [OnBoard(ilse): PinPlace(x: 5, y: 6)] && reader.dead == [ilse])
    }

    /// Whoever had the card keeps the place. Joined again, there is one place and nobody is dead twice.
    @Test func bothFollowWhoIsToldApartAndJoined() async throws {
        let reader = try await open(["At noon they saw Tom. They liked Tom.", "They found Tom asleep. Nobody missed Tom."], ["Tom"]), tom = try id("Tom", reader)
        try reader.put([OnBoard(tom): PinPlace(x: 5, y: 6)], on: .people)
        try reader.setDead(tom, true)
        var separation = try #require(reader.separation(of: tom))
        separation.say(1, at: [2, 3])
        let people = try reader.keep(separation)
        try await wait { reader.isAtRest }
        #expect(reader.places(on: .people) == [OnBoard(people[0]): PinPlace(x: 5, y: 6)] && reader.dead == [people[0]])

        try reader.put([OnBoard(people[1]): PinPlace(x: 500, y: 6)], on: .people)
        try reader.setDead(people[1], true)
        #expect(reader.places(on: .people).count == 2 && reader.dead.count == 2)
        try reader.join(people[1], with: people[0])
        try await wait { reader.isAtRest }
        #expect(reader.places(on: .people) == [OnBoard(people[0]): PinPlace(x: 5, y: 6)] && reader.dead == [people[0]])
        #expect(reader.session.project.decisions.count { [.standsAt, .died].contains($0.kind) } == 2)
    }

    @Test func aSpotFromANewerVersionIsLeftAlone() {
        #expect(Spot("people 1 2 step mother")?.relative == "step mother")
        for text in ["", "people", "people 1", "people a b", "people nan 1", "people inf 1"] { #expect(Spot(text) == nil, "\(text)") }
        #expect(Spot("plot 1 2")?.board == "plot")
    }

    // MARK: Open places

    @Test func aPlaceIsOpenForWhomTheBookDoesntName() async throws {
        let reader = try await open(
            ["Mara Voss came home. Her mother slept. Mara Voss sat down. Her mother woke. Tobin Hale was Mara Voss's brother. Tobin Hale sang. His mother laughed. Tobin Hale's wife slept. Tobin Hale's sons sang."],
            ["Mara Voss", "Tobin Hale", "Ilse Brandt"]
        )
        let mara = try id("Mara Voss", reader), tobin = try id("Tobin Hale", reader)
        #expect(reader.reading!.openPlaces.map { "\($0.word) \($0.isFirst) \($0.owner == mara ? "Mara" : "Tobin") \($0.others.count)" } == ["mother true Mara 1", "wife true Tobin 0"], "Brother and sister have one mother")

        // Named by the author, she keeps no place open any more.
        try reader.session.change("Type") { project, ids in
            try project.type("They met Ilse Brandt. ", replacing: 0..<0, in: project.outline.all[0], ids: &ids)
            return nil
        }
        try await wait { reader.isAtRest && reader.isCurrent }
        let ilse = try id("Ilse Brandt", reader), world = reader.reading!.record.entities[0].world
        try reader.keep(FamilyAnswer(Tie(ilse, tobin, .parent, in: world, basis: .author), called: ["Ilse Brandt", "Tobin Hale"], isTrue: true))
        try await wait { reader.isAtRest }
        #expect(reader.reading!.openPlaces.map(\.word) == ["wife"])
    }
}
