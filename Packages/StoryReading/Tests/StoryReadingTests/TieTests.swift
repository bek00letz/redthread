import Foundation
import LanguageModels
import PracticeBook
import ProjectModel
import ProjectSession
import Renaming
import StoryCards
import StoryFacts
import StoryMemory
import Synchronization
import Testing
@testable import StoryReading

/// Says the same ties wherever it finds their words, and remembers what it was asked.
final class PracticeTies: TieSuggester {
    let fingerprint: String, room: Int
    private let ties: [SaidTie], asked = Mutex<[TieQuestion]>([]), problem: ModelProblem?

    init(_ ties: [SaidTie], room: Int = 100_000, fingerprint: String = "ties", problem: ModelProblem? = nil) {
        (self.ties, self.room, self.fingerprint, self.problem) = (ties, room, fingerprint, problem)
    }

    var questions: [TieQuestion] { asked.withLock { $0 } }
    func ties(in question: TieQuestion) async throws -> [SaidTie] {
        asked.withLock { $0.append(question) }
        if let problem { throw problem }
        return ties.filter { question.passage.contains($0.quote) }
    }
}

/// Names whoever is on a list, and nobody else.
private struct Listed: NameSuggester {
    let fingerprint = "listed", names: [String]
    func suggest(_ request: SuggestionRequest) async throws -> Suggestion { Suggestion(names: names.filter(request.passage.contains).map { .init($0, .person) }) }
}

/// Who is what to whom: what a card shows, what it asks, and what becomes of the author's answer.
@MainActor @Suite(.serialized)
final class TieTests {
    private var desks: [Desk] = []
    private static let people = ["Mara Voss", "Tobin Hale", "Ilse Brandt", "Tom"]

    private func model(_ ties: PracticeTies?) -> ReadingModel { ReadingModel(names: Listed(names: Self.people), phrases: PracticeSorter(PracticeSuggester()), ties: ties) }

    private func open(_ chapters: [String], _ ties: PracticeTies? = nil) async throws -> BookReader {
        var ids = IdentityMaker(Dice(3)), project = Project(id: ids.make(), title: "Trial")
        for text in chapters {
            let id = try project.addSection(role: .chapter, ids: &ids)
            let blocks = text.split(separator: "\n").map { TextBlock(id: ids.make(), text: ExactString(String($0))) }
            try project.setSection(ProjectSection(header: project.sections[id]!.header, scenes: [ProjectScene(id: ids.make(), blocks: blocks)]))
        }
        return try await open(project, ties)
    }

    private func open(_ project: Project, _ ties: PracticeTies?) async throws -> BookReader {
        let desk = try Desk()
        desks.append(desk)
        let reader = BookReader(try desk.open(project), model: model(ties), conditions: Weather(), pace: .hurried)
        try await wait { reader.isAtRest }
        return reader
    }

