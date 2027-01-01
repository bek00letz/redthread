import Foundation
import PracticeStories
import ProjectModel
@testable import StoryMemory
import Testing

/// Names of two halves with a small word between them: "the Wardens of the North". The Mac's tagger is left out, so the result is
/// the same on any Mac.
@Suite struct PhraseNameTests {
    private static let finder = NameFinder { NameFinderTests.Silent() }
    private static let reader = MemoryReader(suggester: nil, finder: finder)
    private static let hills = "Behind them rose the Wardens of the North. Nobody in the village had a good word for the Wardens of the North."

    private func read(_ text: String..., language: LanguageTag = "en") async throws -> StoryRecord {
        await Self.reader.read(try PracticeStory(name: "test", chapters: text, language: language).project).record
    }

    private func names(_ record: StoryRecord) -> [String: FoundKind] {
        Dictionary(record.entities.flatMap { one in one.names.map { ($0.text, one.kind) } }, uniquingKeysWith: { one, _ in one })
    }

    // MARK: What is one

    @Test func theWholeIsOneNameAndItsHalvesAreNone() async throws {
        let record = try await read(Self.hills)
        #expect(names(record) == ["Wardens of the North": .unknown])
        #expect(record.entities[0].mentions.map(\.passage.quote.string) == ["Wardens of the North", "Wardens of the North"])
        #expect(record.questions.map(\.subject) == [.kind(record.entities[0].id)])
    }

    @Test func onceIsEnoughForAWordTheBookNeverWritesSmall() async throws {
        #expect(names(try await read("Behind them rose the Wardens of the North, and then it rained.")) == ["Wardens of the North": .unknown])
        #expect(names(try await read("He feared the Angel of Death. Nobody else did. No angel ever came.")).isEmpty)
        // Twice, and it is meant.
        #expect(names(try await read("He feared the Angel of Mercy. No angel ever came. She served the Angel of Mercy.")) == ["Angel of Mercy": .unknown])
    }

    @Test(arguments: ["He read “the Song of Morrow” aloud.", "Some warden or other spoke of “the Wardens of the North”, and a few wardens laughed."])
    func quotationMarksMakeItSurer(_ text: String) async throws {
        // What begins with a song is none all the same.
        #expect(names(try await read(text)) == (text.contains("Song") ? [:] : ["Wardens of the North": .unknown]))
    }

    @Test func italicsMakeItSurer() async throws {
        var project = try Project.story("They called it the House in the Reeds and a house it was.")
        let plain = await Self.reader.read(project)
        #expect(plain.record.one("House in the Reeds") == nil)
        let id = project.outline.all[0], block = project.sections[id]!.opening[0]
        func part(_ text: String, _ styles: Set<InlineStyle> = []) -> Inline { .text(ExactString(text), Marks(styles: styles)) }
        let new = TextBlock(header: block.header, inlines: [part("They called it the "), part("House in the ", [.emphasis]), part("Reeds", [.emphasis, .strong]), part(" and a house it was.")])
        try project.setSection(ProjectSection(header: project.sections[id]!.header, opening: [new]))
        // The words are the same, and so is the cache.
        let slanted = await Self.reader.read(project, cache: plain.cache)
        #expect(names(slanted.record).keys.sorted() == ["House in the Reeds"])
    }

    @Test func otherSmallWordsNeedAReason() async throws {
        // Once, it is two things side by side.
        #expect(names(try await read("He saw the Kelpie and the Anchor. It rained.")).isEmpty)
        #expect(names(try await read("They drank at the Hound and the Kettle. She owned the Hound and the Kettle.")) == ["Hound and the Kettle": .known(.place)])
        // Each of them also comes alone.
        #expect(names(try await read("He saw the Kelpie and the Anchor. The Kelpie sank. She liked the Kelpie and the Anchor."))["Kelpie and the Anchor"] == nil)
    }

    @Test func aHalfThatStandsAloneIsANameOfItsOwn() async throws {
        let found = names(try await read("“No,” said Mara. They feared the Wolves of Morrow. They lived in Morrow. In Morrow nobody slept, and the Wolves of Morrow sang."))
        #expect(found == ["Mara": .known(.person), "Morrow": .known(.place), "Wolves of Morrow": .unknown])
    }

    // MARK: What isn't

