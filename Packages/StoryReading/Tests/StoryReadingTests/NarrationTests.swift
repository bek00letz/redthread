import PracticeBook
import ProjectModel
import StoryFacts
import StoryTime
import Testing
@testable import StoryReading

/// Who tells a book, where it is told by "I".
@MainActor @Suite(.serialized)
struct NarrationTests {
    let desk: Desk
    init() throws { desk = try Desk() }

    private static let rowing = "I took the oars. My hands were cold, and the rope cut me. I rowed until the bells, and nobody saw me."
    private static let waiting = "I waited on the quay. The lamp went out above me. I counted my steps back to the mill."
    private static let sheSaid = "Merrow sold the boat. Merrow counted the money twice. The rain went on. “I never liked it,” she said. “I told you.”"

    private func read(_ project: Project) async throws -> BookReading {
        let model = ReadingModel(names: Told(names: ["Ilse", "Tobin", "Merrow"].map { .init($0, .person) }), phrases: PracticeSorter(PracticeSuggester()))
        let reader = BookReader(try desk.open(project), model: model, conditions: Weather(), pace: .hurried)
        try await wait { reader.isAtRest }
        return try #require(reader.reading)
    }

    /// Who tells each part, such as "Ilse", or "1" for somebody without a name who begins in the first chapter.
    private func voices(_ reading: BookReading) -> [String] {
        reading.narration.parts.map { part in
            switch part.voice {
            case .told(.item(let id)): reading.entity(id)?.label ?? ""
            case .told(.narrator(let id)): "\(reading.project.outline.all.firstIndex(of: id)! + 1)"
            case .nobody: "-"
            case .unclear: "?"
            }
        }
    }

    private func tells(_ chapters: (title: String, scenes: [String])..., are expected: [String], _ comment: Comment? = nil, sourceLocation: SourceLocation = #_sourceLocation) async throws {
        // Another book each time. With the same identity it would still be open.
        let found = voices(try await read(PracticeBook.book(chapters, seed: .random(in: 0 ... .max))))
        #expect(found == expected, comment, sourceLocation: sourceLocation)
    }

    // MARK: One for the book

    @Test func oneForTheBookWhereverSheIsTheOneWhoTells() async throws {
        try await tells(("The oars", [Self.rowing]), ("The sale", [Self.sheSaid]), ("The quay", [Self.waiting]), ("Ilse’s coat", [Self.rowing]), are: ["1", "-", "1", "1"])
    }

    @Test func aFewWordsSayNothing() async throws {
        let long = String(repeating: "Merrow sold the boat and the rope and the lamp, and went home. ", count: 20)
        try await tells(("", ["I saw it."]), ("", [long + "I must go, she thought. I must."]), ("", [long]), are: ["?", "?", "-"])
    }

    /// Where all the others are told by "I", one in which the narrator only watches is too.
    @Test func whoeverOnlyWatchesStillTells() async throws {
        let watching = String(repeating: "The men carried the rope up to the mill and came back for the lamp, and then for the sail. ", count: 20) + Self.waiting
        try await tells(("", [watching]), ("", [Self.sheSaid]), ("", [Self.sheSaid]), are: ["?", "-", "-"])
        try await tells(("", [Self.rowing]), ("", [watching]), ("", [Self.waiting]), are: ["1", "1", "1"])
    }

    @Test(arguments: [
        "I am going, he said. I have my coat. I am not, she said. Give me the lamp. I want it, he said.",
        "He said, I am going to take my coat. She said, I am not. I will stay by my lamp.",
    ]) func speechWithoutMarksMayBeAnybody(_ text: String) async throws { try await tells(("", [text]), are: ["?"]) }

    @Test func whatIsSaidAloudTellsNothing() async throws {
        try await tells(("", ["“I took my oars,” said Ilse. “I lost my coat. I went home.”\n\n— I saw it, I did, and my sister with me."]), are: ["-"])
    }

    @Test func aLanguageWithoutWordsIsNotTold() async throws {
        #expect(voices(try await read(PracticeBook.book([("", [Self.rowing])], language: "fi"))).isEmpty)
    }

    // MARK: Several

