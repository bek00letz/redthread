@testable import AskingTies
import PracticeFacts
import Foundation
import LanguageModels
import ProjectModel
import StoryMemory
import Synchronization
import Testing
@testable import StoryFacts

/// A model that answers with the same lines wherever it finds the words of one.
struct LineModel: LanguageModel {
    var card = ModelCard(name: "practice", version: "1", holds: 100_000)
    var lines: [String]
    let asked = Heard()

    final class Heard: Sendable {
        private let all = Mutex<[String]>([])
        func add(_ text: String) { all.withLock { $0.append(text) } }
        var texts: [String] { all.withLock { $0 } }
    }

    func problem(in language: LanguageTag?) -> ModelProblem? { nil }
    func answer(_ question: ModelQuestion) async throws -> String {
        asked.add(question.text)
        return lines.filter { line in line.split(separator: "|").last.map { question.text.contains($0.trimmingCharacters(in: .whitespaces)) } ?? false }.joined(separator: "\n") + "\nnone"
    }
}

/// What a model says about ties, and how little of it is believed.
struct AskedTieTests {
    private static let story = "Mara opened the gate. Mara had no lamp. Tom had taught her to swim."

    private func read(_ desk: Desk, _ model: LineModel?, _ cache: TieCache = TieCache()) async throws -> FactReading {
        let reader = FactReader(sorter: nil, ties: model.map(TieAsker.init))
        var cache = cache
        let first = await reader.read(desk.text.project, record: desk.record, ties: cache)
        cache = first.tieCache
        for open in first.openTies { cache.keep(try await reader.ask(open), about: open) }
        return await reader.read(desk.text.project, record: desk.record, ties: cache)
    }

    @Test func whatAModelSaysIsOnlyAQuestion() async throws {
        let desk = try await Desk(Self.story)
        let reading = try await read(desk, LineModel(lines: ["Tom | friend | Mara | Tom had taught her to swim"]))
        #expect(TieTests.gist(desk, reading) == ["Tom friends Mara?: Tom had taught her to swim"])
        #expect(reading.openTies.isEmpty)
    }

    @Test(arguments: [
        // Nobody of that name, one person, and a name alone.
        "Winnie | friend | Mara | Tom had taught her to swim", "Mara | friend | Mara | Tom had taught her to swim", "Tom | friend | Mara | Tom",
        // Words that aren't there, no word for a tie, and a word the book doesn't have.
        "Tom | friend | Mara | Tom had taught her to dive", "Tom | 12 | Mara | Tom had taught her to swim", "Tom | godfather | Mara | Tom had taught her to swim",
        // Half a line.
        "Tom | friend | Mara", "Tom is a friend of Mara",
    ]) func whatDoesntHoldIsDropped(_ line: String) async throws {
        #expect(try await read(try await Desk(Self.story), LineModel(lines: [line])).ties.isEmpty)
    }

    @Test func aDreamOrAQuestionTiesNobody() async throws {
        for sentence in ["Was Tom her oldest friend?", "Mara dreamed that Tom was her oldest friend."] {
            let desk = try await Desk("Mara opened the gate. " + sentence)
            #expect(try await read(desk, LineModel(lines: ["Tom | friend | Mara | her oldest friend"])).ties.isEmpty, "\(sentence)")
        }
    }

    /// The book's own word, if the quote has it. It is said of the first one.
    @Test func aWordOfTheBooksOwn() async throws {
        let desk = try await Desk("Mara opened the gate. Tom had stood godfather to her.")
        let reading = try await read(desk, LineModel(lines: ["Tom | godfather | Mara | stood godfather to her"]))
        #expect(TieTests.gist(desk, reading) == ["Tom godfather Mara?: stood godfather to her"])
        let tie = try #require(reading.ties.first)
        #expect(reading.relative(desk.id("Tom"), of: desk.id("Mara"), in: tie) == Relative(word: "godfather"))
        #expect(reading.relative(desk.id("Mara"), of: desk.id("Tom"), in: tie) == Relative(word: "godfather", isOfOther: false))
    }

    // MARK: Scripts

    /// A cue says who speaks, and only its style tells it from a line of the text.
    @Test func aModelIsToldWhoSpeaks() async throws {
        let desk = try await Desk("THE MILL\n\nMara\n\nquietly\n\nYou stood godfather to me.\n\nTom\n\nI did.", kinds: [.sceneHeading, .cue, .parenthetical, .dialogue, .cue, .dialogue])
        let model = LineModel(lines: ["Tom | godfather | Mara | stood godfather to me", "Tom | friend | Mara | Mara: You stood"])
        let reading = try await read(desk, model)
        #expect(model.asked.texts.first?.contains("Mara:\n(quietly)\nYou stood godfather to me.\nTom:\nI did.") == true, "\(model.asked.texts)")
        // The colon isn't the book's, so nothing with it is a quote.
        #expect(TieTests.gist(desk, reading) == ["Tom godfather Mara?: stood godfather to me"])
    }

