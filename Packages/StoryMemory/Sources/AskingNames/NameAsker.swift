import LanguageModels
import ProjectModel
import StoryMemory
import Synchronization

/// Asks a language model who and where is in a passage.
public struct NameAsker: NameSuggester {
    /// Raise this when the instructions, or how the answers are read, change.
    private static let version = 3

    /// About how much a model with room for it is asked about at once: some four to six passages. Instructions go with every question,
    /// and a whole chapter would save little more of them. More names are overlooked in a longer text, and how many has to be
    /// measured with a real model (docs/MODELS.md).
    private static let manyWords = 1_000
    /// For each passage, but never more than for four.
    private static let mostTokens = 600

    private let model: any LanguageModel
    private let halfway = Halfway()

    public init(_ model: any LanguageModel) { self.model = model }

    /// With plenty to spare, because in some languages a word takes many bytes.
    public var wordsAtOnce: Int {
        model.card.room(beside: PlainLines.instructions + PlainLines.secondInstructions, answer: Self.mostTokens * 4) >= Self.manyWords * 40 ? Self.manyWords : 0
    }

    public var fingerprint: String { model.card.fingerprint(asking: "\(Self.version)") }

    public func suggest(_ request: SuggestionRequest) async throws -> Suggestion {
        if let problem = model.problem(in: request.language) { throw problem }
        let names = if let known = halfway.names(for: request) { known } else {
            try PlainLines.names(in: try await model.answer(Self.firstQuestion(request)), of: request.passage)
        }
        let left = Self.leftOut(request, after: names), words = left.words
        guard let second = Self.secondQuestion(request, names, left) else { return Suggestion(names: names) }
        halfway.keep(names, for: request)
        // Nobody waits for the first answer any more, so the second question would be for nothing.
        try Task.checkCancellation()
        let more = try await model.answer(second)
        halfway.keep(nil, for: request)
        let all = PlainLines.adding(more, about: words, to: names, of: request.passage)
        return Suggestion(names: all, notNames: PlainLines.notNames(in: more, about: words, beside: all))
    }

    /// The second question is about everything that looks like a name. Which of them the first answer has only decides on which
    /// side of the question they stand.
    public func questions(for request: SuggestionRequest) -> [ModelQuestion] {
        [Self.firstQuestion(request)] + [Self.secondQuestion(request, [], Self.leftOut(request, after: []))].compactMap(\.self)
    }

    private static func firstQuestion(_ request: SuggestionRequest) -> ModelQuestion { ask(PlainLines.instructions, "Passage:\n\(request.passage)", request) }

    /// What was left out, and the passages it stands in. The others have nothing left to ask about.
    private static func leftOut(_ request: SuggestionRequest, after names: [Suggestion.Name]) -> (words: [String], passages: [String]) {
        var words: [String] = [], passages: [String] = []
        for passage in request.passages {
            let here = LeftOut.words(in: passage, after: names, language: request.language.description)
            if here.isEmpty { continue }
            passages.append(passage)
            words += here.filter { !words.contains($0) }
        }
        return (words, passages)
    }

    /// Nil if there is nothing left to ask about.
    private static func secondQuestion(_ request: SuggestionRequest, _ names: [Suggestion.Name], _ left: (words: [String], passages: [String])) -> ModelQuestion? {
        left.words.isEmpty ? nil : ask(PlainLines.secondInstructions, PlainLines.secondQuestion(left.passages.joined(separator: "\n"), names, left.words), request)
    }

    private static func ask(_ instructions: String, _ text: String, _ request: SuggestionRequest) -> ModelQuestion {
        ModelQuestion(instructions, about: text, mostTokens: mostTokens * min(request.passages.count, 4))
    }

    /// The first answer, if the second question couldn't go: the author paused, or began to write. It may have been paid for.
    private final class Halfway: Sendable {
        private let state = Mutex<(request: SuggestionRequest, names: [Suggestion.Name])?>(nil)
        func names(for request: SuggestionRequest) -> [Suggestion.Name]? { state.withLock { $0?.request == request ? $0?.names : nil } }
        func keep(_ names: [Suggestion.Name]?, for request: SuggestionRequest) { state.withLock { $0 = names.map { (request, $0) } } }
    }
}
