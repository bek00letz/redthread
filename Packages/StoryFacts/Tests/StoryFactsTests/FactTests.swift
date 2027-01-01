import Foundation
import LanguageModels
import PracticeFacts
import ProjectModel
import StoryFacts
import StoryMemory
import StoryTime
import Synchronization
import Testing

/// Answers every phrase with the same word and counts how often it was asked.
final class Fake: PhraseSorter {
    let answer: String?
    let phrases = Mutex<[String]>([])
    let fingerprint = "fake"
    init(_ answer: String?) { self.answer = answer }
    func sort(_ question: PhraseQuestion) async throws -> String {
        phrases.withLock { $0.append(question.phrase) }
        guard let answer else { throw ModelProblem.failed }
        return answer
    }
}

/// A short invented text, what the memory knows about it, and shorthand for looking at a reading.
struct Desk {
    var text: PracticeText
    var record: StoryRecord

    init(_ chapters: String..., language: LanguageTag = "en", kinds: [BlockKind] = []) async throws {
        text = PracticeText(chapters: chapters, language: language)
        text.names = [("Mara", .person, ["Mara"]), ("Tom", .person, ["Tom"]), ("mill", .place, ["the mill"]), ("cellar", .place, ["the cellar"])]
        if !kinds.isEmpty {
            try Self.change(&text) { index, block in TextBlock(id: block.id, kind: kinds[index], text: ExactString(block.plainText)) }
        }
        record = await text.record()
    }

    /// Replaces words in the text, with every paragraph keeping its identity, and reads the names again.
    mutating func edit(_ old: String, _ new: String) async throws {
        try Self.change(&text) { _, block in TextBlock(id: block.id, kind: block.kind, text: ExactString(block.plainText.replacing(old, with: new))) }
        record = await text.record()
    }

    private static func change(_ text: inout PracticeText, _ each: (Int, TextBlock) -> TextBlock) throws {
        for id in text.project.outline.all {
            let section = text.project.sections[id]!
            try text.project.setSection(ProjectSection(header: section.header, opening: section.opening.enumerated().map { each($0.offset, $0.element) }))
        }
    }

    func read(_ sorter: (any PhraseSorter)? = nil, _ answers: [FactAnswer] = [], cache: FactCache = FactCache()) async -> FactReading {
        await FactReader(sorter: sorter).read(text.project, record: record, timeline: Timeline(TimeReader().read(text.project, record: record)), answers: answers, cache: cache)
    }

    func id(_ name: String) -> ItemID { record.entities.first { $0.names.contains { $0.text == name } }!.id }
    func about(_ name: String, _ reading: FactReading) -> [String] { reading.facts(about: .item(id(name))).map { "\($0.kind): \($0.words.quote)" } }
    func words(_ words: String) -> Passage { text.passage(words)! }
}

/// Names Corrin and can't say whether that is somebody or somewhere.
struct Unsure: NameSuggester {
    let fingerprint = "unsure"
    var kind: FoundKind
    func suggest(_ request: SuggestionRequest) async throws -> Suggestion {
        Suggestion(names: [.init("Corrin", as: kind), .init("Mara", .person)].filter { request.passage.contains($0.written) })
    }
}

struct FactTests {
    // MARK: Without knowing what a name names

    /// Every fact is about a person or about a place, so there is none about something that may be either.
    @Test func aNameOfUnknownKindHasNoFactsAndMayBeWhoIsMeant() async throws {
        let text = "They spoke of Corrin. Corrin had red hair. Corrin was a baker.", other = "Mara looked at Corrin. She had green eyes."
        var desk = try await Desk(text, other)
        func facts(_ kind: FoundKind) async -> FactReading {
            desk.record = await MemoryReader(suggester: Unsure(kind: kind)).read(desk.text.project).record
            return await desk.read()
        }
        let known = await facts(.known(.person))
        #expect(!desk.about("Corrin", known).isEmpty)
        let unknown = await facts(.unknown), corrin = desk.id("Corrin")
        #expect(desk.record.entity(corrin)?.mentions.count == 4)
        #expect(!(unknown.facts + unknown.questions).contains { $0.candidates.contains(.item(corrin)) })
        // "She" may be Corrin, so nobody says it is Mara.
        #expect(desk.about("Mara", unknown).isEmpty)
    }

