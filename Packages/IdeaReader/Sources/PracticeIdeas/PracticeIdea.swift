import Foundation
import IdeaReader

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
        public var problem: IdeaProblem?
        public init(question: IdeaQuestion, answer: IdeaAnswer?, problem: IdeaProblem?) {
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
        guard let entry = answers[question] else { throw IdeaProblem.unreadable }
        if let answer = entry.answer { return answer }
        throw entry.problem ?? .failed
    }
}
