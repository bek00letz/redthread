import PracticeBook
import ProjectModel
import ProjectSession
import StoryCards
import StoryFacts
import StoryMemory
import StoryTime
import Testing
@testable import StoryReading

/// Somebody followed from scene to scene, and a place with whoever comes there.
@MainActor @Suite(.serialized)
struct ThroughTheBookTests {
    let desk: Desk
    init() throws { desk = try Desk() }

    /// All of them are named once in a chapter before the others, where nobody can take their names for ordinary words.
    private func read(_ chapters: [(String, [String])], loose: [String] = []) async throws -> BookReading {
        let names = ["Ilse", "Tobin", "Greta"].map { Suggestion.Name($0, .person) } + ["Larkhouse", "Vell"].map { Suggestion.Name($0, .place) }
        let model = ReadingModel(names: Told(names: names), phrases: PracticeSorter(PracticeSuggester()))
        let reader = BookReader(try desk.open(PracticeBook.book([("Before", ["They had heard of Ilse, of Tobin and of Greta, in Larkhouse as in Vell."])] + chapters, loose: loose, seed: .random(in: 0 ... .max))), model: model, conditions: Weather(), pace: .hurried)
        try await wait { reader.isAtRest }
        return try #require(reader.reading)
    }

    private func id(_ name: String, _ reading: BookReading) throws -> Who { .item(try #require(reading.record.entities.first { $0.isCalled(name) }).id) }
    private func names(_ who: [Who], _ reading: BookReading) -> [String] { who.map { one in if case .item(let id) = one { reading.entity(id)?.label ?? "" } else { "I" } } }
    private func words(_ stops: [ThroughTheBook.Stop]) -> [String] { stops.map { $0.words.quote.string.trimmingCharacters(in: .whitespacesAndNewlines) } }

    @Test func eachSceneHasItsOwnWords() async throws {
        let reading = try await read([
            ("One", ["It was late. Ilse was tired. It rained when Ilse took the oars.", "“Never!” cried Ilse. Tobin laughed, and Tobin sat down."]),
            ("Two", ["Nobody saw Tobin. Tobin rowed.", "Ilse came in. She sat down. Tobin watched Greta, and Greta laughed. Tobin fell."]),
        ], loose: ["Ilse danced. Ilse fell."])
        let stops = reading.follow(try id("Ilse", reading)).stops
        #expect(words(stops) == ["It rained when Ilse took the oars.", "“Never!” cried Ilse.", "Ilse came in.", "Ilse danced."])
        #expect(stops.map { names($0.others, reading) } == [[], ["Tobin"], ["Tobin", "Greta"], []])
        #expect(stops.map(\.scene.isLoose) == [false, false, false, true])
    }

    /// The card and the boards go by the same scenes.
    @Test func itIsInTheScenesTheBoardHas() async throws {
        let reading = try await read([("One", ["Ilse came in. She sat down.", "Tobin saw Ilse’s coat. Tobin left.", "Ilse rowed, and Ilse fell."])])
        for name in ["Ilse", "Tobin"] {
            let who = try id(name, reading)
            #expect(reading.follow(who).stops.map(\.id) == reading.scenes().filter { $0.who.contains(who) }.map(\.id), "\(name)")
        }
        let ilse = words(reading.follow(try id("Ilse", reading)).stops)
        #expect(ilse.count == 2)
    }

    /// Named once is enough for whoever does something there. A "he" or "she" says nothing.
    @Test(arguments: [
        ("In the morning it rained, and Ilse walked down to the quay.", true), ("Ilse came in.", true), ("In the morning Ilse walked down to the quay.", true),
        ("They spoke of Ilse. She was never there.", false), ("The captain and Ilse were no friends. She despised him.", false),
        ("Ilse’s coat hung there. She had left it.", false), ("Ilse was a baker. She wore a blue coat.", false), ("Ilse lived in Vell.", false),
        ("Ilse did not come.", false), ("If Ilse came in, they would stop.", false), ("Ilse had left.", false),
    ]) func whoeverDoesSomethingIsThere(_ text: String, _ isThere: Bool) async throws {
        let reading = try await read([("One", [text, "Ilse rowed. Ilse fell."])])
        let stops = reading.follow(try id("Ilse", reading)).stops
        #expect(words(stops).count == (isThere ? 2 : 1))
    }

    @Test func whereTheyAreIsSaidOnlyOfThemselves() async throws {
        let reading = try await read([("One", [
            "Ilse waited in Larkhouse. Tobin said nothing. Ilse rowed. Tobin called Ilse.",
            "Ilse went to Vell. Ilse came back to Larkhouse.",
            "Ilse spoke of Vell. Ilse had an aunt in Vell. Ilse laughed.",
        ])])
        func places(_ name: String) throws -> [String?] { try reading.follow(id(name, reading)).stops.map { $0.place.flatMap { reading.entity($0)?.label } } }
        let ilse = try places("Ilse"), tobin = try places("Tobin")
        #expect(ilse == ["Larkhouse", nil, nil])
        #expect(tobin == [nil])
        let house = reading.follow(try id("Larkhouse", reading)).stops, vell = reading.follow(try id("Vell", reading)).stops
        #expect(words(house) == ["Ilse waited in Larkhouse.", "Ilse came back to Larkhouse."] && house.map { names($0.others, reading) } == [["Ilse"], ["Ilse"]])
        #expect(words(vell) == ["Ilse went to Vell."])
    }

    @Test func aLongAbsenceIsCounted() async throws {
        let without = Array(repeating: "Tobin rowed. Tobin rowed.", count: 6)
        let reading = try await read([("One", ["Ilse came in. She sat down."] + without + ["Ilse rowed. Ilse fell."]), ("Two", ["Ilse danced. Ilse fell."] + without)])
        let away = reading.follow(try id("Ilse", reading)).stops.map(\.away)
        #expect(away == [6, 0, 6])
        // Where she may be meant, nobody can say that she is away.
        let perhaps = try await read([("One", ["Ilse came in. She sat down."] + without.prefix(3) + ["They spoke of Ilse."] + without.prefix(3) + ["Ilse rowed. Ilse fell."])])
        let near = perhaps.follow(try id("Ilse", perhaps)).stops.map(\.away)
        #expect(near == [0, 0])
    }

    /// Somebody tells a part without saying who they are. Whoever they never meet may be that one.
    @Test func whoeverMayTellItIsNotAway() async throws {
        let told = Array(repeating: "I took the oars. My hands were cold. Tobin rowed, and Tobin called me. I rowed until the bells.", count: 6)
        let reading = try await read([("One", ["Ilse came in. She sat down. Greta saw Ilse. Greta left."]), ("Two", told), ("Three", ["Ilse rowed. Ilse fell. Greta rowed. Greta fell. Tobin rowed. Tobin fell."])])
        #expect(reading.narration.tellers.count == 1)
        let away = reading.follow(try id("Ilse", reading)).stops.map(\.away)
        #expect(away == [0, 0])
        let narrator = try #require(reading.narration.tellers.first).who
        #expect(reading.follow(narrator).stops.count == 6 && words(reading.follow(narrator).stops).allSatisfy { $0 == "I took the oars." })
    }

    @Test func nobodyIsNowhere() async throws {
        let reading = try await read([("One", ["They spoke of Ilse. Tobin rowed. Tobin fell."])])
        #expect(reading.follow(try id("Ilse", reading)).stops.isEmpty)
    }

    // MARK: On the card

    private func card(_ who: Who, _ reading: BookReading, at point: Int? = nil, showsAll: Bool = false) throws -> StoryCard {
        let all = reading.project.outline.all
        return try #require(StoryCard(
            of: who, in: reading, questions: [], at: point.map { all[$0] }, showsAllScenes: showsAll, follow: { FollowedPassage(passage: $0, isBeingReadAgain: false) }
        ) { id in "Chapter \(all.firstIndex(of: id)!)" })
    }

