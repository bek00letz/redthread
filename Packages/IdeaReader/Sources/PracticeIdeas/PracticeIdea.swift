import Foundation
import IdeaReader
import LanguageModels

/// One invented idea, and what a good result would be. The marks were written before any model read it.
public struct PracticeIdea: Codable, Sendable {
    public struct More: Codable, Sendable {
        public var text: String
        public var people: [[String]]
        public var places: [[String]]
        /// New title and known title of the same one.
        public var matches: [[String]]
    }

    public var id: String
    public var language: String
    /// Kept aside until the way of asking was settled.
    public var heldBack: Bool
    public var note: String
    public var text: String
    /// Each with every title that would be right.
    public var people: [[String]]
    public var places: [[String]]
    /// Words that only this scene holds, in the order they were told.
    public var scenes: [String]
    /// The scenes in story order.
    public var order: [Int]
    /// Scenes the author was not sure where to put.
    public var unsure: [Int]
    /// Titles that are neither wanted nor wrong.
    public var optional: [String]
    /// A second telling of the same story.
    public var more: More?

    public static let fixtures = URL(filePath: #filePath).deletingLastPathComponent()
        .appending(path: "../../Tests/IdeaReaderTests/Fixtures").standardizedFileURL

    public static func all() throws -> [PracticeIdea] {
        try JSONDecoder().decode([PracticeIdea].self, from: Data(contentsOf: fixtures.appending(path: "ideas.json")))
    }
}

/// Questions and raw answers, kept so that tests can ask again without the model.
public struct Recording: Codable, Sendable {
    public struct Entry: Codable, Sendable {
        public var question: IdeaQuestion
        public var answer: IdeaAnswer?
        public var problem: ModelProblem?
        public init(question: IdeaQuestion, answer: IdeaAnswer?, problem: ModelProblem?) {
            (self.question, self.answer, self.problem) = (question, answer, problem)
        }
    }
    public var model: String
    public var entries: [Entry]
    public init(model: String, entries: [Entry]) { (self.model, self.entries) = (model, entries) }

    public static let file = PracticeIdea.fixtures.appending(path: "recorded.json")
}

/// Gives recorded answers. A question that was never recorded fails, so a change to the cutting shows.
public struct Replay: IdeaModel {
    public let recording: Recording
    private let answers: [IdeaQuestion: Recording.Entry]
    public init(_ recording: Recording) {
        self.recording = recording
        answers = Dictionary(recording.entries.map { ($0.question, $0) }, uniquingKeysWith: { first, _ in first })
    }
    public var name: String { recording.model }
    public func check(_ text: String) throws {}
    public func answer(_ question: IdeaQuestion) async throws -> IdeaAnswer {
        guard let entry = answers[question] else { throw ModelProblem.unreadable }
        if let answer = entry.answer { return answer }
        throw entry.problem ?? .failed
    }
}

/// What one Mac knew about the words of each idea, so that the scores do not depend on the Mac they are worked out on.
public struct RecordedWords: WordReader, Codable {
    public var texts: [String: WordFacts]
    public init(texts: [String: WordFacts]) { self.texts = texts }

    public static let file = PracticeIdea.fixtures.appending(path: "recorded-words.json")
    public static func load() throws -> RecordedWords { try JSONDecoder().decode(Self.self, from: Data(contentsOf: file)) }

    /// Asks this Mac about every idea.
    public static func read() throws -> RecordedWords {
        let texts = try PracticeIdea.all().flatMap { [$0.text] + ($0.more.map { [$0.text] } ?? []) }
        return RecordedWords(texts: Dictionary(texts.map { ($0, MacWords().facts(about: $0)) }, uniquingKeysWith: { first, _ in first }))
    }

    public func facts(about text: String) -> WordFacts { texts[text] ?? WordFacts(language: nil, verbs: nil) }
}