    @Test func aTitleIsSomebodyAndTwoOfThemAreTwo() async throws {
        let found = names(try await read("The Duke of Vell had sent for her. She had seen the King of Spain and the Queen of Denmark, and the Lord Mayor of Morrow."))
        #expect(found == ["Duke of Vell": .known(.person), "King of Spain": .known(.person), "Queen of Denmark": .known(.person), "Lord Mayor of Morrow": .known(.person)])
    }

    @Test(arguments: [
        "Of the North they knew little. It was the first of May, and the Saturday of the Fair.", "Some of the Wardens slept. Most of the Wardens did.",
        "He had read of the Battle of Morrow.", "She met the Captain and the Doctor. She liked the Captain and the Doctor.",
        "The Wardens of the North\n\nIt rained. Nobody came.", "WARDENS OF THE NORTH\n\nIt rained. Nobody came.",
    ])
    func noNameOfTwoHalves(_ text: String) async throws {
        #expect(!names(try await read(text)).keys.contains { $0.contains(" of ") || $0.contains(" and ") }, "\(text)")
    }

    @Test func whoComesFromSomewhereIsStillCalledTheSame() async throws {
        let found = names(try await read("“No,” said Tilda of Vell. “Yes,” said Tilda. They lived in Vell, and Tilda of Vell hated Vell. Captain Marsh of the Kelpie slept."))
        #expect(found["Tilda"] == .known(.person) && found["Vell"] == .known(.place) && found["Captain Marsh"] == .known(.person))
        #expect(!found.keys.contains { $0.contains(" of ") })
    }

    /// Capitals say something else there, so nothing is done.
    @Test(arguments: [
        ("de", "Der Herzog der Berge war tot. „Nein“, sagte Tilde. Der Herzog der Berge hatte gelacht. Tilde schwieg."),
        ("fr", "« Non », dit Odile. Il craignait les Loups de la Mer. Odile aimait les Loups de la Mer."),
    ])
    func otherLanguagesAreAsBefore(_ language: String, _ text: String) async throws {
        let found = names(try await read(text, language: LanguageTag(stringLiteral: language)))
        #expect(found.keys.allSatisfy { !$0.contains("Herzog der") } && found.values.contains(.known(.person)))
        let eyes = Self.finder.eyes(), blocks = Pieces.blocks(of: try PracticeStory(name: "test", chapters: [text], language: LanguageTag(stringLiteral: language)).project)
        #expect(eyes.look(at: blocks[...]).phrases.isEmpty)
    }

    // MARK: Which kind