    /// Wherever a long scene is cut, no speech loses its speaker.
    @Test func aSpeechKeepsItsSpeakerWhereASceneIsCut() async throws {
        var ids = IdentityMaker(Dice(seed: 9)), project = Project(id: ids.make(), title: "Trial", form: .screenplay)
        let id = try project.addSection(role: .script, ids: &ids)
        let blocks = (0..<120).flatMap { number -> [TextBlock] in
            let words = ExactString("I counted lamp number \(number) before noon and wrote it down, and then once more for luck.")
            return [TextBlock(id: ids.make(), kind: .cue, text: number.isMultiple(of: 2) ? "Mara" : "Tom")]
                + (0..<4).map { _ in TextBlock(id: ids.make(), kind: .dialogue, text: words) }
        }
        try project.setSection(ProjectSection(header: project.sections[id]!.header, scenes: [ProjectScene(id: ids.make(), blocks: blocks)]))
        let parts = await parts(project, await record(project), LineModel(card: ModelCard(name: "practice", version: "1", holds: 4_096), lines: []))
        #expect(parts.count > 3)
        #expect(parts.allSatisfy { $0.question.passage.hasPrefix("Mara:\n") || $0.question.passage.hasPrefix("Tom:\n") }, "\(parts.map { $0.question.passage.prefix(30) })")
    }

    /// The author says yes to a number of words.
    @Test func whatIsCountedIsWhatGoes() async throws {
        let desk = try await Desk(Self.story), model = LineModel(lines: []), asker = TieAsker(model)
        let open = try #require(await FactReader(sorter: nil, ties: asker).read(desk.text.project, record: desk.record, ties: TieCache()).openTies.first)
        _ = try await asker.ties(in: open.question)
        #expect(asker.questions(for: open.question).map(\.text) == model.asked.texts)
    }

    @Test func anEndlessAnswerHoldsNothingUp() async throws {
        let desk = try await Desk(Self.story)
        let open = try #require(await FactReader(sorter: nil, ties: TieAsker(LineModel(lines: []))).read(desk.text.project, record: desk.record, ties: TieCache()).openTies.first)
        let lines = (0..<20_000).map { "Tom | friend | Mara | Tom had taught her to swim \($0)" }.joined(separator: "\n"), said = try TieAsker.ties(in: lines)
        #expect(said.count == AnswerLines.most)
        var cache = TieCache()
        #expect(ContinuousClock().measure { cache.keep(said, about: open) } < .seconds(2))
    }

    /// Rules and model side by side.
    @Test func theSameTieFromBothIsOne() async throws {
        let desk = try await Desk("Mara’s brother Tom was late. Mara had shared a cradle with Tom.")
        let reading = try await read(desk, LineModel(lines: ["Mara | sister | Tom | shared a cradle with Tom"]))
        #expect(TieTests.gist(desk, reading) == ["Tom siblings Mara: Mara’s brother Tom + shared a cradle with Tom"])
        // What a model says never hides what the book does, and nobody settles it.
        let other = try await read(desk, LineModel(lines: ["Mara | cousin | Tom | shared a cradle with Tom"]))
        #expect(TieTests.gist(desk, other) == ["Tom siblings Mara: Mara’s brother Tom", "Mara cousin Tom?: shared a cradle with Tom"])
        #expect(other.pairs.isEmpty)
    }

    // MARK: Parts

    /// A chapter of forty paragraphs that name both.
    private func long(_ count: Int = 40) -> [String] {
        (0..<count).map { "Before noon Mara counted lamp number \($0) and wrote it down, and then once more for luck. The ladder was held by Tom." }
    }

    private func parts(_ project: Project, _ record: StoryRecord, _ model: LineModel) async -> [OpenTies] {
        await FactReader(sorter: nil, ties: TieAsker(model)).read(project, record: record).openTies
    }

    /// Paragraphs of their own, each with an identity that stays.
    private func book(_ chapters: [[String]]) async throws -> (Project, StoryRecord) {
        var ids = IdentityMaker(Dice(seed: 7)), project = Project(id: ids.make(), title: "Trial")
        for lines in chapters {
            let id = try project.addSection(role: .chapter, ids: &ids)
            let blocks = lines.map { TextBlock(id: ids.make(), text: ExactString($0)) }
            try project.setSection(ProjectSection(header: project.sections[id]!.header, scenes: [ProjectScene(id: ids.make(), blocks: blocks)]))
        }
        return (project, await record(project))
    }

    private func record(_ project: Project) async -> StoryRecord { await MemoryReader(suggester: Two()).read(project).record }

    private struct Two: NameSuggester {
        let fingerprint = "two"
        func suggest(_ request: SuggestionRequest) async throws -> Suggestion { Suggestion(names: ["Mara", "Tom"].filter(request.passage.contains).map { .init($0, .person) }) }
    }

    @Test func aChapterThatFitsIsOnePart() async throws {
        let (project, record) = try await book([long(), long(3), ["Mara slept."]])
        let parts = await parts(project, record, LineModel(lines: []))
        // Where only one person is, nobody is tied to anybody.
        #expect(parts.map { $0.question.passage.split(separator: "\n").count } == [40, 3])
        #expect(parts[0].question.people == [["Mara"], ["Tom"]])
    }

