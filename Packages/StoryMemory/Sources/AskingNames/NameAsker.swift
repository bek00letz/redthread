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
            in: try await ask("Passage:\n\(request.passage)", PlainLines.instructions), of: request.passage
        )
        let words = LeftOut.words(in: request.passage, after: names, language: request.language.description)
        guard !words.isEmpty else { return Suggestion(names: names) }
        let more = try await ask(PlainLines.secondQuestion(request.passage, names, words), PlainLines.secondInstructions)
        let all = PlainLines.adding(more, about: words, to: names, of: request.passage)
        return Suggestion(names: all, notNames: PlainLines.notNames(in: more, about: words, beside: all))
    }

    private func ask(_ question: String, _ instructions: String) async throws -> String {
        try await model.answer(ModelQuestion(instructions, about: question, mostTokens: 600))
    }
}
