import Foundation
import FoundationModels
import ProjectModel
import StoryMemory

/// Apple's on-device model as a source of suggestions. The text never leaves the Mac.
public struct AppleSuggester: NameSuggester {
    /// Raise this when the instructions or the shape of the answer change.
    private static let version = 1

    private let model = SystemLanguageModel(useCase: .general, guardrails: .permissiveContentTransformations)

    public init() {}

    public var isAvailable: Bool { model.isAvailable }

    /// A new system version may bring a new model, so its answers are asked for again.
    public var fingerprint: String {
        let system = ProcessInfo.processInfo.operatingSystemVersion
        return "apple-on-device/\(Self.version)/\(system.majorVersion).\(system.minorVersion)"
    }

    private static let instructions = """
        You read fiction and list the people and places named in it. \
        List every different written form of each name: a full name, a first name alone, a surname alone, a nickname, \
        a name in another alphabet. \
        Also list a title used in place of a name, such as "the captain", and people only implied by family, such as "her father". \
        People who share a surname are different people. \
        Do not list nationalities, ships, months, weekdays or pronouns. Do not guess names that are not written.
        """

    public func suggest(_ request: SuggestionRequest) async throws -> Suggestion {
        guard model.isAvailable else { throw SuggesterProblem.unavailable }
        guard model.supportsLocale(Locale(identifier: request.language.description)) else {
            throw SuggesterProblem.unsupportedLanguage
        }
        // A new session each time: nothing carries over from one passage to the next.
        let session = LanguageModelSession(model: model, instructions: Self.instructions)
        do {
            return try await session.respond(
                to: "Passage:\n\(request.passage)", generating: Answer.self,
                options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 1400)
            ).content.suggestion
        } catch {
            throw Self.problem(error)
        }
    }

    private static func problem(_ error: any Error) -> any Error {
        if error is CancellationError { return error }
        if #available(macOS 27.0, *) {
            if error is SystemLanguageModel.Error { return SuggesterProblem.unavailable }
            if let error = error as? LanguageModelError {
                switch error {
                case .refusal, .guardrailViolation: return SuggesterProblem.refused
                case .rateLimited: return SuggesterProblem.unavailable
                case .timeout: return SuggesterProblem.tooSlow
                case .unsupportedLanguageOrLocale: return SuggesterProblem.unsupportedLanguage
                // The answer ran past the room there is, usually by repeating itself.
                case .contextSizeExceeded: return SuggesterProblem.unreadable
                default: return SuggesterProblem.failed
                }
            }
            return SuggesterProblem.unreadable
        }
        return SuggesterProblem.failed
    }
}

@Generable enum AnswerKind: String { case person, place }

@Generable enum AnswerForm: String { case name, title, implied }

@Generable struct AnswerName {
    @Guide(description: "The words exactly as written in the passage, without a possessive ending")
    var written: String
    var kind: AnswerKind
    @Guide(description: "name for a proper name, title for a title used as a name, implied for someone known only through family")
    var form: AnswerForm
    @Guide(description: "The fullest name written in this passage for the same person or place, or the same words again")
    var identity: String
}

@Generable struct AnswerInside {
    @Guide(description: "The smaller place")
    var inner: String
    @Guide(description: "The place it is in")
    var outer: String
    @Guide(description: "The words of the passage that say so, copied exactly")
    var quote: String
}

@Generable struct Answer {
    @Guide(description: "Every different written form in the passage")
    var names: [AnswerName]
    @Guide(description: "Only where the passage says that one named place is inside another. Usually empty.")
    var inside: [AnswerInside]

    var suggestion: Suggestion {
        Suggestion(
            names: names.map { name in
                Suggestion.Name(
                    name.written, name.kind == .person ? .person : .place,
                    form: Suggestion.Form(rawValue: name.form.rawValue) ?? .name,
                    sameAs: name.identity == name.written ? nil : name.identity
                )
            },
            inside: inside.map { Suggestion.Inside($0.inner, in: $0.outer, quote: $0.quote) }
        )
    }
}