    // MARK: Without a model, or with one that fails

    @Test func withoutAModelItSaysWhatItCouldNotRead() async throws {
        let desk = try await Desk("Mara had green eyes. Tom had a plan.")
        let reading = await desk.read()
        #expect(desk.about("Mara", reading) == ["looks: green eyes"])
        #expect(desk.about("Tom", reading).isEmpty)
        #expect(reading.report.unsorted.map(\.quote.string) == ["a plan"])
        #expect(reading.report.problems == [.unavailable] && !reading.report.isComplete)
    }

    /// What is missing says nothing about anybody. The passages around it still read as the text does.
    @Test func aHoleIsNoFact() async throws {
        let desk = try await Desk("Mara had green eyes [Tom had blue eyes]. Tom [had red hair] left.")
        let reading = await desk.read()
        #expect(desk.about("Mara", reading) == ["looks: green eyes"] && desk.about("Tom", reading).isEmpty)
        #expect(reading.facts(about: .item(desk.id("Mara"))).allSatisfy { desk.text.project.stillReads($0.words) })
    }

    @Test func aHoleWithinAFactIsNotPartOfIt() async throws {
        let desk = try await Desk("Mara had [green or grey] eyes. Mara had red hair.")
        let reading = await desk.read()
        #expect(desk.about("Mara", reading).contains("looks: red hair"))
        #expect((reading.facts + reading.questions).allSatisfy { !$0.words.quote.string.contains("green") })
    }

    @Test func aFailingModelIsLeftAlone() async throws {
        let desk = try await Desk("Mara had a plan. Mara had a boat. Mara had a debt. Mara had a secret. Mara had a kite.")
        let fake = Fake(nil), reading = await desk.read(fake)
        #expect(fake.phrases.withLock(\.count) == 3)
        #expect(reading.report.unsorted.count == 5 && reading.report.problems == [.failed, .notAsked])
    }

    /// A model that hangs, and never looks at being cancelled, doesn't hold up the reading.
    @Test(.timeLimit(.minutes(5))) func aModelThatNeverAnswersIsLeftAlone() async throws {
        final class Hanging: PhraseSorter {
            let fingerprint = "hanging"
            let waiting = Mutex<[CheckedContinuation<Void, Never>]>([])
            func sort(_ question: PhraseQuestion) async throws -> String {
                await withCheckedContinuation { continuation in waiting.withLock { $0.append(continuation) } }
                return "work"
            }
        }
        let desk = try await Desk("Mara had a plan. Tom had green eyes."), sorter = Hanging()
        let reading = await FactReader(sorter: sorter, timePerPhrase: .milliseconds(50)).read(desk.text.project, record: desk.record)
        // It is back, and the model has still not answered.
        let waiting = sorter.waiting.withLock { $0 }
        #expect(waiting.count == 1)
        for one in waiting { one.resume() }
        #expect(reading.report.problems == [.tooSlow] && reading.report.unsorted.count == 1 && desk.about("Tom", reading) == ["looks: green eyes"])
    }

    @Test func anAnswerThatFitsNoKindIsNoFact() async throws {
        let desk = try await Desk("Mara had a plan.")
        for answer in ["moment", "I'm sorry, I can't help with that.", "", "sound"] {
            let reading = await desk.read(Fake(answer))
            #expect(desk.about("Mara", reading).isEmpty && reading.report.isComplete)
        }
    }

    // MARK: Reading again

    @Test func onlyNewPhrasesAreAskedAbout() async throws {
        var desk = try await Desk("Mara had a boat.", "Tom had a kite.")
        let first = await desk.read(Fake("belongings"))
        #expect(first.report.asked == 2)
        try await desk.edit("a kite", "a drum")
        let fake = Fake("belongings"), again = await desk.read(fake, cache: first.cache), fresh = await desk.read(Fake("belongings"))
        #expect(fake.phrases.withLock { $0 } == ["had a drum"])
        #expect(again.facts == fresh.facts && again.report.reused == 1)
        // What was asked before is still known when the model is away.
        #expect(await desk.read(cache: again.cache).facts == fresh.facts)
    }

