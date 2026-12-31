import Foundation
@testable import IdeaReader
import LanguageModels
import PracticeIdeas
import Testing

/// Answers whatever the test says, and nothing else.
struct FakeModel: IdeaModel {
    var name = "fake"
    var problem: ModelProblem?
    var reply: @Sendable (IdeaQuestion) throws -> IdeaAnswer = { _ in IdeaAnswer() }
    func check(_ text: String) throws { if let problem { throw problem } }
    func answer(_ question: IdeaQuestion) async throws -> IdeaAnswer { try reply(question) }

    static func sorting(
        people: [IdeaAnswer.Thing] = [], more: [IdeaAnswer.Thing] = [], places: [IdeaAnswer.Thing] = [],
        events: [IdeaAnswer.Thing] = [], open: [IdeaAnswer.Thing] = [], runs: [[Int]] = [],
        kinds: [String: IdeaAnswer.Kind] = [:]
    ) -> FakeModel {
        FakeModel { question in
            switch question {
            case .people: IdeaAnswer(things: people)
            case .morePeople: IdeaAnswer(things: more)
            case .places: IdeaAnswer(things: places)
            case .kinds: IdeaAnswer(kinds: kinds)
            case .events: IdeaAnswer(things: events)
            case .open: IdeaAnswer(things: open)
            case .together: IdeaAnswer(runs: runs)
            }
        }
    }
}

/// Knows the language it is told, and as verbs only the words it is given. Every Mac gives the same result with it.
struct FakeWords: WordReader {
    var language: String? = "en"
    /// Nil stands for a Mac without word data.
    var verbs: Set<String>? = [
        "am", "asks", "buys", "comes", "doesn't", "drives", "ends", "enters", "finds", "fixes", "goes", "has", "is", "leaves", "opens", "rains", "rents", "répare",
        "runs", "steals", "walks", "wants", "wins", "burns", "speaks",
    ]
    func facts(about text: String) -> WordFacts {
        guard let verbs else { return WordFacts(language: language, verbs: nil) }
        var found: [Int] = []
        text.enumerateSubstrings(in: text.startIndex..<text.endIndex, options: .byWords) { word, range, _, _ in
            if let word, verbs.contains(word.lowercased().replacingOccurrences(of: "’", with: "'")) { found.append(range.lowerBound.utf16Offset(in: text)) }
        }
        return WordFacts(language: language, verbs: found)
    }
}

extension IdeaReader {
    static func fixed(_ model: (any IdeaModel)?, _ words: FakeWords = FakeWords()) -> IdeaReader { IdeaReader(model: model, words: words) }
}

extension IdeaReading {
    var peopleTitles: [String] { people.map(title) }
    var sceneTitles: [String] { scenes.map(title) }
    /// Every piece is on a card or left over.
    var isWhole: Bool {
        let placed = (people + places).flatMap(\.pieces) + scenes.flatMap(\.pieces)
        return Set(placed + leftOver) == Set(told.pieces.indices)
    }
}

