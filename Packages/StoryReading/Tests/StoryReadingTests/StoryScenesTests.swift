import PracticeBook
import ProjectModel
import StoryFacts
import StoryTime
import Testing
@testable import StoryReading

/// The scenes of a book as they were read. Everything that asks who was where goes by them.
@MainActor @Suite(.serialized)
struct StoryScenesTests {
    let desk: Desk
    init() throws { desk = try Desk() }

    private func read(_ project: Project, _ names: [String]) async throws -> BookReading {
        let model = ReadingModel(names: Told(names: names.map { .init($0, .person) }), phrases: PracticeSorter(PracticeSuggester()))
        let reader = BookReader(try desk.open(project), model: model, conditions: Weather(), pace: .hurried)
        try await wait { reader.isAtRest }
        return try #require(reader.reading)
    }

    private func names(_ who: [Who], _ reading: BookReading) -> [String] { who.compactMap { one in if case .item(let id) = one { reading.entity(id)?.label } else { nil } } }

    @Test func everySceneSaysWhoIsThere() async throws {
        let reading = try await read(PracticeBook.book([
            ("The lamp", ["= Down to the harbour\n\nIlse took the oars. Tobin watched Ilse, and Tobin said nothing.", "Tobin slept. Nobody woke Tobin. Ilse was far away."]),
            ("Salt", ["Nine years earlier the boat was new. Merrow sold it. Merrow counted the money.", "It rained."]),
        ], loose: ["Ilse danced. Merrow danced with Ilse, and then Merrow went home."]), ["Ilse", "Tobin", "Merrow"])
        let scenes = reading.scenes()
        #expect(scenes.map { names($0.who, reading) } == [["Ilse", "Tobin"], ["Tobin"], ["Merrow"], [], ["Ilse", "Merrow"]])
        #expect(scenes.map(\.isLoose) == [false, false, false, false, true])
        #expect(scenes.map { $0.goesBack?.quote.string } == [nil, nil, "Nine years earlier", nil, nil])
        let ilse = try #require(scenes[0].who.first)
        #expect(scenes.map { $0.isWithout(ilse) } == [false, false, true, true, false], "Named once is not there, and not away either")
        #expect(Set(scenes.map(\.id)).count == 5)
    }

    @Test func wordsInALanguageNobodyReadsSayNothing() async throws {
        let reading = try await read(PracticeBook.book([("Eins", ["Ilse kam. Ilse setzte sich."])], language: "de"), ["Ilse"])
        #expect(reading.scenes().allSatisfy { $0.isUnread && $0.who.isEmpty && !$0.isWithout(.item(ItemID(reading.project.id.uuid))) })
    }

    @Test func aChapterWithoutScenesIsOne() async throws {
        var ids = IdentityMaker(Dice(5)), project = Project(id: ids.make(), title: "Trial")
        let id = try project.addSection(role: .chapter, ids: &ids)
        try project.type("Then Ilse came in, and Ilse sat down.", replacing: 0..<0, in: id, ids: &ids)
        let reading = try await read(project, ["Ilse"])
        #expect(reading.scenes().map { names($0.who, reading) } == [["Ilse"]])
    }
}
