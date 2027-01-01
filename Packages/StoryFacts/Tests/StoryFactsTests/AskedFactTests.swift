@testable import AskingFacts
import Foundation
import LanguageModels
import PracticeFacts
import ProjectModel
import StoryMemory
import Testing
@testable import StoryFacts

/// What a model that reads whole chapters says about people and places, and what has to be true before it counts.
struct AskedFactTests {
    private static let story = """
        Mara opened the gate of the mill. Tom stood by the cart; somebody had broken his nose in two places. He looked at her.

        “You’re late,” said Mara.

        I never liked her, and my left ear was deaf. “Tom, wake up,” she told me. Behind us the mill lay grey under the rain.
        """

    private func read(_ desk: Desk, _ lines: [String], _ answers: [FactAnswer] = [], _ cache: SaidFactCache = SaidFactCache()) async throws -> FactReading {
        let model = QuotingModel(lines: lines), reader = FactReader(sorter: nil, facts: FactAsker(model))
        let first = await reader.read(desk.text.project, record: desk.record, saidFacts: cache)
        var cache = first.saidFacts
        for open in first.openFacts { cache.keep(try await reader.ask(open), about: open) }
        return await reader.read(desk.text.project, record: desk.record, answers: answers, saidFacts: cache)
    }

    /// A model that gives the lines whose words are in the passage.
    private struct QuotingModel: LanguageModel {
        var card = ModelCard(name: "practice", version: "1", holds: 100_000)
        var lines: [String]
        func problem(in language: LanguageTag?) -> ModelProblem? { nil }
        func answer(_ question: ModelQuestion) async throws -> String { (lines + ["none"]).joined(separator: "\n") }
    }

    private func about(_ name: String, _ desk: Desk, _ lines: [String]) async throws -> [String] { desk.about(name, try await read(desk, lines)) }

    @Test func whatAModelFindsIsLikelyAndNoMore() async throws {
        let desk = try await Desk(Self.story)
        let reading = try await read(desk, ["Tom | looks | had broken his nose in two places | ", "the mill | look | grey under the rain"])
        #expect(desk.about("Tom", reading) == ["looks: had broken his nose in two places"])
        #expect(desk.about("the mill", reading) == ["look: grey under the rain"])
        #expect(reading.facts.allSatisfy { $0.judgement == Judgement(.likely, [.modelSuggests]) && $0.saying == .told })
        #expect(reading.openFacts.isEmpty)
    }

    @Test(arguments: [
        // Nobody of that name, a kind that is none or a place's, a name alone.
        "Winnie | looks | had broken his nose", "Tom | mood | had broken his nose", "Tom | smell | had broken his nose", "Tom | looks | Tom",
        // Words that aren't there, and how people are tied, which is asked elsewhere.
        "Tom | looks | a broken jaw", "Tom | ties | had broken his nose",
        // Another shape.
        "Tom | looks", "Tom had a broken nose", "Tom | looks | had broken his nose | Tom | and more",
    ]) func whatDoesntHoldIsDropped(_ line: String) async throws {
        #expect(try await read(try await Desk(Self.story), [line]).facts.isEmpty)
    }

    /// "He" and "I" are somebody only where the book shows who.
    @Test func whoHeIsHasToBeShown() async throws {
        let desk = try await Desk(Self.story)
        #expect(try await about("Tom", desk, ["Tom | body | my left ear was deaf"]).isEmpty)
        #expect(try await about("Tom", desk, ["Tom | body | my left ear was deaf | she told me"]).isEmpty, "These words name nobody")
        #expect(try await about("Tom", desk, ["Tom | body | my left ear was deaf | Tom told me so"]).isEmpty, "These aren’t in the book")
        #expect(try await about("Tom", desk, ["Tom | body | my left ear was deaf | “Tom, wake up,” she told me"]) == ["body: my left ear was deaf"])
    }

