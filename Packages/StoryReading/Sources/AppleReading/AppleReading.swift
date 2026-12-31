import AppleLanguageModel
import AskingNames
import AskingPhrases
import AskingTies
import LanguageModels
import ProjectModel
import StoryReading

extension ReadingModel {
    /// Asks one model for everything the reading wants to know.
    /// - Parameter asksForTies: only for a model that was measured, as `ties` says.
    public init(_ shared: SharedModel, asksForTies: Bool = false) {
        self.init(names: NameAsker(shared.model), phrases: PhraseAsker(shared.model), ties: asksForTies ? TieAsker(shared.model) : nil, line: shared.line) { language in
            shared.model.problem(in: language).map { ModelState($0, language) } ?? .ready
        }
    }

    /// Apple's model on this Mac. The text never leaves it.
    public static var apple: ReadingModel { ReadingModel(.apple) }
}
