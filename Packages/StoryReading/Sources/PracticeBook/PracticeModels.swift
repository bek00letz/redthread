import LanguageModels
import StoryFacts
import StoryMemory
import Synchronization

/// A model that knows every name of the practice book, and can be told to behave badly.
public final class PracticeSuggester: NameSuggester, Sendable {
    public enum Mood: Hashable, Sendable {
        case good
        /// Takes this long for every answer.
        case slow(Duration)
        /// Never answers, and doesn't notice being cancelled.
        case stuck
        case failing(ModelProblem)
        /// Names that aren't in the text, no names, and the whole passage as a name.
        case strange
    }

    private let state = Mutex<(mood: Mood, asked: Int, goodAnswersLeft: Int)>((.good, 0, .max))
    public let fingerprint: String

    /// - Parameter goodAnswers: after this many it falls into the other mood.
    public init(_ mood: Mood = .good, after goodAnswers: Int = 0, fingerprint: String = "practice") {
        self.fingerprint = fingerprint
        state.withLock { $0 = (mood, 0, mood == .good ? .max : goodAnswers) }
    }

    public var asked: Int { state.withLock { $0.asked } }
    public func recover() { state.withLock { $0.goodAnswersLeft = .max } }

    /// Says what to do now, and counts.
    fileprivate func next() -> Mood {
        state.withLock { state in
            state.asked += 1
            guard state.goodAnswersLeft > 0 else { return state.mood }
            state.goodAnswersLeft -= 1
            return .good
        }
    }

    fileprivate static func behave(_ mood: Mood) async throws {
        switch mood {
        case .slow(let time): try await Task.sleep(for: time)
        // Not cancelled together with the reading, like a call that hangs.
        case .stuck: await Task.detached { try? await Task.sleep(for: .seconds(20)) }.value
        case .failing(let problem): throw problem
        case .good, .strange: break
        }
    }

    public func suggest(_ request: SuggestionRequest) async throws -> Suggestion {
        let mood = next()
        try await Self.behave(mood)
        if mood == .strange {
            return Suggestion(
                names: [.init("Nobody Atall", .person), .init("", .place), .init(request.passage, .person), .init("Mara", .place, sameAs: "Fennick")],
                inside: [.init("Vell", in: "Vell", quote: "Vell"), .init("", in: "nowhere", quote: "")]
            )
        }
        return Suggestion(names: PracticeBook.names.filter { request.passage.contains($0) }.map { name in
            let full = PracticeBook.people.first { $0.hasPrefix(name + " ") }
            return .init(name, PracticeBook.placeNames.contains(name) ? .place : .person, sameAs: full.flatMap { request.passage.contains($0) ? $0 : nil })
        })
    }
}

/// Sorts everything into the first kind there is, in the same mood as the suggester it belongs to.
public struct PracticeSorter: PhraseSorter {
    private let suggester: PracticeSuggester
    public var fingerprint: String { suggester.fingerprint }

    public init(_ suggester: PracticeSuggester) { self.suggester = suggester }

    public func sort(_ question: PhraseQuestion) async throws -> String {
        let mood = suggester.next()
        try await PracticeSuggester.behave(mood)
        return mood == .strange ? "I am sorry, \(question.phrase)" : question.about == .person ? "belongings" : "look"
    }
}