struct IdeaTests {
    @Test func thePiecesAreTheWholeText() throws {
        let odd = ["", "   ", "One.", "…", "👩‍🚀 lands. Then she, um, 走る。Fin", "\n\nTwo\n\nthree four five.\n", String(repeating: "word ", count: 200)]
        for text in try PracticeIdea.all().map(\.text) + odd {
            let told = Told(text)
            #expect(told.pieces.map { String(text[$0]) }.joined() == text)
            #expect(told.passages(told.pieces.indices).joined() == text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    @Test func talkWithoutPunctuationIsStillCut() {
        let told = Told("so there is this baker and she never sleeps and one night the oven talks to her and she answers")
        #expect(told.pieces.count >= 2)
        #expect(told.pieces.indices.allSatisfy { told.said($0).split(separator: " ").count <= 18 })
    }

    @Test func nothingThatWasNotSaidGetsThrough() async {
        let text = "A baker finds a door in her oven. She goes in. I don't know what's there."
        let reading = await IdeaReader.fixed(FakeModel.sorting(
            people: [.init("baker", [1, 9]), .init("Eleanor", [1]), .init("the baker's husband", [2]), .init("", [1])],
            places: [.init("Paris", [1]), .init("oven", [0, -3])],
            events: [.init("The magical journey begins", [2]), .init("Another", [2]), .init("Nothing", [7])],
            open: [.init("I don't know what's there", [3]), .init("No idea who she is", [1])]
        )).read(text)
        #expect(reading.peopleTitles == ["baker"])
        #expect(reading.places.map(reading.title) == ["oven"])
        #expect(reading.sceneTitles == ["She goes in"])
        #expect(reading.scenes[0].hasOpeningWordsAsTitle)
        #expect(reading.gaps == [.init(piece: 2, kind: .open)])
        #expect(reading.dropped.count == 8)
        #expect(reading.isWhole)
    }

    @Test func titlesAreTheAuthorsWordsBetweenNaturalBreaks() async {
        /// The house is there because a telling with nobody and no place in it has no scenes.
        func title(_ said: String, _ written: String) async -> String? {
            await IdeaReader.fixed(FakeModel.sorting(people: [.init("old woman", [1])], places: [.init("house", [2])], events: [.init(written, [1])])).read(said + (said.hasSuffix(".") ? "" : ".") + " There is a house.")
                .sceneTitles.first
        }
        #expect(await title("Then she finds his dauhgter instead", "Finds his daughter") == "she finds his dauhgter instead")
        #expect(await title("Solène répare les montres", "Solene repare") == "Solène répare les montres")
        #expect(await title("So this old woman rents out umbrellas", "Old woman rents umbrellas") == "this old woman rents out umbrellas")
        // Never inside a contraction, after a title, or on a small word.
        #expect(await title("Her granddaughter Pim doesn't.", "Pim doesn") == "Her granddaughter Pim doesn't")
        #expect(await title("Mr Okafor has an empty carrier.", "Okafor has an empty carrier") == "Mr Okafor has an empty carrier")
        #expect(await title("Mr. Okafor has an empty carrier.", "Okafor has an empty carrier") == "Mr. Okafor has an empty carrier")
        #expect(await title("It ends in the lock museum in Harrow Lane where the real killer has to open a safe", "the lock museum in Harrow Lane where the")
            == "It ends in the lock museum in Harrow Lane…")
        // The ellipsis is the only thing that is added, and only where the sentence goes on.
        #expect(await title("He buys the seventeen slightly rusted copper kettles his mother always wanted", "A shopping trip") == "He buys the seventeen slightly rusted…")
        // Turned around or without its "never", a title would say something else.
        #expect(await title("Tom leaves Marta there", "Marta leaves Tom") == "Tom leaves Marta there")
        #expect(await title("She never opens the letter", "opens the letter") == "She never opens the letter")
    }

    @Test func nobodyIsNoPersonAndAMoodIsNoScene() async {
        let mood = await IdeaReader.fixed(FakeModel.sorting(
            people: [.init("nobody", [3]), .init("they", [3])],
            events: [.init("nobody saying what they mean", [3]), .init("I want it to feel like summer", [1])]
        )).read("I want it to feel like the last week of summer, everything a bit too bright, nobody saying what they mean.")
        #expect(mood.isOnlyWords)
        #expect(mood.leftOver == Array(mood.told.pieces.indices))

        let kid = FakeModel.sorting(people: [.init("kid", [1])])
        #expect(await IdeaReader.fixed(kid).read("Like Sundays when you were a kid.").people.isEmpty)
        #expect(await IdeaReader.fixed(kid).read("There's a kid who steals boats.").peopleTitles == ["kid"])

        // Nobody has a name or a description here, but something does happen.
        let she = await IdeaReader.fixed(FakeModel.sorting(people: [.init("she", [1])], events: [.init("the sea is gone", [1])])).read("She wakes up and the sea is gone.")
        #expect(she.people.isEmpty && she.scenes.count == 1 && !she.isOnlyWords)
    }