    /// Whichever model it is, no part is longer than what it takes, nothing is left out, and each begins with the end of the one before.
    @Test(arguments: [2_600, 4_096, 6_000]) func aLongChapterIsReadInPartsThatOverlap(_ holds: Int) async throws {
        let lines = long(200), (project, record) = try await book([lines])
        let model = LineModel(card: ModelCard(name: "practice", version: "1", holds: holds), lines: [])
        let parts = await parts(project, record, model).map { $0.question.passage.components(separatedBy: "\n") }
        #expect(parts.count > 1 && parts.allSatisfy { $0.joined(separator: "\n").utf8.count <= TieAsker(model).room })
        var all: [String] = []
        for part in parts {
            let shared = part.prefix { all.suffix(3).contains($0) }
            #expect(all.isEmpty || !shared.isEmpty)
            all += part.dropFirst(shared.count)
        }
        #expect(all == lines)
    }

    @Test func aParagraphLongerThanAPartIsCutBetweenSentences() async throws {
        let (project, record) = try await book([[long(200).joined(separator: " ")]])
        let model = LineModel(card: ModelCard(name: "practice", version: "1", holds: 3_000), lines: ["Tom | friend | Mara | counted lamp number 150 and wrote it down"])
        let parts = await parts(project, record, model)
        #expect(parts.count > 3 && parts.allSatisfy { $0.question.passage.utf8.count <= TieAsker(model).room && $0.question.passage.hasSuffix(".") || $0.question.passage.hasSuffix(". ") })
        // A quote far into the paragraph is found where it is.
        let reader = FactReader(sorter: nil, ties: TieAsker(model))
        var cache = TieCache()
        for part in parts { cache.keep(try await reader.ask(part), about: part) }
        #expect(await reader.read(project, record: record, ties: cache).ties.map { $0.quotes.map(\.quote) } == [["counted lamp number 150 and wrote it down"]])
    }

    /// One paragraph changes, and all but one or two parts have their answer already.
    @Test func onlyChangedPartsAreAskedAgain() async throws {
        let (project, record) = try await book([long(200)])
        let model = LineModel(card: ModelCard(name: "practice", version: "1", holds: 3_000), lines: ["Tom | friend | Mara | counted lamp number 9 and wrote it down"])
        let reader = FactReader(sorter: nil, ties: TieAsker(model)), before = await parts(project, record, model)
        var cache = TieCache()
        for part in before { cache.keep(try await reader.ask(part), about: part) }

        for place in [0, 9, 60, 199] {
            var changed = project
            let id = project.outline.all[0], section = project.sections[id]!
            var blocks = section.scenes[0].blocks
            blocks[place] = TextBlock(id: blocks[place].id, text: ExactString("At noon it rained. " + blocks[place].plainText))
            try changed.setSection(ProjectSection(header: section.header, scenes: [ProjectScene(id: section.scenes[0].id, blocks: blocks)]))
            let reading = await reader.read(changed, record: await self.record(changed), ties: cache)
            #expect((1...3).contains(reading.openTies.count) && before.count > 8, "\(place): \(reading.openTies.count) of \(before.count)")
            // Until then the old answer stands, wherever its words are by now.
            #expect(reading.ties.map { $0.quotes.map(\.quote) } == [["counted lamp number 9 and wrote it down"]])
        }
        // Without a model, or with another one that hasn't read it yet, too.
        #expect(await FactReader(sorter: nil).read(project, record: record, ties: cache).ties.count == 1)
        var other = model
        (other.card.name, other.lines) = ("another", [])
        let next = FactReader(sorter: nil, ties: TieAsker(other)), first = await next.read(project, record: record, ties: cache)
        #expect(first.ties.count == 1 && first.openTies.count == before.count)
        // Once it has, only what it says counts.
        cache = first.tieCache
        for part in first.openTies { cache.keep([], about: part) }
        let last = await next.read(project, record: record, ties: cache)
        #expect(last.ties.isEmpty && last.tieCache.answers.count == before.count)
    }

    @Test func whatIsKeptHoldsNoSentence() async throws {
        let desk = try await Desk(Self.story), reading = try await read(desk, LineModel(lines: ["Tom | friend | Mara | Tom had taught her to swim"]))
        let kept = String(decoding: try JSONEncoder().encode(reading.tieCache), as: UTF8.self)
        #expect(kept.contains("Mara") && !kept.contains("taught") && !kept.contains("swim"))
    }

    // MARK: Asking

    @Test func anAnswerInAnotherShapeIsAProblem() async throws {
        #expect(throws: ModelProblem.refused) { try TieAsker.ties(in: "I’m sorry, but I can’t help with this.") }
        #expect(throws: ModelProblem.unreadable) { try TieAsker.ties(in: "Mara and Tom know each other.") }
        #expect(try TieAsker.ties(in: "None.").isEmpty)
        #expect(try TieAsker.ties(in: "- Tom | friend | Mara | her friend Tom\nThat is all.") == [SaidTie("Tom", "friend", "Mara", quote: "her friend Tom")])
    }
}
