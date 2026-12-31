@testable import AppleLanguageModel
import Foundation
import FoundationModels
import LanguageModels
import Testing

struct AppleModelTests {
    /// Written into the files of everybody who uses the app. Any other shape would have every book read again.
    @Test func itsNameInKeptAnswersStays() {
        let system = ProcessInfo.processInfo.operatingSystemVersion
        #expect(AppleModel().card.fingerprint(asking: "3") == "apple-on-device/3/\(system.majorVersion).\(system.minorVersion)")
    }

    @Test func aSafetyBlockIsARefusal() {
        func problem(_ error: any Error) -> ModelProblem? { AppleModel.problem(error) as? ModelProblem }
        let context = LanguageModelSession.GenerationError.Context(debugDescription: "May contain unsafe content")
        #expect(problem(LanguageModelSession.GenerationError.guardrailViolation(context)) == .refused)
        #expect(problem(LanguageModelSession.GenerationError.rateLimited(context)) == .unavailable)
        #expect(problem(LanguageModelSession.GenerationError.assetsUnavailable(context)) == .unavailable)
        #expect(problem(LanguageModelSession.GenerationError.unsupportedLanguageOrLocale(context)) == .unsupportedLanguage)
        #expect(problem(LanguageModelSession.GenerationError.exceededContextWindowSize(context)) == .tooLong)
        #expect(problem(LanguageModelSession.GenerationError.decodingFailure(context)) == .unreadable)
        #expect(problem(ModelProblem.refused) == .refused)
        #expect(problem(CocoaError(.fileNoSuchFile)) == .failed)
        #expect(AppleModel.problem(CancellationError()) is CancellationError)
    }
}