    @Test func aCardNeedsTwoAnswersThatAgree() async {
        let text = "Something about forgiveness. Quiet, short chapters. There's an old horse by a gate, and it rains."
        let words: [IdeaAnswer.Thing] = [.init("forgiveness", [1]), .init("Quiet", [2]), .init("old horse", [3]), .init("gate", [3])]
        let sorted = await IdeaReader.fixed(FakeModel.sorting(
            people: words + [.init("something", [1])], places: [.init("gate", [3]), .init("chapters", [2])],
            events: [.init("short chapters", [2]), .init("it rains", [4])],
            kinds: ["forgiveness": .neither, "Quiet": .neither, "old horse": .person, "gate": .place, "chapters": .person]
        )).read(text)
        #expect(sorted.peopleTitles == ["old horse"] && sorted.places.map(sorted.title) == ["gate"])
        // Nothing happens in "short chapters".
        #expect(sorted.sceneTitles == ["it rains"])
        #expect(sorted.isWhole && !sorted.isOnlyWords)

        // A word it says nothing about stays, and so does everything when the question fails.
        let unsure = await IdeaReader.fixed(FakeModel.sorting(people: words)).read(text)
        #expect(unsure.people.count == 4)
    }

    @Test func withoutWordDataNothingIsDropped() async {
        let text = "Lots of weather. There's a beekeeper."
        let model = FakeModel.sorting(people: [.init("beekeeper", [2])], events: [.init("Lots of weather", [1]), .init("There's a beekeeper", [2])])
        #expect(await IdeaReader.fixed(model).read(text).sceneTitles == ["There's a beekeeper"])
        // One scene too many can be seen and thrown away.
        for words in [FakeWords(verbs: nil), FakeWords(language: "fr", verbs: nil), FakeWords(language: nil, verbs: nil)] {
            #expect(await IdeaReader.fixed(model, words).read(text).scenes.count == 2)
        }
        // "Sie" is on no list here, so a telling without a name keeps its scenes in German, and wherever the language is not known.
        let sea = FakeModel.sorting(events: [.init("das Meer ist weg", [1])])
        #expect(await IdeaReader.fixed(sea, FakeWords(language: "de", verbs: nil)).read("Sie wacht auf und das Meer ist weg.").scenes.count == 1)
        #expect(await IdeaReader.fixed(sea, FakeWords(language: nil, verbs: nil)).read("Sie wacht auf und das Meer ist weg.").scenes.count == 1)
    }

    /// Runs on whatever Mac this is. With word data it finds the verbs, and without it says so.
    @Test(arguments: [("en", "Rain, mostly. The old man opens the door and leaves."), ("fr", "Beaucoup de silence. Le vieil homme ouvre la porte et regarde la mer.")])
    func thisMacFindsVerbsOrSaysThatItCannot(language: String, text: String) {
        let facts = MacWords().facts(about: text)
        print("Verbs on this Mac, \(language):", facts.verbs.map { "\($0.count) found" } ?? "no word data")
        #expect(facts.language == language)
        #expect(facts.verbs?.isEmpty != true)
        #expect(MacWords().facts(about: "123").verbs == nil)
    }

    @Test func aMoodStaysWords() async {
        let mood = await IdeaReader.fixed(FakeModel.sorting(
            people: [.init("forgiveness", [1])], places: [.init("letters", [4])],
            events: [.init("short chapters", [3]), .init("Maybe letters", [4])], kinds: ["forgiveness": .neither, "letters": .neither]
        )).read("Something about forgiveness. Quiet, funny in places, short chapters. Maybe letters.")
        #expect(mood.isOnlyWords && mood.leftOver.count == mood.told.pieces.count)
    }