    private func id(_ name: String, _ reader: BookReader) throws -> ItemID { try #require(reader.reading!.record.entities.first { $0.label == name }, "\(name)").id }

    private func card(_ name: String, _ reader: BookReader) throws -> StoryCard {
        let id = try id(name, reader)
        return try #require(StoryCard(id, in: reader.reading!, questions: reader.questions(about: id), follow: reader.place, chapter: { _ in "One" }))
    }

    /// What stands under "Family and friends".
    private func family(_ name: String, _ reader: BookReader) throws -> [String] {
        let rows = try card(name, reader).rows, start = rows.firstIndex { $0.id == .heading("Family and friends") }
        guard let start else { return [] }
        #expect(Set(rows.map(\.id)).count == rows.count, "Every row has an identity of its own")
        return rows[(start + 1)...].prefix { if case .heading = $0 { false } else { true } }.map { row in
            switch row {
            case .card(_, let name, _): name
            case .words(let words): "“\(words.text)” \(words.line)"
            default: "?"
            }
        }
    }

    private func ties(_ reader: BookReader) -> [BookQuestion] { reader.questions.filter { if case .family = $0.subject { true } else { false } } }

    private static let friends = SaidTie("Tobin Hale", "friend", "Mara Voss", quote: "had taught her to swim")
    private static let story = "At noon Mara Voss opened the gate. In the yard Tobin Hale waited.\nThat year Tobin Hale had taught her to swim. They liked Mara Voss."

    // MARK: What the book says

    @Test func theBooksOwnWordsAreShownWithTheSentence() async throws {
        let reader = try await open(["At noon Mara Voss’s brother Tobin Hale waited.", "At night Tobin Hale’s sister Mara Voss came. They saw Mara Voss."])
        #expect(try family("Mara Voss", reader) == ["Tobin Hale, brother", "“Mara Voss’s brother Tobin Hale” One", "“Tobin Hale’s sister Mara Voss” One"])
        #expect(try family("Tobin Hale", reader) == ["Mara Voss, sister", "“Mara Voss’s brother Tobin Hale” One", "“Tobin Hale’s sister Mara Voss” One"])
        #expect(ties(reader).isEmpty)
        // It can be denied, and stays so.
        let back = try #require(card("Mara Voss", reader).corrections.first { $0.title == "Tobin Hale isn’t Mara Voss’s brother" })
        guard case .family(let answer) = back.answer else { Issue.record("No answer about family"); return }
        try reader.keep(answer)
        try await wait { reader.isAtRest }
        #expect(try !family("Mara Voss", reader).contains("Tobin Hale, brother"))
        #expect(ties(reader).isEmpty)
    }

    @Test func anUncleIsAnUncleFromBothSides() async throws {
        let reader = try await open(["At noon Mara Voss’s uncle Tobin Hale waited."])
        #expect(try family("Mara Voss", reader).first == "Tobin Hale, uncle")
        #expect(try family("Tobin Hale", reader).first == "Uncle of Mara Voss")
        #expect(try card("Tobin Hale", reader).corrections.contains { $0.title == "Tobin Hale isn’t Mara Voss’s uncle" })
    }

    /// Her brother here, and her cousin there: both are shown, and the author is asked once.
    @Test func aContradictionIsShownAndTheAuthorSettlesIt() async throws {
        let reader = try await open(["At noon Mara Voss’s brother Tobin Hale waited.", "At night Mara Voss’s cousin Tobin Hale came."])
        let both = ["Tobin Hale, brother", "“Mara Voss’s brother Tobin Hale” One", "Tobin Hale, cousin", "“Mara Voss’s cousin Tobin Hale” One"]
        #expect(try family("Mara Voss", reader) == both)
        func clashes() -> [BookQuestion] { reader.questions.filter { if case .twoFacts = $0.subject { true } else { false } } }
        let question = try #require(clashes().first)
        #expect(clashes().count == 1)
        try reader.answer(question, .bothRight)
        try await wait { reader.isAtRest }
        #expect(try family("Mara Voss", reader) == both)
        #expect(clashes().isEmpty)
        reader.session.undo()
        try await wait { reader.isAtRest }

        // A no to one of them is an answer to it as well.
        let back = try #require(clashes().first.flatMap { _ in try? card("Mara Voss", reader).corrections.first { $0.title == "Tobin Hale isn’t Mara Voss’s cousin" } })
        guard case .family(let answer) = back.answer else { Issue.record("No answer about family"); return }
        try reader.keep(answer)
        #expect(clashes().isEmpty, "At once")
        try await wait { reader.isAtRest }
        let left = try family("Mara Voss", reader)
        #expect(clashes().isEmpty && !left.contains("Tobin Hale, cousin") && left.contains("Tobin Hale, brother"))
    }

    // MARK: What a model says

    @Test(arguments: [Reply.yes, .no, .notThisOne]) func aModelOnlySuggests(_ reply: Reply) async throws {
        let reader = try await open([Self.story], PracticeTies([Self.friends]))
        #expect(try family("Mara Voss", reader).isEmpty)
        #expect(ties(reader).count == 1)
        let shown = try #require(card("Mara Voss", reader).question)
        #expect(shown.words == "Is Tobin Hale Mara Voss’s friend?" && shown.quotes.map(\.sentence.words) == ["had taught her to swim"])
        try reader.answer(shown.question, reply)
        #expect(ties(reader).isEmpty)
        try await wait { reader.isAtRest }
        #expect(ties(reader).isEmpty)
        #expect(try family("Mara Voss", reader) == (reply == .yes ? ["Tobin Hale, friend", "“had taught her to swim” One"] : []))
        #expect(try family("Tobin Hale", reader).first == (reply == .yes ? "Mara Voss, friend" : nil))
        reader.session.undo()
        try await wait { reader.isAtRest }
        #expect(ties(reader).count == 1, "An undo brings it back")
    }

    /// The author's word counts whichever model reads the book, and also if none does.
    @Test func theAnswerCountsForEveryModel() async throws {
        let reader = try await open([Self.story], PracticeTies([Self.friends]))
        try reader.answer(try #require(ties(reader).first), .yes)
        try await wait { reader.isAtRest }
        let project = reader.session.project
        for model in [nil, PracticeTies([], fingerprint: "other"), PracticeTies([Self.friends], fingerprint: "third")] {
            let other = try await open(project, model)
            #expect(try family("Mara Voss", other) == ["Tobin Hale, friend", "“had taught her to swim” One"])
            #expect(ties(other).isEmpty)
        }
        // So does a no, and it is only about what was asked.
        reader.session.undo()
        try await wait { reader.isAtRest }
        try reader.answer(try #require(ties(reader).first), .no)
        let again = try await open(reader.session.project, PracticeTies([Self.friends], fingerprint: "other"))
        #expect(ties(again).isEmpty)
        let enemies = SaidTie("Tobin Hale", "enemy", "Mara Voss", quote: "had taught her to swim")
        let third = try await open(reader.session.project, PracticeTies([enemies]))
        #expect(ties(third).count == 1)
    }

    /// Two people are one thing to each other in their family, and may be friends besides.
    @Test func aYesSettlesWhatCantBeSoThen() async throws {
        let all = ["cousin", "sister", "friend"].map { SaidTie("Mara Voss", $0, "Tobin Hale", quote: "had taught her to swim") }
        let reader = try await open([Self.story], PracticeTies(all))
        #expect(ties(reader).count == 3)
        try reader.answer(try #require(ties(reader).first { if case .family(let tie) = $0.subject { tie.relation == .siblings } else { false } }), .yes)
        try await wait { reader.isAtRest }
        #expect(ties(reader).count == 1)
        #expect(reader.reading!.ties.map(\.relation) == [.siblings])
    }

    // MARK: Who they are

    @Test func anAnswerFollowsANewName() async throws {
        let reader = try await open([Self.story], PracticeTies([Self.friends]))
        try reader.answer(try #require(ties(reader).first), .yes)
        try await wait { reader.isAtRest }
        try reader.session.change("Rename") { project, _ in
            try project.rename(project.texts.compactMap { text in
                let parts = text.text.string.ranges(of: "Tobin Hale").map { range in
                    Project.NameChange.Part(range.lowerBound.utf16Offset(in: text.text.string)..<range.upperBound.utf16Offset(in: text.text.string), "Ilse Brandt")
                }
                return parts.isEmpty ? nil : .init(text.place, was: text.text, parts: parts)
            })
            return nil
        }
        try await wait { reader.isAtRest && reader.isCurrent }
        #expect(try family("Mara Voss", reader).first == "Ilse Brandt, friend")
        #expect(ties(reader).isEmpty)
    }

    /// Whoever had the card keeps the tie when they are told apart. Joined again, the one who is left has it once.
    @Test func anAnswerFollowsWhoIsToldApartAndJoined() async throws {
        let friend = SaidTie("Tom", "friend", "Mara Voss", quote: "had taught her to swim")
        let reader = try await open(["At noon Mara Voss saw Tom. That year Tom had taught her to swim. They liked Mara Voss.", "They found Tom asleep. Nobody missed Tom."], PracticeTies([friend]))
        try reader.answer(try #require(ties(reader).first), .yes)
        try await wait { reader.isAtRest }
        let tom = try id("Tom", reader), before = reader.session.project
        #expect(try family("Mara Voss", reader).first == "Tom, friend")

        var separation = try #require(reader.separation(of: tom))
        separation.say(1, at: [2, 3])
        let people = try reader.keep(separation)
        try await wait { reader.isAtRest }
        #expect(reader.reading!.family(of: people[0]).count == 1 && reader.reading!.family(of: people[1]).isEmpty)

        // The author says the same of the other one as well.
        let mara = try id("Mara Voss", reader), world = reader.reading!.record.entities[0].world
        try reader.keep(FamilyAnswer(Tie(people[1], mara, .friends, in: world, basis: .author), called: ["Tom", "Mara Voss"], isTrue: true))
        try await wait { reader.isAtRest }
        #expect(reader.reading!.family(of: people[1]).count == 1 && reader.reading!.family(of: mara).count == 2)
        // And that the two are brothers, which nobody is to themselves.
        try reader.keep(FamilyAnswer(Tie(people[0], people[1], .siblings, in: world, basis: .author), called: ["Tom", "Tom"], isTrue: true))
        try await wait { reader.isAtRest }

        try reader.join(people[1], with: people[0])
        try await wait { reader.isAtRest }
        #expect(reader.reading!.family(of: mara).map(\.id) == [people[0]] && reader.reading!.family(of: people[0]).map(\.id) == [mara])
        #expect(reader.session.project.decisions.count { [.related, .notRelated].contains($0.kind) } == 1)
        for _ in 0..<4 { reader.session.undo() }
        #expect(reader.session.project == before)
    }

    // MARK: Asking

    /// Every new name would change what is asked, so everybody has to be known first.
    @Test func tiesAreAskedLastAndOnlyOnce() async throws {
        let ties = PracticeTies([Self.friends]), reader = try await open([Self.story, "They saw Ilse Brandt."], ties)
        #expect(ties.questions.map(\.people) == [[["Mara Voss"], ["Tobin Hale"]]])
        #expect(reader.reading!.isComplete)
        let chapter = reader.session.project.outline.all[1]
        try reader.session.type(" It rained.", replacing: 21..<21, in: chapter)
        try await wait { reader.isAtRest && reader.isCurrent }
        #expect(ties.questions.count == 1, "Nothing changed where they are")

        // Kept on this Mac without a sentence, and there again after closing.
        let project = reader.session.project, file = desks.last!.folders.reading(project.id)
        await reader.close()
        let kept = String(decoding: try Data(contentsOf: file), as: UTF8.self)
        #expect(kept.contains("friend") && !kept.contains("swim"))
        let next = BookReader(try desks.last!.open(project), model: model(ties), conditions: Weather(), pace: .hurried)
        try await wait { next.isAtRest }
        #expect(ties.questions.count == 1 && self.ties(next).count == 1)
        await next.close()
    }

    /// What a model won't read is set aside with a word that builds people have can read.
    @Test(arguments: [ModelProblem.refused, .tooLong, .unreadable]) func whatIsNotAnsweredIsNotAskedAgain(_ problem: ModelProblem) async throws {
        let ties = PracticeTies([], problem: problem), reader = try await open([Self.story], ties)
        #expect(ties.questions.count == 1 && self.ties(reader).isEmpty)
        let project = reader.session.project, file = desks.last!.folders.reading(project.id)
        await reader.close()
        let stored = try JSONDecoder().decode(StoredReading.self, from: Data(contentsOf: file))
        #expect(Set(stored.setAside.values).isSubset(of: [.refused, .unreadable]) && stored.setAside.count == 1)
    }

    /// Without ties the file is read as it always was.
    @Test func aFileFromBeforeThereWereTiesIsRead() throws {
        var ids = IdentityMaker(Dice(3)), stored = StoredReading(project: ids.make())
        stored.setAside = ["x": .refused]
        var fields = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(stored)) as? [String: Any])
        #expect(fields.removeValue(forKey: "ties") != nil)
        #expect(try JSONDecoder().decode(StoredReading.self, from: JSONSerialization.data(withJSONObject: fields)) == stored)
    }
}
