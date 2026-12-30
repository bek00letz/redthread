import Foundation
import IdeaReader
import PracticeIdeas
import Testing

/// Answers whatever the test says, and nothing else.
struct FakeModel: IdeaModel {
    var name = "fake"
    var problem: IdeaProblem?
    var reply: @Sendable (IdeaQuestion) throws -> IdeaAnswer = { _ in IdeaAnswer() }
    func check(_ text: String) throws { if let problem { throw problem } }
    func answer(_ question: IdeaQuestion) async throws -> IdeaAnswer { try reply(question) }

    static func sorting(
        people: [IdeaAnswer.Thing] = [], places: [IdeaAnswer.Thing] = [], scenes: [IdeaAnswer.Scene] = [], times: [IdeaAnswer.Time] = [],
        pairs: [IdeaAnswer.Pair] = []
    ) -> FakeModel {
        FakeModel { question in
            var answer = IdeaAnswer()
            switch question {
            case .peopleAndPlaces: (answer.people, answer.places) = (people, places)
            case .scenes: answer.scenes = scenes
            case .order: answer.times = times
            case .same: answer.pairs = pairs
            default: break
            }
            return answer
        }
    }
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
        #expect(told.pieces.indices.allSatisfy { told.said($0).split(separator: " ").count <= 14 })
    }

    @Test func nothingThatWasNotSaidGetsThrough() async {
        let text = "A baker finds a door in her oven. She goes in."
        let reading = await IdeaReader(model: FakeModel.sorting(
            people: [.init("baker", [1, 9]), .init("Eleanor", [1]), .init("the baker's husband", [2]), .init("", [1])],
            places: [.init("Paris", [1]), .init("oven", [0, -3])],
            scenes: [.init("The magical journey begins", [2]), .init("Another", [2]), .init("Nothing", [7])]
        )).read(text)
        #expect(reading.peopleTitles == ["baker"])
        #expect(reading.places.map(reading.title) == ["oven"])
        #expect(reading.sceneTitles == ["She goes in"])
        #expect(reading.scenes[0].hasOpeningWordsAsTitle)
        #expect(reading.dropped.count == 7)
        #expect(reading.isWhole)
    }

    @Test func titlesKeepTheAuthorsSpelling() async {
        let reading = await IdeaReader(model: FakeModel.sorting(
            people: [.init("Solene", [1]), .init("the daughter", [2])], scenes: [.init("Finds his daughter", [2])]
        )).read("Solène repairs watches. Then she finds his dauhgter instead.")
        #expect(reading.peopleTitles == ["Solène", "dauhgter"])
        #expect(reading.sceneTitles == ["finds his dauhgter"])
    }

    @Test func whatIsOnNoCardIsLeftOver() async {
        let reading = await IdeaReader(model: FakeModel.sorting(people: [.init("Oren", [1])]))
            .read("Oren fixes organs. I love that smell. Anyway, Oren drives north.")
        #expect(reading.leftOver.map(reading.told.said) == ["I love that smell."])
        #expect(reading.people[0].named.count == 2 || reading.people[0].named.count == 3)
        #expect(reading.isWhole)
    }

    @Test func aSceneMovesOnlyOnTheAuthorsWords() async {
        let text = "She wins the contest. Oh, and before that she steals the soup. Later she burns the book."
        let scenes: [IdeaAnswer.Scene] = [.init("wins the contest", [1]), .init("steals the soup", [2]), .init("burns the book", [3])]
        func order(_ times: [IdeaAnswer.Time]) async -> IdeaReading {
            await IdeaReader(model: FakeModel.sorting(scenes: scenes, times: times)).read(text)
        }
        let told = await order([.init(.first), .init(.before, "before that"), .init(.after, "Later")])
        #expect(told.sceneTitles == ["steals the soup", "wins the contest", "burns the book"])
        guard case .said(let clue) = told.scenes[0].order else { return #expect(Bool(false)) }
        #expect(told.told.said(clue) == "before that")

        let made = await order([.init(.after), .init(.before, "years earlier"), .init(.after)])
        #expect(made.sceneTitles == ["wins the contest", "steals the soup", "burns the book"])
        #expect(made.scenes.map(\.order) == [.asTold, .unsure, .asTold])
        #expect(made.gaps.contains { $0.kind == .order })
    }

    @Test func oneNameListedTwiceBecomesAQuestion() async {
        let reading = await IdeaReader(model: FakeModel.sorting(people: [.init("Anna", [1]), .init("Anna", [2])]))
            .read("Anna runs the ferry. Another Anna never speaks.")
        #expect(reading.peopleTitles == ["Anna"])
        #expect(reading.gaps.map(\.kind) == [.oneOrTwo])
    }

    @Test(arguments: [IdeaProblem.switchedOff, .downloading, .notThisMac, .unsupportedLanguage])
    func withoutAModelItSaysWhichAndKeepsTheText(problem: IdeaProblem) async {
        let text = "Oren fixes organs. Pia sells them."
        let reading = await IdeaReader(model: FakeModel(problem: problem)).read(text)
        #expect(reading.unread == [.init(pieces: 0..<reading.told.pieces.count, problem: problem)])
        #expect(reading.told.text == text && reading.leftOver.count == reading.told.pieces.count)
        #expect(await IdeaReader(model: nil).read(text).unread.first?.problem == .noModel)
    }

    @Test func aLongTellingIsReadInPartsAndARefusedPartIsLeftOver() async {
        let text = (1...250).map { "On day \($0) Oren walks to town \($0)." }.joined(separator: " ") + " Then the forbidden thing."
        let reading = await IdeaReader(model: FakeModel { question in
            var answer = IdeaAnswer()
            guard case .peopleAndPlaces(let pieces) = question else { return answer }
            if pieces.count > 20 { throw IdeaProblem.tooLong }
            if pieces.contains(where: { $0.contains("forbidden") }) { throw IdeaProblem.refused }
            answer.people = [.init("Oren", [1])]
            return answer
        }).read(text)
        #expect(text.split(separator: " ").count > 1900)
        #expect(reading.peopleTitles == ["Oren"])
        #expect(reading.unread.map(\.problem) == [.refused])
        #expect(reading.isWhole && !reading.leftOver.isEmpty)
        #expect(reading.unread.flatMap { Array($0.pieces) }.contains(reading.told.pieces.count - 1))
    }

    @Test func tellingMoreAsksInsteadOfJoining() async {
        let known = [KnownCard(.person, "Mr. Quill", words: "An old teacher, Mr. Quill."), KnownCard(.place, "Vessen", words: "A town called Vessen.")]
        let reading = await IdeaReader(model: FakeModel.sorting(
            people: [.init("Quill", [1]), .init("old teacher", [2]), .init("Haddow", [3])], pairs: [.init(2, 1), .init(3, 2), .init(9, 9)]
        )).read("Quill taught them both. The old teacher dies in spring. Haddow measures things.", known: known)
        #expect(reading.peopleTitles == ["Quill", "old teacher", "Haddow"])
        #expect(reading.matches == [
            .init(new: .person(0), known: 0, sharesWords: true), .init(new: .person(1), known: 0, sharesWords: false),
        ])
    }
}
