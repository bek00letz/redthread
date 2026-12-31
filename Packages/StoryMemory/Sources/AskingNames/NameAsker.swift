import LanguageModels
import ProjectModel
import StoryMemory

/// Asks a language model who and where is in a passage.
public struct NameAsker: NameSuggester {
    /// Raise this when the instructions, or how the answers are read, change.
    private static let version = 3

    private let model: any LanguageModel

    public init(_ model: any LanguageModel) { self.model = model }

    public var fingerprint: String { model.card.fingerprint(asking: "\(Self.version)") }

    public func suggest(_ request: SuggestionRequest) async throws -> Suggestion {
        if let problem = model.problem(in: request.language) { throw problem }
        let names = try PlainLines.names(
            in: try await model.answer(Self.firstQuestion(request)), of: request.passage
        )
        let words = Self.leftOut(request, after: names)
        guard let second = Self.secondQuestion(request, names, words) else { return Suggestion(names: names) }
        // Nobody waits for the first answer any more, so the second question would be for nothing.
        try Task.checkCancellation()
        let more = try await model.answer(second)
        let all = PlainLines.adding(more, about: words, to: names, of: request.passage)
        return Suggestion(names: all, notNames: PlainLines.notNames(in: more, about: words, beside: all))
    }

    /// The second question is about everything that looks like a name. Which of them the first answer has only decides on which
    /// side of the question they stand.
    public func questions(for request: SuggestionRequest) -> [ModelQuestion] {
        [Self.firstQuestion(request)] + [Self.secondQuestion(request, [], Self.leftOut(request, after: []))].compactMap(\.self)
    }

    private static func firstQuestion(_ request: SuggestionRequest) -> ModelQuestion { ask(PlainLines.instructions, "Passage:\n\(request.passage)") }

    private static func leftOut(_ request: SuggestionRequest, after names: [Suggestion.Name]) -> [String] {
        LeftOut.words(in: request.passage, after: names, language: request.language.description)
    }

    /// Nil if there is nothing left to ask about.
    private static func secondQuestion(_ request: SuggestionRequest, _ names: [Suggestion.Name], _ words: [String]) -> ModelQuestion? {
        words.isEmpty ? nil : ask(PlainLines.secondInstructions, PlainLines.secondQuestion(request.passage, names, words))
    }

    private static func ask(_ instructions: String, _ text: String) -> ModelQuestion { ModelQuestion(instructions, about: text, mostTokens: 600) }
}
