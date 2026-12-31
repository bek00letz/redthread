import ProjectModel
import StoryFacts
import StoryMemory

/// Whether a model helps with the reading, in one value a screen can turn into a sentence. Whatever it says, the
/// plain search goes on.
public enum ModelState: Hashable, Sendable {
    case ready
    /// This app was given none.
    case none
    /// This Mac can't run it.
    case notOnThisMac
    case switchedOff
    /// macOS is still fetching it.
    case downloading
    /// It is there and turns questions away just now.
    case busy
    /// It doesn't know the language of the book.
    case unknownLanguage(LanguageTag)
    /// It is there, and answers late, not at all, or with errors.
    case notAnswering
}

/// A language model as the reading needs it: something that names people and places, something that sorts phrases, and
/// whether they can be used. Another model is another value of this type.
public struct ReadingModel: Sendable {
    public var names: any NameSuggester
    public var phrases: any PhraseSorter
    /// Asked before every question, away from the main thread, so it has to be quick.
    public var state: @Sendable (LanguageTag) -> ModelState

    public init(
        names: any NameSuggester, phrases: any PhraseSorter, state: @escaping @Sendable (LanguageTag) -> ModelState = { _ in .ready }
    ) {
        self.names = names
        self.phrases = phrases
        self.state = state
    }
}