    @Test(arguments: [
        ("Was Tom a baker?", "a baker"), ("Mara dreamed that Tom was a baker.", "a baker"), ("Perhaps Tom was a baker.", "a baker"),
        ("Tom was not a baker.", "a baker"), ("Tom never baked bread.", "baked bread"),
    ]) func whatIsNotSoIsNoFact(_ sentence: String, _ words: String) async throws {
        #expect(try await about("Tom", try await Desk("Mara looked at Tom. " + sentence), ["Tom | work | \(words)"]).isEmpty)
    }

    @Test func howItIsSaidComesFromTheBook() async throws {
        let desk = try await Desk("Mara slept. “Tom bakes bread,” said Mara. Tom had been the one who rang the bell.")
        let facts = try await read(desk, ["Tom | work | bakes bread", "Tom | work | the one who rang the bell"]).facts
        #expect(facts.map(\.saying) == [.said(by: .item(desk.id("Mara"))), .told] && facts.map(\.isEarlier) == [false, true])
    }

    // MARK: Beside the rules

    @Test func whatBothFoundIsOne() async throws {
        let desk = try await Desk("Mara had red hair and a limp."), plain = await desk.read()
        #expect(try await read(desk, ["Mara | looks | red hair", "Mara | looks | had red hair", "Mara | body | red hair"]).facts == plain.facts)
        // More words of another kind are something else.
        let more = try await about("Mara", try await Desk("Mara had red hair and the keys to every house."), ["Mara | belongings | red hair and the keys to every house"])
        #expect(more == ["looks: red hair", "belongings: red hair and the keys to every house"])
    }

    /// The rules ask whose it is, and the model knows. Where the rules know, the model is wrong.
    @Test func whoseItIsIsNoLongerAsked() async throws {
        let desk = try await Desk("Tom looked at Mara. Her hair was red."), plain = await desk.read(), line = "Mara | looks | hair was red | Tom looked at Mara"
        #expect(plain.facts.isEmpty && plain.questions.count == 1)
        let reading = try await read(desk, [line])
        #expect(reading.questions.isEmpty && desk.about("Mara", reading) == ["looks: hair was red"])
        #expect(reading.facts[0].judgement == Judgement(.likely, [.modelSuggests]))
        // The author said that it isn't hers.
        let words = plain.questions[0].words
        #expect(try await read(desk, [line], [.notAbout(words, desk.id("Mara"))]).facts.isEmpty)
        #expect(try await read(desk, [line], [.notAFact(words)]).facts.isEmpty)

        let sure = try await Desk("Tom looked at Mara. Mara had red hair.")
        #expect(try await about("Tom", sure, ["Tom | looks | red hair | Tom looked at Mara"]).isEmpty)
    }

    /// A stranger says his name only after he was described, so the rules can only think of whoever was named before. Whoever
    /// knows settles it: a model, with more or fewer words, or the author.
    @Test func whoeverKnowsSettlesIt() async throws {
        let desk = try await Desk("Tom looked at Ben. Somebody else came in. His hair was red and wet. “My name is Jorrit,” he said. “You’re late,” said Jorrit."), plain = await desk.read()
        let asked = try #require(plain.questions.first)
        #expect(plain.questions.count == 1 && !asked.candidates.contains(.item(desk.id("Jorrit"))))
        for words in ["hair was red", "red and wet", "His hair was red and wet"] {
            let reading = try await read(desk, ["Jorrit | looks | \(words) | My name is Jorrit"])
            #expect(reading.questions.isEmpty && desk.about("Jorrit", reading).count == 1 && ["Tom", "Ben"].allSatisfy { desk.about($0, reading).isEmpty }, "\(words)")
        }
        let told = try await read(desk, [], [.fact(asked.words, of: desk.id("Jorrit"), asked.kind)])
        #expect(told.questions.isEmpty && desk.about("Jorrit", told).count == 1)
        // That it isn't Jorrit's is still stronger than any model, and then it is asked as before.
        let denied = try await read(desk, ["Jorrit | looks | hair was red | My name is Jorrit"], [.notAbout(asked.words, desk.id("Jorrit"))])
        #expect(desk.about("Jorrit", denied).isEmpty && denied.questions.count == 1)
    }

