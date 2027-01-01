import Foundation
import FoundationModels
import LanguageModels
import ProjectModel

/// Apple's on-device model. The text never leaves the Mac.
public struct AppleModel: LanguageModels.LanguageModel {
    private let model = SystemLanguageModel(useCase: .general, guardrails: .permissiveContentTransformations)
    private let isVaried: Bool

    /// - Parameter varied: picks among likely answers instead of always the likeliest, to see how firm an answer is.
    public init(varied: Bool = false) { isVaried = varied }

    /// A new system version may bring a new model, so its answers are asked for again.
    public var card: ModelCard {
        let system = ProcessInfo.processInfo.operatingSystemVersion
        return ModelCard(name: "apple-on-device", version: "\(system.majorVersion).\(system.minorVersion)")
    }

    public func problem(in language: LanguageTag?) -> ModelProblem? {
        switch model.availability {
        case .available: break
        case .unavailable(.deviceNotEligible): return .notThisMac
        case .unavailable(.appleIntelligenceNotEnabled): return .switchedOff
        case .unavailable(.modelNotReady): return .downloading
        case .unavailable: return .unavailable
        }
        return language.map { model.supportsLocale(Locale(identifier: $0.description)) } ?? true ? nil : .unsupportedLanguage
    }

    /// Asks for plain text. A typed answer would always go through Apple's stricter safety filter, whatever this app
    /// asks for, and that one stops ordinary fiction. A new session each time: nothing carries over.
    public func answer(_ question: ModelQuestion) async throws -> String {
        do {
            return try await LanguageModelSession(model: model, instructions: question.instructions).respond(
                to: question.text, options: GenerationOptions(samplingMode: isVaried ? nil : .greedy, maximumResponseTokens: question.mostTokens)
            ).content
        } catch {
            throw Self.problem(error)
        }
    }

    static func problem(_ error: any Error) -> any Error {
        if error is CancellationError || error is ModelProblem { return error }
        // macOS 27 still throws these.
        if let error = error as? LanguageModelSession.GenerationError {
            return switch error {
            case .refusal, .guardrailViolation: ModelProblem.refused
            case .rateLimited, .concurrentRequests, .assetsUnavailable: ModelProblem.unavailable
            case .unsupportedLanguageOrLocale: ModelProblem.unsupportedLanguage
            // The question was too long, or the answer ran past the room there is, usually by repeating itself.
            case .exceededContextWindowSize: ModelProblem.tooLong
            case .decodingFailure: ModelProblem.unreadable
            default: ModelProblem.failed
            }
        }
        if #available(macOS 27.0, *) {
            if error is SystemLanguageModel.Error { return ModelProblem.unavailable }
            if let error = error as? LanguageModelError {
                return switch error {
                case .refusal, .guardrailViolation: ModelProblem.refused
                case .rateLimited: ModelProblem.unavailable
                case .timeout: ModelProblem.tooSlow
                case .unsupportedLanguageOrLocale: ModelProblem.unsupportedLanguage
                case .contextSizeExceeded: ModelProblem.tooLong
                default: ModelProblem.failed
                }
            }
        }
        return ModelProblem.failed
    }
}

extension SharedModel {
    /// The one on this Mac. All open books and all jobs wait in the same line for it.
    public static let apple = SharedModel(AppleModel())
}
