import AppleLanguageModel
import AskingFacts
import AskingNames
import AskingPhrases
import AskingTies
import LanguageModels
import ProjectModel
import StoryReading

extension ReadingModel {
    /// Asks one model for what the reading wants to know.
    /// - Parameter jobs: more than names only for a model that was found good at them, as `ties` and `facts` say.
    /// - Parameter waitsForAuthor: for a model that is paid or online, as `ModelAccess` says.
    /// - Parameter extraTime: as `ModelAccess` says.
    public init(_ shared: SharedModel, for jobs: Set<ReadingJob> = [.names], waitsForAuthor: Bool = false, extraTime: Duration = .zero) {
        let access = ModelAccess(line: shared.line, waitsForAuthor: waitsForAuthor, extraTime: extraTime) { language in
            shared.model.problem(in: language).map { ModelState($0, language) } ?? .ready
        }
        self.init(
            names: jobs.contains(.names) ? NameAsker(shared.model) : nil, phrases: jobs.contains(.names) ? PhraseAsker(shared.model) : nil,
            ties: jobs.contains(.ties) ? TieAsker(shared.model) : nil, facts: jobs.contains(.facts) ? FactAsker(shared.model) : nil, access: access
        )
    }

    /// Apple's model on this Mac. The text never leaves it.
    public static var apple: ReadingModel { ReadingModel(.apple) }
}
