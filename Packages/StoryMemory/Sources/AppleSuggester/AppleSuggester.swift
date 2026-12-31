import Foundation
import FoundationModels
import ProjectModel
import StoryMemory

/// Apple's on-device model as a source of suggestions. The text never leaves the Mac.
public struct AppleSuggester: NameSuggester {
    /// Raise this when the instructions, or how the answers are read, change.
    private static let version = 3

    private let model = SystemLanguageModel(useCase: .general, guardrails: .permissiveContentTransformations)

    public init() {}

    public var isAvailable: Bool { model.isAvailable }

    /// A new system version may bring a new model, so its answers are asked for again.
    public var fingerprint: String {
        let system = ProcessInfo.processInfo.operatingSystemVersion
        return "apple-on-device/\(Self.version)/\(system.majorVersion).\(system.minorVersion)"
    }

    public func suggest(_ request: SuggestionRequest) async throws -> Suggestion {
        guard model.isAvailable else { throw SuggesterProblem.unavailable }
        guard model.supportsLocale(Locale(identifier: request.language.description)) else {
            throw SuggesterProblem.unsupportedLanguage
        }
        do {
            let names = try PlainLines.names(
                in: try await ask("Passage:\n\(request.passage)", PlainLines.instructions), of: request.passage
            )
            let words = LeftOut.words(in: request.passage, after: names, language: request.language.description)
            guard !words.isEmpty else { return Suggestion(names: names) }
            let more = try await ask(PlainLines.secondQuestion(request.passage, names, words), PlainLines.secondInstructions)
            let all = PlainLines.adding(more, about: words, to: names, of: request.passage)
            return Suggestion(names: all, notNames: PlainLines.notNames(in: more, about: words, beside: all))
        } catch {
            throw Self.problem(error)
        }
    }

    /// Asks for plain text. A typed answer would always go through Apple's stricter safety filter, whatever this app
    /// asks for, and that one stops ordinary fiction. A new session each time: nothing carries over.
    private func ask(_ question: String, _ instructions: String) async throws -> String {
        try await LanguageModelSession(model: model, instructions: instructions).respond(
            to: question, options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 600)
        ).content
    }

    static func problem(_ error: any Error) -> any Error {
        if error is CancellationError || error is SuggesterProblem { return error }
        // macOS 27 still throws these.
        if let error = error as? LanguageModelSession.GenerationError {
            switch error {
            case .refusal, .guardrailViolation: return SuggesterProblem.refused
            case .rateLimited, .concurrentRequests, .assetsUnavailable: return SuggesterProblem.unavailable
            case .unsupportedLanguageOrLocale: return SuggesterProblem.unsupportedLanguage
            // The answer ran past the room there is, usually by repeating itself.
            case .exceededContextWindowSize, .decodingFailure: return SuggesterProblem.unreadable
            default: return SuggesterProblem.failed
            }
        }
        if #available(macOS 27.0, *) {
            if error is SystemLanguageModel.Error { return SuggesterProblem.unavailable }
            if let error = error as? LanguageModelError {
                switch error {
                case .refusal, .guardrailViolation: return SuggesterProblem.refused
                case .rateLimited: return SuggesterProblem.unavailable
                case .timeout: return SuggesterProblem.tooSlow
                case .unsupportedLanguageOrLocale: return SuggesterProblem.unsupportedLanguage
                case .contextSizeExceeded: return SuggesterProblem.unreadable
                default: return SuggesterProblem.failed
                }
            }
        }
        return SuggesterProblem.failed
    }
}