    @Test func aDescriptionBesideItsNameIsOnePerson() async {
        func read(_ text: String, _ people: String...) async -> IdeaReading {
            await IdeaReader.fixed(FakeModel.sorting(people: people.map { .init($0, [1]) })).read(text)
        }
        #expect(await read("Her granddaughter Pim doesn't. Pim leaves.", "Pim", "Her granddaughter").peopleTitles == ["Pim"])
        #expect(await read("The father is called Bastian Orr.", "The father", "Bastian Orr", "Bastian").peopleTitles == ["Bastian Orr", "Bastian"])
        // A comma may also be a list, so it is asked.
        let boy = await read("There's a boy, Jory, who hangs around.", "a boy", "Jory")
        #expect(boy.peopleTitles == ["a boy", "Jory"] && boy.doubles.count == 1)
        let two = await read("His daughter Ann sings and his daughter Beth doesn't.", "his daughter", "Ann", "Beth")
        #expect(two.people.count == 3 && two.doubles.count == 2)
        #expect(await read("Two sisters, Imke and Dorrit, inherit a pool.", "sisters", "Imke", "Dorrit").doubles.isEmpty)
        #expect(await read("They all fear Mr. Pell. Then Pell dies.", "Pell").peopleTitles == ["Mr. Pell"])
    }

    @Test func howThePieceIsBuiltIsNoScene() async {
        let reading = await IdeaReader.fixed(FakeModel.sorting(
            people: [.init("Bettina", [2])], events: [.init("Two acts", [1]), .init("a waiting room", [2]), .init("the vet comes out", [4])]
        )).read("Two acts, one room, a waiting room at a vet's. Bettina has a parrot. In act two the vet comes out.")
        #expect(reading.sceneTitles == ["In act two the vet comes out"])
        #expect(reading.isWhole)
    }

    @Test func rightWordsWinOverAWrongNumber() async {
        let reading = await IdeaReader.fixed(FakeModel.sorting(people: [.init("Oren", [1])], events: [.init("drives up to the harbour", [1]), .init("drives a boat", [1])]))
            .read("Oren fixes church organs. Then he drives up to the harbour.")
        #expect(reading.scenes.map(\.pieces) == [[0], [1]])
        #expect(reading.sceneTitles == ["Oren fixes church organs", "he drives up to the harbour"])
    }

    @Test func whatIsOnNoCardIsLeftOver() async {
        let reading = await IdeaReader.fixed(FakeModel.sorting(people: [.init("Oren", [1])]))
            .read("Oren fixes organs. I love that smell. Anyway Oren drives north.")
        #expect(reading.leftOver.map(reading.told.said) == ["I love that smell."])
        #expect(reading.people[0].named == [0, 2])
    }

    @Test func aSceneMovesOnlyOnTheAuthorsWords() async {
        func read(_ text: String) async -> IdeaReading {
            await IdeaReader.fixed(FakeModel.sorting(events: [.init("wins the contest", [1]), .init("steals the soup", [2]), .init("burns the book", [3])])).read(text)
        }
        let moved = await read("It ends when she wins the contest. Before that she steals the soup. Later she burns the book.")
        #expect(moved.sceneTitles == ["Before that she steals the soup", "It ends when she wins the contest", "Later she burns the book"])
        guard case .said(let words) = moved.scenes[0].order else { Issue.record("Should give the words"); return }
        #expect(moved.told.said(words) == "Before that")
        // Whether this one goes on from the scene that jumped back is not said.
        #expect(moved.scenes[2].order == .unsure)

        let last = await read("It ends with how she wins the contest. She steals the soup. Then she burns the book.")
        #expect(last.sceneTitles == ["She steals the soup", "she burns the book", "It ends with how she wins the contest"])

        let hinted = await read("She wins the contest. The week before, she steals the soup. Then she burns the book.")
        #expect(hinted.sceneTitles == ["She wins the contest", "she steals the soup", "she burns the book"])
        #expect(hinted.scenes.map(\.order) == [.asTold, .unsure, .asTold])
        #expect(hinted.gaps.map(\.kind) == [.order])
    }