    /// After the one who came between, it goes back to the first.
    @Test func aTitleSaysWhoGoesOn() async throws {
        try await tells(
            ("The oars", [Self.rowing]), ("Continued by the ferryman: The fog", [Self.waiting]), ("Continued by the Ferryman", [Self.rowing]), ("The quay", [Self.waiting]),
            are: ["1", "2", "2", "1"]
        )
    }

    @Test func whoeverResumesToldItBefore() async throws {
        try await tells(("The oars", [Self.rowing]), ("Continued by Ilse", [Self.waiting]), ("Resumed by Tobin: The fog", [Self.waiting]), ("", [Self.rowing + " “Tobin!”"]), are: ["Tobin", "2", "Tobin", "Tobin"])
    }

    /// Nobody else says the name, so it is in no record. Still it is one person.
    @Test func whoeverResumesNeedNoCard() async throws {
        try await tells(("The oars", [Self.rowing]), ("Continued by the ferryman", [Self.waiting]), ("Resumed by Tobin", [Self.waiting]), are: ["1", "2", "1"])
    }

    @Test func aNameForATitleIsWhoeverTellsUnlessItIsAboutThem() async throws {
        try await tells(("Ilse", [Self.rowing + " “Wait, Ilse!”"]), ("Tobin", [Self.waiting + " “Is that you, Tobin?”"]), ("Ilse", [Self.waiting]), are: ["Ilse", "Tobin", "Ilse"])
        try await tells(("The oars", [Self.rowing]), ("Merrow", [Self.waiting + " Nobody saw Merrow. Then Merrow took the lamp, and Merrow laughed."]), are: ["1", "1"])
    }

    @Test func aPartSaysItForItsChapters() async throws {
        var project = try PracticeBook.book([("Ilse", []), ("The oars", [Self.rowing + " “Wait, Ilse!”"]), ("The quay", [Self.waiting])])
        let all = project.outline.all
        for id in all.dropFirst().reversed() { try project.moveSection(id, to: .body, inside: all[0], at: 0) }
        #expect(voices(try await read(project)).filter { $0 != "-" } == ["Ilse", "Ilse"])
    }

    @Test func diariesAndLettersSayWhoseTheyAre() async throws {
        try await tells(
            ("One", ["ILSE’S DIARY\n\n\(Self.rowing)\n\nTobin’s Journal, continued\n\n\(Self.waiting)\n\nLetter, Ilse to Tobin\n\n\(Self.rowing)"]),
            ("Two", ["Letter from Tobin to Ilse\n\n\(Self.rowing)\n\nA Cutting from the Harbour Gazette\n\n\(Self.waiting)"]),
            are: ["Ilse", "Tobin", "Ilse", "Tobin", "?"]
        )
    }

    /// Where the letter ends isn't written down, so until the next scene nobody can say.
    @Test func aLetterInTheMiddleEndsWithItsScene() async throws {
        try await tells(("One", [Self.rowing + "\n\nLetter from Ilse to Tobin\n\n" + Self.waiting, Self.waiting]), are: ["1", "?", "1"])
        try await tells(("One", [Self.rowing + "\n\nTobin’s letter lay there.\n\n" + Self.waiting]), are: ["1"], "That is a sentence")
    }

    // MARK: With a name

    @Test(arguments: ["My name is Ilse.", "They call me Ilse.", "I, Ilse, tell it.", "I am called Ilse."])
    func theNarratorMaySayWhoTheyAre(_ words: String) async throws {
        try await tells(("", [Self.rowing]), ("", ["\(words) \(Self.waiting)"]), are: ["Ilse", "Ilse"])
    }

    @Test(arguments: ["“My name is Ilse,” she said.", "Is my name Ilse?", "If my name were Ilse, nobody would ask.", "They called me Ilse’s fool."])
    func thatIsNobodysName(_ words: String) async throws {
        try await tells(("", ["\(words) \(Self.waiting)"]), are: ["1"])
    }

