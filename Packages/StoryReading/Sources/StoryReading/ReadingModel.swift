import LanguageModels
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

    /// What keeps a model from being asked at all.
    public init(_ problem: ModelProblem, _ language: LanguageTag) {
        self = switch problem {
        case .noModel: .none
        case .notThisMac: .notOnThisMac
        case .switchedOff: .switchedOff
        case .downloading: .downloading
        case .unsupportedLanguage: .unknownLanguage(language)
        case .unavailable, .refused, .tooLong, .tooSlow, .unreadable, .failed, .notAsked: .busy
        }
    }
}

/// How a model may be asked.
public struct ModelAccess: Sendable {
    /// Where the reading waits for its turn. Everything that asks the same model has to share it.
    public var line: ModelLine
    /// Asked before every question, away from the main thread, so it has to be quick.
    public var state: @Sendable (LanguageTag) -> ModelState
    /// Each question costs the author something, or leaves this Mac. So reading begins only when they say so, and a question
    /// that is under way is finished also while they write.
    public var waitsForAuthor: Bool

    public init(line: ModelLine = ModelLine(), waitsForAuthor: Bool = false, state: @escaping @Sendable (LanguageTag) -> ModelState = { _ in .ready }) {
        (self.line, self.waitsForAuthor, self.state) = (line, waitsForAuthor, state)
    }
}

/// Language models as the reading needs them: something that names people and places, something that sorts phrases, and
/// whether they can be used. Another model is another value of this type.
public struct ReadingModel: Sendable {
    /// Nil if the author wants no model for this. What one said earlier still holds.
    public var names: (any NameSuggester)?
    public var phrases: (any PhraseSorter)?
    /// Something that says how the people of a chapter are tied to each other. Nil unless this model was found to be good at it:
    /// every wrong tie is a question the author has to answer. Tools/WhoIsWho/ties.py measures that.
    public var ties: (any TieSuggester)?
    /// For names and phrases.
    public var access: ModelAccess
    /// For ties, which another model may be asked for.
    public var tiesAccess: ModelAccess

    /// One model for names and another for ties. Either may be nil.
    public init(names: ReadingModel?, ties: ReadingModel?) {
        (self.names, phrases, access) = (names?.names, names?.phrases, names?.access ?? ModelAccess { _ in .none })
        (self.ties, tiesAccess) = (ties?.ties, ties?.tiesAccess ?? ModelAccess { _ in .none })
    }

    public init(
        names: any NameSuggester, phrases: any PhraseSorter, ties: (any TieSuggester)? = nil, access: ModelAccess
    ) {
        (self.names, self.phrases, self.ties, self.access, tiesAccess) = (names, phrases, ties, access, access)
    }

    public init(
        names: any NameSuggester, phrases: any PhraseSorter, ties: (any TieSuggester)? = nil, line: ModelLine = ModelLine(),
        state: @escaping @Sendable (LanguageTag) -> ModelState = { _ in .ready }
    ) {
        self.init(names: names, phrases: phrases, ties: ties, access: ModelAccess(line: line, state: state))
    }
}