    /// Paragraphs are changed, emptied and put elsewhere at random, and each reading starts from the one before.
    @Test func readingAgainIsLikeReadingForTheFirstTime() async throws {
        var text = try PracticeText.story("first-story"), dice = Dice(seed: 11), last: FactReading?
        let reader = FactReader(sorter: nil)
        for _ in 0..<25 {
            let record = await text.record()
            let again = await reader.read(text.project, record: record, previous: last), fresh = await reader.read(text.project, record: record)
            #expect(again.facts == fresh.facts && again.questions == fresh.questions && again.pairs == fresh.pairs)
            last = again
            let section = text.project.sections[text.project.outline.all.randomElement(using: &dice)!]!
            var blocks = section.opening
            let index = blocks.indices.randomElement(using: &dice)!, block = blocks[index]
            switch Int.random(in: 0..<4, using: &dice) {
            case 0: blocks[index] = TextBlock(id: block.id, kind: block.kind, text: "Runa had a scar. She was tall.")
            case 1: blocks[index] = TextBlock(id: block.id, kind: block.kind, text: ExactString(block.plainText.replacing("She", with: "He")))
            case 2: blocks[index] = TextBlock(id: block.id, kind: block.kind, text: "")
            default: blocks.shuffle(using: &dice)
            }
            try text.project.setSection(ProjectSection(header: section.header, opening: blocks))
        }
    }

    // MARK: The author's answers

    @Test func answersWinAndSurviveEdits() async throws {
        var desk = try await Desk("Mara and Tom sat down. Her green eyes were tired. Tom kept bees. Mara had a scar.")
        let answers: [FactAnswer] = [
            .fact(desk.words("green eyes"), of: desk.id("Mara"), .looks), .fact(desk.words("kept bees"), of: desk.id("Tom"), .work),
            .notAFact(desk.words("a scar")),
        ]
        for _ in 0..<2 {
            let reading = await desk.read(nil, answers)
            #expect(desk.about("Mara", reading) == ["looks: green eyes"] && desk.about("Tom", reading) == ["work: kept bees"])
            #expect(reading.facts.allSatisfy { $0.judgement == .author } && reading.questions.isEmpty)
            #expect(reading.report.unplacedAnswers.isEmpty)
            // The answers hold where the words now stand.
            try await desk.edit("Mara and Tom sat down.", "Late that day, Mara and Tom sat down.")
        }
        try await desk.edit("kept bees", "sold honey")
        let reading = await desk.read(nil, answers)
        #expect(reading.report.unplacedAnswers == [answers[1]])
        #expect(desk.about("Tom", reading).isEmpty)
    }

    @Test func aFactCanBeTakenAwayFromSomebody() async throws {
        let desk = try await Desk("Mara had green eyes.")
        let reading = await desk.read(nil, [.notAbout(desk.words("green eyes"), desk.id("Mara"))])
        #expect(reading.facts.isEmpty && reading.questions.isEmpty)
    }

    @Test func bothMayBeRight() async throws {
        let desk = try await Desk("The day began. Mara had green eyes.", "It rained. Mara had brown eyes.")
        let reading = await desk.read()
        let pair = try #require(reading.pairs.first)
        #expect(reading.pairs.count == 1 && pair.first.words.quote == "green eyes" && pair.second.sentence.quote == "Mara had brown eyes.")
        #expect(await desk.read(nil, [.bothRight(desk.words("brown eyes"), desk.words("green eyes"))]).pairs.isEmpty)
        // One of the two is not hers after all.
        #expect(await desk.read(nil, [.notAbout(desk.words("brown eyes"), desk.id("Mara"))]).pairs.isEmpty)
    }

    @Test(arguments: [
        "Mara had green eyes in the lamplight.", "Mara's eyes were green with envy.", "Mara had one green eye.", "Mara wore green lenses over her green eyes.",
        "“Mara has green eyes,” said Tom.", "Mara dreamed that she had green eyes.", "Mara had had green eyes once.", "Mara had hazel eyes.",
    ])
    func whatHasAnExplanationIsNoPair(_ sentence: String) async throws {
        let desk = try await Desk("It rained. " + sentence, "It rained. Mara had brown eyes.")
        let reading = await desk.read()
        #expect(reading.pairs.isEmpty && desk.about("Mara", reading).contains("looks: brown eyes"))
    }