    /// "I" without a name may be anybody, so whoever knows settles it, the author as well as a model. What is said of somebody else
    /// takes nothing from whoever tells it.
    @Test func whoeverTellsIsSomebody() async throws {
        let desk = try await Desk("“Tom, wake up,” said Mara to me. I had red hair."), plain = await desk.read(), line = "Tom | looks | red hair | “Tom, wake up,” said Mara to me"
        guard let mine = plain.facts.first, case .narrator? = mine.owner else { Issue.record("\(plain.facts)"); return }
        let reading = try await read(desk, [line]), told = try await read(desk, [], [.fact(mine.words, of: desk.id("Tom"), .looks)])
        for one in [reading, told] { #expect(one.facts.count == 1 && desk.about("Tom", one) == ["looks: red hair"]) }
        #expect(reading.facts[0].judgement == Judgement(.likely, [.modelSuggests]) && told.facts[0].judgement == .author)
        #expect(try await read(desk, [line], [.notAbout(mine.words, desk.id("Tom"))]).facts == plain.facts, "The author said that it isn’t his")
        #expect(try await read(desk, [line], [.notAFact(mine.words)]).facts.isEmpty)
    }

    /// Once the narrator has a name, their "I" is theirs like words with their name in them, and no model knows better.
    @Test func whoeverTellsAndHasANameIsSettled() async throws {
        let desk = try await Desk("“Tom, wake up,” said Mara to me. I had red hair."), chapter = desk.text.project.outline.all[0], words = desk.words("red hair")
        let model = QuotingModel(lines: ["Tom | looks | red hair | “Tom, wake up,” said Mara to me"]), reader = FactReader(sorter: nil, facts: FactAsker(model))
        let mara = [TellingAnswer(DecisionID(UUID()), at: [.section(chapter)], by: desk.id("Mara"))]
        var first = await reader.read(desk.text.project, record: desk.record, telling: mara)
        for open in first.openFacts { first.saidFacts.keep(try await reader.ask(open), about: open) }
        for answers in [[], [FactAnswer.fact(words, of: desk.id("Mara"), .looks)]] {
            let reading = await reader.read(desk.text.project, record: desk.record, answers: answers, telling: mara, saidFacts: first.saidFacts)
            #expect(desk.about("Mara", reading) == ["looks: red hair"] && desk.about("Tom", reading).isEmpty && reading.facts.count == 1)
        }
        // Without that answer it is open again, and the same words are his.
        #expect(desk.about("Tom", await reader.read(desk.text.project, record: desk.record, saidFacts: first.saidFacts)) == ["looks: red hair"])
    }

    @Test func twoThatDontFitAreAPairWhoeverFoundThem() async throws {
        let desk = try await Desk("Mara had green eyes.", "Mara looked at the sea, and brown eyes looked back from the glass.")
        let reading = try await read(desk, ["Mara | looks | brown eyes looked back"])
        #expect(reading.pairs.map { [$0.first.words.quote, $0.second.words.quote] } == [["green eyes", "brown eyes looked back"]])
    }

    /// What the author said about the words holds for every model.
    @Test func theAuthorsWordIsStronger() async throws {
        let desk = try await Desk(Self.story), line = "Tom | looks | had broken his nose in two places", tom = desk.id("Tom")
        let words = desk.words("broken his nose")
        #expect(try await read(desk, [line], [.notAFact(desk.words("had broken his nose in two places"))]).facts.isEmpty)
        let kept = try await read(desk, [line], [.fact(words, of: tom, .body)]).facts
        #expect(kept.map(\.kind) == [.body] && kept.map(\.judgement) == [.author] && kept[0].words == words)
    }

    // MARK: Asking and keeping

    @Test func aQuestionSaysWhoAndWhereAndWhatKinds() async throws {
        let desk = try await Desk(Self.story), asker = FactAsker(QuotingModel(lines: []))
        let open = try #require(await FactReader(sorter: nil, facts: asker).read(desk.text.project, record: desk.record).openFacts.first)
        #expect(Set(open.question.people) == [["Mara"], ["Tom"]] && open.question.places == [["the mill"]])
        let asked = try #require(asker.questions(for: open.question).first)
        for row in KindRow.standard { #expect(asked.instructions.contains("\n\(row.kind.name): \(row.means)\n") == (row.kind != .ties)) }
        // Another kind is another question, and old answers aren't taken for it.
        #expect(FactAsker(QuotingModel(lines: []), kinds: KindRow.standard + [KindRow("fears", .person, "what they are afraid of")]).fingerprint != asker.fingerprint)
    }

    /// Nobody is asked about a chapter in which nobody and nothing has a name.
    @Test func aChapterWithoutNamesIsNotSent() async throws {
        let desk = try await Desk("Mara slept.", "It rained for a week."), asker = FactAsker(QuotingModel(lines: []))
        #expect(await FactReader(sorter: nil, facts: asker).read(desk.text.project, record: desk.record).openFacts.count == 1)
    }

    /// A change asks about its chapter again, and until then the old answer stands wherever its words are.
    @Test func anAnswerStaysUntilThereIsANewer() async throws {
        var desk = try await Desk(Self.story, "Tom slept."), line = "Tom | looks | had broken his nose in two places"
        let cache = try await read(desk, [line]).saidFacts
        try await desk.edit("Mara opened", "At noon Mara opened")
        let reader = FactReader(sorter: nil, facts: FactAsker(QuotingModel(lines: [])))
        let next = await reader.read(desk.text.project, record: desk.record, saidFacts: cache)
        #expect(next.openFacts.count == 1 && desk.about("Tom", next).count == 1)
        line = "Tom | looks | nose in two places"
        #expect(desk.about("Tom", try await read(desk, [line], [], next.saidFacts)) == ["looks: nose in two places"])
        // Without the words there is no fact.
        try await desk.edit("nose", "jaw")
        #expect(desk.about("Tom", await reader.read(desk.text.project, record: desk.record, saidFacts: cache)).isEmpty)
    }

    @Test func whatIsKeptHoldsNoSentence() async throws {
        let desk = try await Desk(Self.story)
        let kept = String(decoding: try JSONEncoder().encode(try await read(desk, ["Tom | looks | had broken his nose in two places"]).saidFacts), as: UTF8.self)
        #expect(kept.contains("Tom") && !kept.contains("nose") && !kept.contains("broken"))
    }

    @Test func anAnswerInAnotherShapeIsAProblem() throws {
        #expect(throws: ModelProblem.refused) { try FactAsker.facts(in: "I’m sorry, but I can’t help with this.") }
        #expect(throws: ModelProblem.unreadable) { try FactAsker.facts(in: "Tom is a tall man with a beard.") }
        #expect(try FactAsker.facts(in: "None.").isEmpty)
        #expect(try FactAsker.facts(in: "- Tom | looks | a tall man | \n* Mara | body | limped | said Mara") == [
            SaidFact("Tom", "looks", quote: "a tall man"), SaidFact("Mara", "body", quote: "limped", shownBy: "said Mara"),
        ])
    }

    @Test func anEndlessAnswerHoldsNothingUp() async throws {
        let desk = try await Desk(Self.story)
        let open = try #require(await FactReader(sorter: nil, facts: FactAsker(QuotingModel(lines: []))).read(desk.text.project, record: desk.record).openFacts.first)
        let said = try FactAsker.facts(in: (0..<20_000).map { "Tom | looks | had broken his nose \($0) | Tom stood" }.joined(separator: "\n"))
        var cache = SaidFactCache()
        #expect(ContinuousClock().measure { cache.keep(said, about: open) } < .seconds(2))
    }
}
