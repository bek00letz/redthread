import LanguageModels
import ProjectModel
import Synchronization

/// Questions as they were asked, to the letter, each with its answer.
public struct ModelRecording: Codable, Sendable {
    public struct Answer: Codable, Sendable {
        /// Which of `instructions`.
        public var instructions: Int
        public var text: String
        public var mostTokens: Int
        public var answer: String
    }

    public var name: String
    public var version: String
    public var instructions: [String]
    public var answers: [Answer]
}

/// Gives recorded answers. A question that differs in a single letter has none, so any change to the asking shows.
public final class PracticeModel: LanguageModel {
    public let card: ModelCard
    private let answers: [ModelQuestion: String]
    private let time: Duration
    private let state = Mutex((asked: 0, unknown: [ModelQuestion](), now: 0, most: 0))

    /// - Parameter time: how long each answer takes.
    public init(_ recording: ModelRecording, time: Duration = .zero) {
        card = ModelCard(name: recording.name, version: recording.version)
        answers = Dictionary(recording.answers.map {
            (ModelQuestion(recording.instructions[$0.instructions], about: $0.text, mostTokens: $0.mostTokens), $0.answer)
        }, uniquingKeysWith: { first, _ in first })
        self.time = time
    }

    public var asked: Int { state.withLock { $0.asked } }
    /// What it was asked and has no answer for.
    public var unknown: [ModelQuestion] { state.withLock { $0.unknown } }
    /// How many questions it ever had at the same time.
    public var mostAtOnce: Int { state.withLock { $0.most } }

    public func problem(in language: LanguageTag?) -> ModelProblem? { nil }

    public func answer(_ question: ModelQuestion) async throws -> String {
        state.withLock { state in
            state.asked += 1
            state.now += 1
            state.most = max(state.most, state.now)
        }
        defer { state.withLock { $0.now -= 1 } }
        if time > .zero { try await Task.sleep(for: time) }
        guard let answer = answers[question] else {
            state.withLock { $0.unknown.append(question) }
            throw ModelProblem.failed
        }
        return answer
    }
}