    // MARK: Who says it, and when

    @Test func aLetterIsWhatItsWriterSays() async throws {
        let desk = try await Desk("> I have green eyes. Mara", "> I have green eyes.")
        let reading = await desk.read()
        #expect(reading.facts.map(\.saying) == [.said(by: .item(desk.id("Mara")))])
        #expect(desk.about("Mara", reading) == ["looks: green eyes"])
    }

    @Test func aScriptSaysWhoSpeaks() async throws {
        let desk = try await Desk("Mara\n\nI have green eyes.\n\nTom had brown eyes.", kinds: [.cue, .dialogue, .paragraph])
        let reading = await desk.read()
        #expect(reading.facts(about: .item(desk.id("Mara"))).map(\.saying) == [.said(by: .item(desk.id("Mara")))])
        #expect(reading.facts(about: .item(desk.id("Tom"))).map(\.saying) == [.told])
    }

    @Test func whoeverTellsTheStoryHasACardToo() async throws {
        let desk = try await Desk("I had green eyes.")
        let reading = await desk.read()
        #expect(reading.facts.map(\.owner) == [.narrator(desk.text.project.outline.all.first!)])
    }

    @Test func aFactKnowsItsPointInTheStory() async throws {
        let desk = try await Desk("Mara had green eyes. In May 1901 the river froze. Mara had red hair.")
        let reading = await desk.read(), facts = reading.facts(about: .item(desk.id("Mara")))
        #expect(facts.count == 2 && facts[0].when == nil && facts[1].when != nil)
    }

    static let sayings: [(String, [String])] = [
        ("Tom danced every night when he thought the house was empty.", ["habits: danced every night"]),
        ("Tom did not always lock the door.", []),
        ("Mara was tall and thin, with brown eyes.", ["looks: tall and thin", "looks: brown eyes"]),
        ("Mara was steep.", []),
        // What is her daughter's isn't hers.
        ("Mara combed her daughter's black hair.", ["ties: her daughter"]),
        ("Mara combed her daughters' black hair.", ["ties: her daughters"]),
        ("Mara combed the red hair of her daughter.", ["ties: her daughter"]),
        ("Mara combed her brother's wife's red hair.", ["ties: her brother"]),
        ("Mara laughed at her brother's limp.", ["ties: her brother"]),
        ("Mara took her friend's red coat.", []),
        ("Mara carried her friend's red coat.", []),
        ("Mara saw a scar on her daughter's left cheek.", ["ties: her daughter"]),
        ("Mara's sister's eyes were green.", ["ties: Mara's sister"]),
        ("Mara had none of her mother's red hair.", ["ties: her mother"]),
        ("Mara had nothing of her mother's red hair.", ["ties: her mother"]),
        ("Mara never had her mother's red hair.", ["ties: her mother"]),
        ("Mara did not have her mother's red hair.", ["ties: her mother"]),
        ("Mara had no red hair.", []),
        ("Mara had her daughter's red hair cut.", ["ties: her daughter"]),
        ("Mara had her mother's red coat.", ["ties: her mother"]),
        ("The cellar's keeper's lamp was bright.", []),
        // Who he is to somebody belongs to his name, and what follows is his. Only where the two of them do something.
        ("Mara's brother Tom was a baker.", ["ties: Mara's brother Tom", "ties: Mara's brother Tom", "work: a baker"]),
        ("Mara laughed, and her older brother Tom had red hair.", ["ties: her older brother Tom", "ties: her older brother Tom", "looks: red hair"]),
        ("Mara wrote to her brother Tom and had red hair.", ["ties: her brother Tom", "ties: her brother Tom", "looks: red hair"]),
        // What she has from her mother is.
        ("Mara had her mother's green eyes.", ["looks: her mother's green eyes", "ties: her mother"]),
        ("Mara had her mother's limp.", ["body: her mother's limp", "ties: her mother"]),
        ("Mara combed her black hair.", ["looks: black hair"]),
        ("The lamp in the cellar was bright.", ["light: The lamp in the cellar was bright"]),
        ("Mara, a child in her arms, crossed the yard.", []),
        ("Mara, a tall nurse behind the chair, looked up.", []),
        ("Mara, a small smile on her lips, looked up.", []),
        ("Mara, a doctor, and Tom came in.", []),
        ("Mara, once a doctor, looked up.", []),
        ("Mara, a baker from the north, looked up.", ["work: a baker from the north"]),
        ("Plain and simple, Tom was wrong.", []),
        ("With wide shoulders blocking the door, Tom waited.", []),
        ("Tom never became a doctor.", []),
        ("Tom became silent.", []),
        ("Mara and Tom were cousins in all but name.", []),
        ("The children of Mara and Tom were cousins.", []),
        ("All the children but Tom had red hair.", []),
        ("Every room but the cellar smelled of soap.", []),
        ("Mara was short, but Tom was tall.", ["looks: short", "looks: tall"]),
        ("Tom shaved off his beard.", []),
        ("There was a man in the cellar.", []),
        ("In the cellar there was a man.", []),
        ("There were two windows in the cellar.", ["look: two windows"]),
        // Several words before the thing, with commas between them.
        ("Mara's narrow, freckled, slightly crooked face turned to the door.", ["looks: narrow, freckled, slightly crooked face"]),
        ("Mara had a narrow, freckled, slightly crooked face.", ["looks: a narrow, freckled, slightly crooked face"]),
        ("Tom took Mara's, broad hands and all.", []),
        ("Mara's brother, tall, freckled face and all, came in.", ["ties: Mara's brother"]),
        // What a sentence ends with is about the only one in it.
        ("Tom stood there for a while; a short, broad man, built like a barrel.", ["looks: a short, broad man, built like a barrel"]),
        ("Tom waited by the door, a tall man.", ["looks: a tall man"]),
        ("Mara waited by the door - a tall woman.", ["looks: a tall woman"]),
        ("Mara sat very still — a thin, pale woman, wrapped in a blanket.", ["looks: a thin, pale woman"]),
        ("Tom put on his coat. Tom took off his hat. Tom stood by the door, a tall woman.", []),
        ("Tom stood by the door, a tall man beside him.", []),
        ("Tom stood by the door; a tall man came in.", []),
        ("Tom stood by the door; a tall man, tired and wet, came in.", []),
        ("Tom waited for the ferryman, a tall man.", []),
        ("Tom saw him at once, a tall man.", []),
        ("Tom stood beside Mara, a tall child.", []),
        ("Tom stood there, a man.", []),
    ]

