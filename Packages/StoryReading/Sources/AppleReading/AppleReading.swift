import AppleSorter
import AppleSuggester
import Foundation
import FoundationModels
import ProjectModel
import StoryReading

extension ReadingModel {
    /// Apple's model on this Mac. The text never leaves it.
    public static var apple: ReadingModel {
        let model = SystemLanguageModel(useCase: .general, guardrails: .permissiveContentTransformations)
        return ReadingModel(names: AppleSuggester(), phrases: AppleSorter()) { language in
            switch model.availability {
            case .available: model.supportsLocale(Locale(identifier: language.description)) ? .ready : .unknownLanguage(language)
            case .unavailable(.deviceNotEligible): .notOnThisMac
            case .unavailable(.appleIntelligenceNotEnabled): .switchedOff
            case .unavailable(.modelNotReady): .downloading
            case .unavailable: .busy
            }
        }
    }
}
