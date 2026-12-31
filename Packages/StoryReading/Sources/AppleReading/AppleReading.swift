import AppleLanguageModel
import AskingNames
import AskingPhrases
import LanguageModels
import ProjectModel
import StoryReading

extension ReadingModel {
    /// Asks one model for everything the reading wants to know.
    public init(_ shared: SharedModel) {
        self.init(names: NameAsker(shared.model), phrases: PhraseAsker(shared.model), line: shared.line) { language in
            shared.model.problem(in: language).map { ModelState($0, language) } ?? .ready
        }
    }

    /// Apple's model on this Mac. The text never leaves it.
    public static var apple: ReadingModel { ReadingModel(.apple) }
}