    /// Causes behind wrong or missed facts, and what only looks like the ones that are read.
    @Test(arguments: sayings)
    func aSentenceSaysNoMoreThanItDoes(_ sentence: String, _ expected: [String]) async throws {
        let desk = try await Desk("It rained. " + sentence), reading = await desk.read()
        #expect(reading.facts.map { "\($0.kind): \($0.words.quote)" } == expected)
        #expect(reading.facts.allSatisfy { $0.saying == .told })
    }

    @Test(arguments: ["Tom was a thief, or so they said.", "According to Mara, Tom was a thief.", "Mara always said that Tom was a thief."])
    func aClaimIsNeverPlain(_ sentence: String) async throws {
        let desk = try await Desk("It rained. " + sentence), reading = await desk.read()
        #expect(desk.about("Tom", reading) == ["work: a thief"])
        #expect(reading.facts.count == 1 && reading.facts[0].saying != .told)
    }

    @Test func whoALetterIsForIsNotItsHe() async throws {
        let desk = try await Desk("Mara sat. She read it again, and she sighed. Mara sighed, and she rose.", "> Dear Mara, I hear he has a wife in the city.\n\n> Tom")
        #expect(await desk.read().facts.filter { $0.owner == .item(desk.id("Mara")) }.isEmpty)
    }

    // MARK: Places

    @Test func aPlaceSaysWhatWasNotFound() async throws {
        let desk = try await Desk("Mara went into the cellar. The cellar smelled of apples.", "Tom stood in the mill. The mill was red.")
        let reading = await desk.read()
        #expect(reading.notFound(about: desk.id("the cellar")) == [.look, .light, .sound])
        #expect(reading.notFound(about: desk.id("the mill")) == [.light, .sound, .smell])
    }

