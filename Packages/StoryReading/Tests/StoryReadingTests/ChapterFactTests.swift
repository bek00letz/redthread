import Foundation
import LanguageModels
import PracticeBook
import ProjectModel
import ProjectSession
import StoryCards
import StoryFacts
import StoryMemory
import Synchronization
import Testing
@testable import StoryReading

/// Says the same things wherever it finds their words, and remembers what it was asked.
private final class PracticeFacts: FactSuggester {
    let fingerprint: String, room = 100_000
    private let facts: [SaidFact], asked = Mutex<[FactQuestion]>([])

    init(_ facts: [SaidFact], fingerprint: String = "facts") { (self.facts, self.fingerprint) = (facts, fingerprint) }

    var questions: [FactQuestion] { asked.withLock { $0 } }
    func facts(in question: FactQuestion) async throws -> [SaidFact] {
        asked.withLock { $0.append(question) }
        return facts.filter { question.passage.contains($0.quote) }
    }
}

private struct Known: NameSuggester {
    let fingerprint = "known"
    func suggest(_ request: SuggestionRequest) async throws -> Suggestion {
        Suggestion(names: ["Mara Voss", "Tobin Hale"].filter(request.passage.contains).map { .init($0, .person) })
    }
}

/// What a model that reads whole chapters says about people and places, from the question to the card.
@MainActor @Suite(.serialized)
final class ChapterFactTests {
    private let desk: Desk, sorter = PracticeSorter(PracticeSuggester())
    private static let nose = SaidFact("Tobin Hale", "looks", quote: "had broken his nose twice")
    init() throws { desk = try Desk() }

    /// - Parameter isFree: nobody has to say that it may begin.
    private func model(_ facts: PracticeFacts, _ ties: PracticeTies? = nil, tiesState: ModelState = .ready, isFree: Bool = true) -> ReadingModel {
        let names = ReadingModel(names: Known(), phrases: sorter)
        return ReadingModel([
            .names: names, .ties: ReadingModel(names: nil, phrases: nil, ties: ties, access: ModelAccess(waitsForAuthor: !isFree) { _ in tiesState }),
            .facts: ReadingModel(names: nil, phrases: nil, facts: facts, access: ModelAccess(waitsForAuthor: !isFree)),
        ])
    }

    private func open(_ model: ReadingModel, untilRest: Bool = true) async throws -> BookReader {
        var ids = IdentityMaker(Dice(5)), project = Project(id: ids.make(), title: "Trial")
        for text in ["Mara Voss met Tobin Hale, and somebody had broken his nose twice.", "Mara Voss waited for Tobin Hale in the rain."] {
            let id = try project.addSection(role: .chapter, ids: &ids)
            try project.setSection(ProjectSection(header: project.sections[id]!.header, scenes: [ProjectScene(id: ids.make(), blocks: [TextBlock(id: ids.make(), text: ExactString(text))])]))
        }
        let reader = BookReader(try desk.open(project), model: model, conditions: Weather(), pace: .hurried)
        if untilRest { try await wait { reader.isAtRest } }
        return reader
    }

    private func found(_ reader: BookReader) -> [String] { reader.reading?.facts.facts.map(\.words.quote.string) ?? [] }

    @Test func whatItFindsIsOnTheCard() async throws {
        let facts = PracticeFacts([Self.nose]), reader = try await open(model(facts))
        #expect(facts.questions.map(\.people) == [[["Mara Voss"], ["Tobin Hale"]], [["Mara Voss"], ["Tobin Hale"]]])
        let id = try #require(reader.reading!.record.entities.first { $0.label == "Tobin Hale" }).id
        let card = try #require(StoryCard(id, in: reader.reading!, questions: [], follow: reader.place, chapter: { _ in "One" }))
        #expect(card.rows.contains { if case .words(let words) = $0 { words.text == "had broken his nose twice" } else { false } })
        // No sentence of the book is kept on this Mac beside it.
        await reader.close()
        let kept = try String(contentsOf: desk.folders.reading(reader.session.project.id), encoding: .utf8)
        #expect(kept.contains("Tobin Hale") && !kept.contains("nose"))
    }

    /// Each job has a model of its own, and where one can't be asked the other goes on.
    @Test func oneJobDoesntWaitForAnother() async throws {
        let facts = PracticeFacts([Self.nose]), ties = PracticeTies([])
        let reader = try await open(model(facts, ties, tiesState: .busy), untilRest: false)
        try await wait { self.found(reader).contains("had broken his nose twice") && reader.without == .ties }
        #expect(ties.questions.isEmpty && facts.questions.count == 2)
        await reader.close()
    }

    @Test func theAuthorIsToldWhatEachJobWouldGet() async throws {
        let facts = PracticeFacts([Self.nose]), ties = PracticeTies([]), reader = try await open(model(facts, ties, isFree: false))
        let waiting = try #require(reader.waitingForAuthor), all = ReadingJob.allCases.compactMap { waiting[$0]?.words }
        #expect(waiting[.names] == nil && all.count == 2 && waiting.words == all.reduce(0, +) && waiting.chapters == 2)
        #expect(facts.questions.isEmpty)
        // One question can be looked at before.
        let look = PracticeFacts([])
        await reader.showNextQuestion(to: ReadingModel(names: nil, phrases: nil, facts: look, access: ModelAccess()), for: .facts)
        #expect(look.questions.count == 1)
        reader.readNow()
        try await wait { reader.isAtRest && reader.waitingForAuthor == nil }
        #expect(facts.questions.count == 2 && ties.questions.count == 2 && found(reader) == ["had broken his nose twice"])
        #expect(look.questions == [facts.questions[0]])
        await reader.close()
    }

    /// Nothing is paid twice, whoever is asked in between.
    @Test func goingBackToAModelAsksNothing() async throws {
        let one = PracticeFacts([Self.nose]), two = PracticeFacts([], fingerprint: "other"), reader = try await open(model(one))
        reader.use(model(two))
        try await wait { reader.isAtRest && two.questions.count == 2 && self.found(reader).isEmpty }
        reader.use(model(one))
        try await wait { reader.isAtRest && self.found(reader) == ["had broken his nose twice"] }
        #expect(one.questions.count == 2 && two.questions.count == 2)
        await reader.close()
    }

    /// A file of a build that asked for names and ties only keeps all that was paid.
    @Test func aFileOfAnOlderBuildIsRead() async throws {
        let reader = try await open(model(PracticeFacts([Self.nose]), PracticeTies([])))
        reader.use(model(PracticeFacts([Self.nose], fingerprint: "other"), PracticeTies([], fingerprint: "other")))
        try await wait { reader.isAtRest }
        await reader.close()
        let data = try Data(contentsOf: desk.folders.reading(reader.session.project.id))
        var file = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any]), earlier = try #require(file["earlier"] as? [String: Any])
        var askers = try #require(file["askers"] as? [String: Any])
        #expect(file.removeValue(forKey: "said") != nil && earlier.removeValue(forKey: "said") != nil && askers.removeValue(forKey: "facts") != nil)
        (file["earlier"], file["askers"]) = (earlier, askers)
        let old = try JSONDecoder().decode(StoredReading.self, from: JSONSerialization.data(withJSONObject: file)), new = try JSONDecoder().decode(StoredReading.self, from: data)
        #expect(old.earlier?.ties == new.earlier?.ties && old.earlier?.ties.isEmpty == false && old.askers?.ties == new.askers?.ties && old.said == SaidFactCache())
    }
}
