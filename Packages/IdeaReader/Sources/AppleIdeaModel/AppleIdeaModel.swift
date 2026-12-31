import Foundation
import FoundationModels
import IdeaReader
import NaturalLanguage

/// Apple's on-device model. What the author says never leaves the Mac.
public struct AppleIdeaModel: IdeaModel {
    /// Raise this when the instructions or the shape of an answer change.
    private static let version = 7

    private let model = SystemLanguageModel(useCase: .general, guardrails: .permissiveContentTransformations)
    private let options: GenerationOptions

    /// `varied` picks among likely answers instead of always the likeliest, to see how firm an answer is.
    public init(varied: Bool = false) {
        options = GenerationOptions(samplingMode: varied ? nil : .greedy, maximumResponseTokens: 1000)
    }

    /// A new system version may bring a new model.
    public var name: String {
        let system = ProcessInfo.processInfo.operatingSystemVersion
        return "apple-on-device/\(Self.version)/\(system.majorVersion).\(system.minorVersion)"
    }

    public func check(_ text: String) throws {
        switch model.availability {
        case .available: break
        case .unavailable(.deviceNotEligible): throw IdeaProblem.notThisMac
        case .unavailable(.appleIntelligenceNotEnabled): throw IdeaProblem.switchedOff
        case .unavailable(.modelNotReady): throw IdeaProblem.downloading
        case .unavailable: throw IdeaProblem.failed
        }
        // A few words may be too little to tell a language by. Then it is simply tried.
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard let best = recognizer.languageHypotheses(withMaximum: 1).first, best.value > 0.6 else { return }
        guard model.supportsLocale(Locale(identifier: best.key.rawValue)) else { throw IdeaProblem.unsupportedLanguage }
    }

    public func answer(_ question: IdeaQuestion) async throws -> IdeaAnswer {
        switch question {
        case .people(let pieces): IdeaAnswer(things: Ask.things(try await ask(Ask.people, pieces)))
        case .morePeople(let pieces, let listed):
            IdeaAnswer(things: Ask.things(try await ask(Ask.morePeople, pieces, "Already on the list: \(listed.joined(separator: ", "))")))
        case .places(let pieces): IdeaAnswer(things: Ask.things(try await ask(Ask.places, pieces)))
        case .kinds(let pieces, let words):
            IdeaAnswer(kinds: Ask.kinds(try await ask(Ask.kinds, about: pieces.joined(separator: " ") + "\n\n" + numbered(words)), of: words))
        case .events(let pieces): IdeaAnswer(things: Ask.things(try await ask(Ask.events, pieces)))
        case .together(let events): IdeaAnswer(runs: Ask.runs(try await ask(Ask.together, events)))
        case .open(let pieces): IdeaAnswer(things: Ask.things(try await ask(Ask.open, pieces)))
        }
    }

    private func numbered(_ lines: [String]) -> String {
        lines.enumerated().map { "\($0.offset + 1). \($0.element.replacing("\n", with: " "))" }.joined(separator: "\n")
    }

    private func ask(_ instructions: String, _ lines: [String], _ last: String = "") async throws -> String {
        try await ask(instructions, about: numbered(lines) + (last.isEmpty ? "" : "\n\n" + last))
    }

    /// Asks for plain lines instead of a typed answer. The relaxed guardrails above only hold for plain text: asked
    /// for typed answers, the model refused harmless ideas with a burnt cake or a lost child in them.
    private func ask(_ instructions: String, about text: String) async throws -> String {
        // A new session each time: nothing carries over from one question to the next.
        let session = LanguageModelSession(model: model, instructions: instructions)
        do {
            return try await session.respond(to: text, options: options).content
        } catch {
            throw Self.problem(error)
        }
    }

    private static func problem(_ error: any Error) -> any Error {
        if error is CancellationError { return error }
        if #available(macOS 27.0, *) {
            if error is SystemLanguageModel.Error { return IdeaProblem.busy }
            switch error as? LanguageModelError {
            case .refusal, .guardrailViolation: return IdeaProblem.refused
            case .rateLimited, .timeout: return IdeaProblem.busy
            case .unsupportedLanguageOrLocale: return IdeaProblem.unsupportedLanguage
            case .contextSizeExceeded: return IdeaProblem.tooLong
            default: break
            }
        }
        // macOS 27 still throws these too.
        switch error as? LanguageModelSession.GenerationError {
        case .refusal, .guardrailViolation: return IdeaProblem.refused
        case .rateLimited, .concurrentRequests, .assetsUnavailable: return IdeaProblem.busy
        case .unsupportedLanguageOrLocale: return IdeaProblem.unsupportedLanguage
        case .exceededContextWindowSize: return IdeaProblem.tooLong
        default: return IdeaProblem.failed
        }
    }
}