    @Test("The book spends time in a place when the story tells that somebody is there", arguments: [
        ("Mara waited in the mill.", true), ("She sat at the mill until dark.", true), ("Tom went back to the mill.", true),
        ("They reached the mill at noon.", true), ("Mara took the lamp and walked into the mill.", true), ("Mara left the mill.", true),
        ("The mill was dark. Mara slept.", false), ("“I was in the mill,” said Mara.", false), ("Mara had an aunt in the mill.", false),
        ("Tom was a baker in the mill.", false), ("Tom lived in the mill.", false), ("Mara read about the fire in the mill.", false),
        ("Mara wrote to the mill.", false), ("She slept while the wheel in the mill turned.", false), ("She did not go to the mill.", false),
        ("If Tom went to the mill, he would see.", false), ("Mara looked at the mill.", false), ("Did Mara go to the mill?", false),
        ("Mara came from the mill.", false), ("Snow fell in the mill.", false),
    ])
    func somebodyIsThere(_ text: String, _ isThere: Bool) async throws {
        let desk = try await Desk("Mara and Tom knew the mill. " + text)
        #expect(await desk.read().isSomebodyThere(desk.id("the mill")) == isThere)
    }

    @Test func aSceneHeadingSaysWhereItIs() async throws {
        let desk = try await Desk("INT. the mill - NIGHT\nMara sleeps.", kinds: [.sceneHeading, .action])
        #expect(await desk.read().isSomebodyThere(desk.id("the mill")))
    }

    // MARK: What else speaks of it

    @Test func everyPassageAboutAFactIsListed() async throws {
        let desk = try await Desk(
            "It was late. Mara had green eyes.", "Tom laughed. “Mara has eyes like a cat,” he said.", "Tom had tired eyes.",
            "It rained. Mara was a green-eyed woman."
        )
        let reading = await desk.read(), fact = try #require(reading.facts(about: .item(desk.id("Mara"))).first)
        #expect(reading.echoes(of: fact).map(\.sentence.quote.string) == [
            "Mara had green eyes.", "“Mara has eyes like a cat,” he said.", "Mara was a green-eyed woman.",
        ])
    }

    // MARK: What it doesn't know

    @Test func aLanguageWithoutATableIsReported() async throws {
        let desk = try await Desk("Mara hatte grüne Augen.", language: "de")
        let reading = await desk.read()
        #expect(reading.facts.isEmpty && reading.questions.isEmpty)
        #expect(reading.report.unknownLanguages == ["de"] && !reading.report.isComplete)
    }

    /// A novel in the public domain, with its people named by hand. It contradicts itself nowhere the reading looks.
    @Test func aWholeNovelRaisesNoFalseAlarm() async throws {
        let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../../Engine/Fixtures/pride-and-prejudice.txt")
        let book = try String(contentsOf: file, encoding: .utf8)
        var text = PracticeText(chapters: ("\n" + book).components(separatedBy: "\n# ").dropFirst().map {
            $0.drop { $0 != "\n" }.trimmingCharacters(in: .newlines)
        })
        let there = ["Netherfield", "Longbourn", "Rosings", "Hunsford", "Meryton"], spokenOf = ["Brighton", "Newcastle", "Derbyshire", "Scarborough", "Ramsgate"]
        text.names = [
            ["Elizabeth Bennet", "Elizabeth", "Lizzy"], ["Mr. Darcy", "Darcy"], ["Jane"], ["Mr. Bingley", "Bingley"], ["Mr. Collins"], ["Mrs. Bennet"],
            ["Mr. Bennet"], ["Lydia"], ["Mr. Wickham", "Wickham"], ["Charlotte"], ["Miss Bingley"], ["Lady Catherine"],
        ].map { ($0[0], .person, $0) } + (there + spokenOf).map { ($0, .place, [$0]) }
        let record = await text.record(), reading = await FactReader(sorter: nil).read(text.project, record: record)
        #expect(!reading.facts.isEmpty && reading.pairs.isEmpty)
        // Where scenes take place, and towns that are only spoken of.
        func isThere(_ name: String) throws -> Bool { reading.isSomebodyThere(try #require(record.entities.first { $0.names.contains { $0.text == name } }).id) }
        #expect(try there.filter { try !isThere($0) } == [] && spokenOf.filter { try isThere($0) } == [])
        #expect(reading.facts.allSatisfy { $0.sentence.quote.string.contains($0.words.quote.string) })
    }
}
