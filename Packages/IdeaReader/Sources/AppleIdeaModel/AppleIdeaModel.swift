import Foundation
import FoundationModels
import IdeaReader
import NaturalLanguage

/// Apple's on-device model. What the author says never leaves the Mac.
public struct AppleIdeaModel: IdeaModel {
    /// Raise this when the instructions or the shape of an answer change.
    private static let version = 1

    private let model = SystemLanguageModel(useCase: .general, guardrails: .permissiveContentTransformations)
    private let options: GenerationOptions

    /// `varied` picks among likely answers instead of always the likeliest, to see how firm an answer is.
    public init(varied: Bool = false) {
        options = GenerationOptions(samplingMode: varied ? nil : .greedy, maximumResponseTokens: 1800)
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
        case .everything(let pieces):
            let said = try await ask(Ask.everything, pieces, for: SaidEverything.self)
            var answer = IdeaAnswer()
            answer.people = said.people.map(\.thing)
            answer.places = said.places.map(\.thing)
            answer.scenes = said.scenes.map { .init($0.title, $0.pieces) }
            answer.times = said.scenes.map { .init($0.happens.when, $0.clue) }
            return answer
        case .peopleAndPlaces(let pieces):
            let said = try await ask(Ask.peopleAndPlaces, pieces, for: SaidThings.self)
            var answer = IdeaAnswer()
            answer.people = said.people.map(\.thing)
            answer.places = said.places.map(\.thing)
            return answer
        case .scenes(let pieces):
            var answer = IdeaAnswer()
            answer.scenes = try await ask(Ask.scenesOnly, pieces, for: SaidScenes.self).scenes.map { .init($0.title, $0.pieces) }
            return answer
        case .labels(let pieces):
            return try await ask(Ask.labels, pieces, for: SaidLabels.self).answer
        case .order(let scenes):
            let said = try await ask(Ask.order, scenes, for: SaidOrder.self).scenes
            var answer = IdeaAnswer()
            answer.times = scenes.indices.map { index in
                said.first { $0.number == index + 1 }.map { .init($0.happens.when, $0.clue) } ?? .init(.notSaid)
            }
            return answer
        case .gaps(let pieces):
            var answer = IdeaAnswer()
            answer.gaps = try await ask(Ask.gaps, pieces, for: SaidGaps.self).gaps.map { .init($0.piece, $0.missing.missing) }
            return answer
        case .same(let new, let known):
            let text = "Already there:\n\(Self.numbered(known))\n\nNew:\n\(Self.numbered(new))"
            var answer = IdeaAnswer()
            answer.pairs = try await ask(Ask.same, text, for: SaidPairs.self).pairs.map { .init($0.new, $0.known) }
            return answer
        case .chapters(let scenes):
            var answer = IdeaAnswer()
            answer.chapters = try await ask(Ask.chapters, scenes, for: SaidChapters.self).starts
            return answer
        }
    }

    private static func numbered(_ lines: [String]) -> String {
        lines.enumerated().map { "\($0.offset + 1). \($0.element.replacingOccurrences(of: "\n", with: " "))" }.joined(separator: "\n")
    }

    private func ask<Said: Generable>(_ instructions: String, _ lines: [String], for type: Said.Type) async throws -> Said {
        try await ask(instructions, Self.numbered(lines), for: type)
    }

    private func ask<Said: Generable>(_ instructions: String, _ text: String, for type: Said.Type) async throws -> Said {
        // A new session each time: nothing carries over from one question to the next.
        let session = LanguageModelSession(model: model, instructions: instructions)
        do {
            return try await session.respond(to: text, generating: type, options: options).content
        } catch {
            throw Self.problem(error)
        }
    }

    private static func problem(_ error: any Error) -> any Error {
        if error is CancellationError { return error }
        if #available(macOS 27.0, *) {
            if error is SystemLanguageModel.Error { return IdeaProblem.busy }
            guard let error = error as? LanguageModelError else { return IdeaProblem.unreadable }
            switch error {
            case .refusal, .guardrailViolation: return IdeaProblem.refused
            case .rateLimited, .timeout: return IdeaProblem.busy
            case .unsupportedLanguageOrLocale: return IdeaProblem.unsupportedLanguage
            case .contextSizeExceeded: return IdeaProblem.tooLong
            default: return IdeaProblem.failed
            }
        }
        return IdeaProblem.failed
    }
}