    /// In some books nobody says it but in speech.
    @Test func whoeverAnswersToANameHasIt() async throws {
        let asked = "“Wait, Ilse!” Merrow called.\n\n“I have my coat,” I said.\n\n", again = "“Give me the lamp, Ilse,” said Merrow.\n\n“No,” I said. “Not yet.”\n\n"
        try await tells(("", [asked + Self.rowing]), ("", [again + Self.waiting]), ("", [Self.waiting]), are: ["Ilse", "Ilse", "Ilse"])
        try await tells(("", [asked + Self.rowing]), are: ["1"], "Once may be anybody")
        try await tells(("", [asked + again.replacing("Ilse", with: "Tobin") + Self.rowing]), are: ["1"])
        try await tells(("", [asked + again + "Ilse came in. Ilse laughed. " + Self.rowing]), are: ["1"], "That is somebody else")
        try await tells(("", ["“Wait, Ilse!” I called.\n\n“Why?” said Merrow.\n\n“Come here, Ilse,” I said.\n\n" + Self.rowing]), are: ["1"])
    }

    /// Somebody who tells of Ilse isn't Ilse, and whoever tells what follows may be them.
    @Test func whoeverIsSomebodyElseThereStandsApart() async throws {
        try await tells(
            ("", ["My name is Ilse. \(Self.rowing)"]), ("", [Self.waiting]), ("", ["Ilse came in. Ilse gave me the oars. \(Self.rowing)"]), ("", [Self.waiting]),
            are: ["Ilse", "Ilse", "3", "4"]
        )
    }

    @Test func twoNamesAreTwo() async throws {
        try await tells(("", ["My name is Ilse. \(Self.rowing)"]), ("", ["My name is Tobin. \(Self.rowing)"]), ("", [Self.waiting]), are: ["Ilse", "Tobin", "3"])
    }

    // MARK: In the scenes

    @Test func whoeverTellsIsThereAndIsNoName() async throws {
        let reading = try await read(PracticeBook.book([
            ("", [Self.rowing, "The lamp burned. Merrow slept. Nobody woke Merrow."]), ("", ["I saw it."]), ("", [Self.waiting]),
        ]))
        let scenes = reading.scenes(), first = reading.project.outline.all[0], who = Who.narrator(first)
        #expect(scenes.map { $0.who.contains(who) } == [true, false, false, true])
        #expect(scenes.map { $0.isWithout(who) } == [false, true, false, false], "Who says “I saw it” isn't clear")
        #expect(scenes[0].words[who]?.first?.quote.string == "I")
        #expect(reading.narration.tellers.map(\.sections) == [[first, reading.project.outline.all[2]]])
        #expect(!reading.record.entities.contains { entity in entity.isCalled("I") || entity.mentions.contains { $0.passage.quote.string == "I" } })
    }

    @Test func aNarratorWithANameIsOnePersonEverywhere() async throws {
        let reading = try await read(PracticeBook.book([("", ["My name is Ilse. \(Self.rowing)"]), ("", ["Nobody woke Ilse. The lamp fell on Ilse, and she slept."])]))
        let ilse = Who.item(try #require(reading.record.entities.first { $0.label == "Ilse" }).id)
        #expect(reading.scenes().map { $0.who.contains(ilse) } == [true, true])
    }

    /// Chapters apart, and still one person. Of an "I" that may be anybody, nothing is said.
    @Test func whatIsSaidOfTheNarratorIsSaidOfOne() async throws {
        let reading = try await read(PracticeBook.book([
            ("", ["I had green eyes. \(Self.rowing)"]), ("", [Self.sheSaid]), ("", ["I had a scar on my cheek. My brother Tobin slept. \(Self.waiting)"]),
            ("Continued by the ferryman", ["I had red hair. \(Self.rowing)"]),
        ])), all = reading.project.outline.all
        #expect(reading.facts.facts(about: .narrator(all[0])).filter { $0.kind == .looks }.map(\.words.quote.string) == ["green eyes", "a scar on my cheek"])
        #expect(reading.facts.facts(about: .narrator(all[3])).first?.words.quote.string == "red hair")
    }

    @Test func aBrotherOfTheNarratorIsTheirsOnBothCards() async throws {
        let named = try await read(PracticeBook.book([("", [Self.rowing]), ("", ["My name is Ilse. My brother Tobin slept. \(Self.waiting)"])]))
        #expect(named.ties.map { Set([$0.one, $0.two].compactMap { named.entity($0)?.label }) } == [["Ilse", "Tobin"]])
    }
}