    private func lines(_ card: StoryCard) -> [String] {
        card.rows.compactMap { row in
            switch row {
            case .scene(let scene): "\(scene.text) / \(scene.line)"
            case .away(let words, _): words
            case .allScenes(let count, let areShown): areShown ? "fewer" : "all \(count)"
            default: nil
            }
        }
    }

    /// The last three up to where the author is, and with a click all of them.
    @Test func theCardHasTheLastScenesBeforeThePoint() async throws {
        let reading = try await read([
            ("One", ["= The quay\n\nIlse took the oars. Tobin watched Ilse. Tobin fell."]), ("Two", ["Ilse danced. Ilse fell."]), ("Three", ["Ilse waited in Larkhouse. Ilse laughed."]),
            ("Four", ["Ilse sat down. Ilse laughed."]), ("Five", ["Ilse came back. Ilse left."]),
        ])
        let ilse = try id("Ilse", reading), last = ["Ilse waited in Larkhouse. / Chapter 3 · Larkhouse", "Ilse sat down. / Chapter 4", "Ilse came back. / Chapter 5", "all 5"]
        let first = ["Ilse took the oars. / Chapter 1 · The quay · with Tobin", "Ilse danced. / Chapter 2"]
        #expect(try lines(card(ilse, reading)) == last && lines(card(ilse, reading, at: 5)) == last)
        #expect(try lines(card(ilse, reading, at: 3)) == first + [last[0], "all 5"] && lines(card(ilse, reading, at: 0)) == first + [last[0], "all 5"])
        let all = try card(ilse, reading, at: 3, showsAll: true)
        #expect(lines(all) == first + last.prefix(3) + ["fewer"] && all.scenes.count == 5)
        #expect(try card(ilse, reading).scenes == all.scenes, "⌘G goes through all of them")
        let ids = all.rows.map(\.id)
        #expect(Set(ids).count == ids.count && ids.firstIndex(of: .heading("In the book")).map { ids[$0 + 1] } == .name("Ilse"))
        #expect(try lines(card(id("Tobin", reading), reading)).isEmpty, "One scene is where the name is")
    }

    @Test func aLongAbsenceIsSaidBetweenTheScenes() async throws {
        let without = Array(repeating: "Tobin rowed. Tobin fell.", count: 6)
        let reading = try await read([("One", ["Ilse came in. She sat down."] + without + ["Ilse danced. Ilse fell."] + without)])
        #expect(try lines(card(id("Ilse", reading), reading)) == ["Ilse came in. / Chapter 1", "Away for 6 scenes", "Ilse danced. / Chapter 1", "Not in the 6 scenes after that"])
    }

    @Test func aPlaceHasWhoeverWasThere() async throws {
        let reading = try await read([("One", ["Ilse waited in Larkhouse. Ilse laughed."]), ("Two", ["Tobin came back to Larkhouse. Tobin fell."])])
        #expect(try lines(card(id("Larkhouse", reading), reading)) == ["Ilse waited in Larkhouse. / Chapter 1 · Ilse", "Tobin came back to Larkhouse. / Chapter 2 · Tobin"])
    }
}