    @Test func oneNameTwiceBecomesAQuestion() async {
        let twice = await IdeaReader.fixed(FakeModel.sorting(people: [.init("Anna", [1]), .init("Anna", [2])]))
            .read("Anna runs the ferry. Another Anna never speaks.")
        #expect(twice.peopleTitles == ["Anna"])
        #expect(twice.gaps.map(\.kind) == [.oneOrTwo])
        let two = await IdeaReader.fixed(FakeModel.sorting(people: [.init("Anna Berg", [1]), .init("little Anna", [2])]))
            .read("Anna Berg runs the ferry. Then little Anna never speaks.")
        #expect(two.peopleTitles == ["Anna Berg", "little Anna"])
        #expect(two.doubles == [.init(one: .person(0), other: .person(1))])
    }

    @Test func manyEventsAreJoinedOnlyWhenToldTogether() async {
        let text = (1...16).map { "Oren opens door number \($0)." }.joined(separator: " ")
        let reading = await IdeaReader.fixed(FakeModel.sorting(people: [.init("Oren", [1])], events: (1...16).map { .init("opens door", [$0]) }, runs: [[1, 2, 9], [3, 4]])).read(text)
        // Nine was not told next to one and two, so it stays apart.
        #expect(reading.scenes.map(\.pieces.count) == [2, 2] + Array(repeating: 1, count: 12))
    }

    @Test(arguments: [ModelProblem.switchedOff, .downloading, .notThisMac, .unsupportedLanguage])
    func withoutAModelItSaysWhichAndKeepsTheText(problem: ModelProblem) async {
        let text = "Oren fixes organs. Pia sells them."
        let reading = await IdeaReader.fixed(FakeModel(problem: problem)).read(text)
        #expect(reading.unread == [.init(pieces: 0..<reading.told.pieces.count, problem: problem)])
        #expect(reading.told.text == text && reading.leftOver.count == reading.told.pieces.count)
        #expect(await IdeaReader.fixed(nil).read(text).unread.first?.problem == .noModel)
    }

    @Test func aLongTellingIsReadInPartsAndARefusedPartIsLeftOver() async {
        let text = (1...250).map { "On day \($0) Oren walks to town \($0)." }.joined(separator: " ") + " Then the forbidden thing."
        let reading = await IdeaReader.fixed(FakeModel { question in
            var answer = IdeaAnswer()
            guard case .people(let pieces) = question else { return answer }
            if pieces.count > 20 { throw ModelProblem.tooLong }
            if pieces.contains(where: { $0.contains("forbidden") }) { throw ModelProblem.refused }
            answer.things = [.init("Oren", [1])]
            return answer
        }).read(text)
        #expect(text.split(separator: " ").count > 1900 && reading.isLong)
        #expect(reading.peopleTitles == ["Oren"])
        #expect(reading.unread.map(\.problem) == [.refused])
        #expect(reading.isWhole && !reading.leftOver.isEmpty)
        #expect(reading.unread.flatMap { Array($0.pieces) }.contains(reading.told.pieces.count - 1))
    }

    @Test func tellingMoreAsksInsteadOfJoining() async {
        let known = [
            KnownCard(.person, "Mr. Quill", words: "An old swimming teacher, Mr. Quill."), KnownCard(.place, "Quill Lane", words: "In Quill Lane."),
        ]
        let reading = await IdeaReader.fixed(FakeModel.sorting(
            people: [.init("Quill", [1]), .init("old teacher", [2]), .init("Haddow", [3])]
        )).read("Quill taught them both. The old teacher dies in spring. Haddow measures things.", known: known)
        #expect(reading.peopleTitles == ["Quill", "old teacher", "Haddow"])
        #expect(reading.matches == [.init(new: .person(0), known: 0), .init(new: .person(1), known: 0)])
    }
}
