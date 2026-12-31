import CryptoKit
import Foundation
import FoundationModels
import ProjectModel
import StoryFacts
import StoryMemory

/// Apple's on-device model, asked what kind of thing a phrase is. The text never leaves the Mac.
public struct AppleSorter: PhraseSorter {
    private let model = SystemLanguageModel(useCase: .general, guardrails: .permissiveContentTransformations)
    private let kinds: [KindRow]

    public init(kinds: [KindRow] = KindRow.standard) { self.kinds = kinds }

    public var isAvailable: Bool { model.isAvailable }

    /// Follows the instructions, and the system version, which may bring a new model.
    public var fingerprint: String {
        let system = ProcessInfo.processInfo.operatingSystemVersion
        let asked = SHA256.hash(data: Data((instructions(.person) + instructions(.place)).utf8)).prefix(4).map { String(format: "%02x", $0) }.joined()
        return "apple-on-device/\(asked)/\(system.majorVersion).\(system.minorVersion)"
    }

    /// The kinds come from the same rows as everything else, so a new one is asked about without new instructions.
    private func instructions(_ about: EntityKind) -> String {
        let rows = kinds.filter { $0.about == about }.map { "\($0.kind.name): \($0.means)" }.joined(separator: "\n")
        return switch about {
        case .person: """
            You sort a short phrase from a story that says something about one person. Answer with one word from this list and nothing else.
            \(rows)
            moment: something that happens once, a feeling, a thought, an idea, or where they are just now
            Answer moment when none of the others fits.

            Examples:
            was a clockmaker = work
            had grey hair = looks
            had a letter in her hand = moment
            always wore gloves = habits
            was angry = moment
            had a dog = belongings
            limped = body
            """
        case .place: """
            You sort a short phrase from a story that says something about one place: a town, a building, a room. Answer with one word from this list and nothing else.
            \(rows)
            moment: something that happens there once, or what somebody thinks of it
            Answer moment when none of the others fits.

            Examples:
            was a farm = is
            was built of red brick = look
            had three rooms = holds
            was dim = light
            was sold = moment
            was silent = sound
            """
        }
    }

    /// Asks for a plain word. In typed answers the system's stricter filter refuses harmless dark passages.
    public func sort(_ question: PhraseQuestion) async throws -> String {
        guard isAvailable else { throw SuggesterProblem.unavailable }
        guard model.supportsLocale(Locale(identifier: question.language.description)) else { throw SuggesterProblem.unsupportedLanguage }
        let session = LanguageModelSession(model: model, instructions: instructions(question.about))
        do {
            return try await session.respond(
                to: question.phrase, options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 12)
            ).content.trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            throw Self.problem(error)
        }
    }

    private static func problem(_ error: any Error) -> any Error {
        if error is CancellationError { return error }
        if #available(macOS 27.0, *) {
            if error is SystemLanguageModel.Error { return SuggesterProblem.unavailable }
            switch error as? LanguageModelError {
            case .refusal, .guardrailViolation: return SuggesterProblem.refused
            case .rateLimited: return SuggesterProblem.unavailable
            case .timeout: return SuggesterProblem.tooSlow
            case .unsupportedLanguageOrLocale: return SuggesterProblem.unsupportedLanguage
            case .contextSizeExceeded: return SuggesterProblem.unreadable
            default: break
            }
        }
        // macOS 27 still throws these too.
        switch error as? LanguageModelSession.GenerationError {
        case .refusal, .guardrailViolation: return SuggesterProblem.refused
        case .rateLimited, .concurrentRequests, .assetsUnavailable: return SuggesterProblem.unavailable
        case .unsupportedLanguageOrLocale: return SuggesterProblem.unsupportedLanguage
        case .exceededContextWindowSize: return SuggesterProblem.unreadable
        default: return SuggesterProblem.failed
        }
    }
}