    @Test(arguments: ["We climbed the Wardens of the North.", "They camped near the Wardens of the North.", "She came down from the Wardens of the North. Snow lay beyond the Wardens of the North."])
    func theWordsShowAPlace(_ text: String) async throws { #expect(names(try await read(text)) == ["Wardens of the North": .known(.place)]) }

    @Test(arguments: ["The Sisters of the Ash said nothing. The Sisters of the Ash nodded.", "He feared the Sisters of the Ash, who never slept. “Go,” said the Sisters of the Ash."])
    func severalAreNotOnePerson(_ text: String) async throws { #expect(names(try await read(text)) == ["Sisters of the Ash": .unknown]) }

    @Test func aModelSaysWhatItIs() async throws {
        let project = try Project.story(Self.hills), rules = await Self.reader.read(project)
        // A model that sees only the first half doesn't make it somebody.
        for (model, kind) in [(FakeModel(people: [], places: ["Wardens of the North"]), FoundKind.known(.place)), (FakeModel(people: ["Wardens"]), .unknown)] {
            let both = await MemoryReader(suggester: model, finder: Self.finder).read(project, cache: rules.cache)
            #expect(names(both.record) == ["Wardens of the North": kind] && both.record.entities[0].id == rules.record.entities[0].id)
        }
    }

    // MARK: What the author said before

    /// As an older version left it: the first half was found, and the author was asked about it.
    private func before() async throws -> (project: Project, reading: Reading) {
        let project = try Project.story(Self.hills)
        return (project, await MemoryReader(suggester: FakeModel(people: ["Wardens"]), finder: nil).read(project))
    }

    @Test func theCardGoesOnUnderTheWholeName() async throws {
        let (project, old) = try await before(), card = try #require(old.record.one("Wardens"))
        let new = await Self.reader.read(project, cache: old.cache)
        #expect(new.record.entities.map(\.id) == [card.id] && new.record.one("Wardens of the North") != nil)
    }

    @Test func whatTheAuthorSaidHoldsForTheWholeName() async throws {
        let (project, old) = try await before()
        let place = await Self.reader.read(project, answers: [.kind("Wardens", .place, in: project.world)], cache: old.cache).record
        #expect(place.entities.count == 1 && place.one("Wardens of the North")?.kind == .known(.place) && place.one("Wardens of the North")?.kindJudgement == .author && place.questions.isEmpty)
        #expect(place.entities.first?.mentions.count == 2)
        // Neither, and the question doesn't come back under a longer name.
        let none = await Self.reader.read(project, answers: [.notAName("Wardens", in: project.world)], cache: old.cache).record
        #expect(none.entities.isEmpty && none.questions.isEmpty)
        // A later word about the whole name comes first.
        let later = await Self.reader.read(project, answers: [.notAName("Wardens", in: project.world), .kind("Wardens of the North", .place, in: project.world)], cache: old.cache).record
        #expect(names(later) == ["Wardens of the North": .known(.place)])
    }

    @Test func aCardInTheProjectKeepsItsPlaces() async throws {
        var (project, old) = try await before()
        try project.addItem("Wardens", id: #require(old.record.one("Wardens")).id, foundAs: .place)
        let item = try #require(project.items.first)
        let record = await Self.reader.read(project, cache: old.cache).record, one = try #require(record.entity(item.id))
        #expect(record.entities.count == 1 && one.mentions.count == 2 && one.kind == .known(.place) && one.names.map(\.text).contains("Wardens of the North"))
        #expect(record.questions.isEmpty)
    }

    @Test func twoWithTheSameBeginningShareOnlyTheKind() async throws {
        let project = try Project.story("They saw the Wardens of the North. Then they saw the Wardens of the South.")
        let record = await Self.reader.read(project, answers: [.kind("Wardens", .place, in: project.world)]).record
        #expect(names(record).filter { $0.key != "Wardens" } == ["Wardens of the North": .known(.place), "Wardens of the South": .known(.place)])
        #expect(record.one("Wardens of the North")?.id != record.one("Wardens of the South")?.id)
    }

    @Test func theShortNameGoesWithTheLongOne() async throws {
        let text = Self.hills + " We climbed the Wardens once. Nobody climbs the Wardens now."
        let record = try await read(text), one = try #require(record.one("Wardens of the North"))
        #expect(record.entities.count == 1 && one.kind == .known(.place) && Set(one.names.map(\.text)) == ["Wardens of the North", "Wardens"] && one.mentions.count == 4)
        // Unless the author keeps them apart.
        let project = try Project.story(text)
        let apart = await Self.reader.read(project, answers: [.different("Wardens", "Wardens of the North", in: project.world)]).record
        #expect(apart.entities.count == 2)
    }

    @Test func aPlaceTheAuthorKnowsStaysOneInsideATitle() async throws {
        let project = try Project.story("The Duke of Vell had sent for her. It rained.")
        let record = await Self.reader.read(project, answers: [.kind("Vell", .place, in: project.world)]).record
        #expect(names(record) == ["Vell": .known(.place)] && record.entities[0].mentions.count == 1)
    }

    // MARK: Taking it apart, for a rename

    @Test func nobodyIsCalledByHalfOfIt() async throws {
        let project = try Project.story(Self.hills + " The Duke of Vell laughed. Mrs. Vell did not.")
        let record = await Self.reader.read(project, answers: [.kind("Wardens of the North", .person, in: project.world)]).record
        #expect(Set(names(record).keys) == ["Wardens of the North", "Duke of Vell", "Mrs. Vell"] && !record.questions.contains { if case .which = $0.subject { true } else if case .same = $0.subject { true } else { false } })
        for name in ["Wardens of the North", "Duke of Vell"] {
            let parts = NameParts(name, record.nameWords)
            #expect(parts.name == [name] && parts.family == nil && parts.before.isEmpty)
        }
        #expect(NameParts("Duke of Vell", record.nameWords).titles == ["duke"])
    }

    /// Written and marked before the rules were tried on them. More may be found, and no more that is none.
    @Test func theInventedNamesOfSeveralWords() async throws {
        var score = NameScore()
        for passage in try PracticePassage.passages(in: "phrase-passages") { score.add(passage.story, await Self.reader.read(passage.story.project).record) }
        print("\(NameScore.head)\n\(score.line("Names of several words, without word data"))\n\(score.details.joined(separator: "\n"))")
        #expect(score.people.right >= 17 && score.places.right >= 8 && score.people.wrongKind.isEmpty && score.places.wrongKind.isEmpty)
        #expect(score.places.missed.isEmpty && score.wrong.isEmpty && score.wrongAsked.count <= 2)
    }
}
