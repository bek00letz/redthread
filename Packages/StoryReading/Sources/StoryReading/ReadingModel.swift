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
    /// An answer may take so much longer than Apple's model needs, because this one may have to be loaded first and is slower.
    public var extraTime: Duration

    public init(
        line: ModelLine = ModelLine(), waitsForAuthor: Bool = false, extraTime: Duration = .zero, state: @escaping @Sendable (LanguageTag) -> ModelState = { _ in .ready }
    ) {
        (self.line, self.waitsForAuthor, self.extraTime, self.state) = (line, waitsForAuthor, extraTime, state)
    }
}

/// What a model is asked for. Each may have a model of its own, and goes on when another's is gone.
public enum ReadingJob: String, Codable, CaseIterable, Hashable, Sendable {
    /// Who and where is in the book, and what kind of thing a short phrase says. Everything else is built on it.
    case names
    /// Who is what to whom, chapter by chapter.
    case ties
    /// What the text says about people and places, chapter by chapter.
    case facts
}

/// Language models as the reading needs them: something that names people and places, something that sorts phrases, something
/// that reads whole chapters, and whether they can be used. Another model is another value of this type.
public struct ReadingModel: Sendable {
    /// Nil if the author wants no model for this. What one said earlier still holds.
    public var names: (any NameSuggester)?
    public var phrases: (any PhraseSorter)?
    /// Something that says how the people of a chapter are tied to each other. Nil unless this model was found to be good at it:
    /// every wrong tie is a question the author has to answer. Tools/WhoIsWho/ties.py measures that.
    public var ties: (any TieSuggester)?
    /// Something that says what a chapter tells about its people and places. Apple's was tried and is poor at it (docs/FACTS.md).
    public var facts: (any FactSuggester)?
    private var each: [ReadingJob: ModelAccess]

    /// How the model for a job may be asked.
    public func access(for job: ReadingJob) -> ModelAccess { each[job] ?? ModelAccess { _ in .none } }

    /// A model for each job. Nobody does a job that isn't there.
    public init(_ parts: [ReadingJob: ReadingModel]) {
        (names, phrases) = (parts[.names]?.names, parts[.names]?.phrases)
        (ties, facts) = (parts[.ties]?.ties, parts[.facts]?.facts)
        each = Dictionary(uniqueKeysWithValues: parts.map { ($0, $1.access(for: $0)) })
    }

    /// One model for all it is given something for.
    public init(
        names: (any NameSuggester)?, phrases: (any PhraseSorter)?, ties: (any TieSuggester)? = nil, facts: (any FactSuggester)? = nil, access: ModelAccess
    ) {
        (self.names, self.phrases, self.ties, self.facts) = (names, phrases, ties, facts)
        each = Dictionary(uniqueKeysWithValues: ReadingJob.allCases.map { ($0, access) })
    }

    public init(
        names: any NameSuggester, phrases: any PhraseSorter, ties: (any TieSuggester)? = nil, facts: (any FactSuggester)? = nil, line: ModelLine = ModelLine(),
        state: @escaping @Sendable (LanguageTag) -> ModelState = { _ in .ready }
    ) {
        self.init(names: names, phrases: phrases, ties: ties, facts: facts, access: ModelAccess(line: line, state: state))
    }
}
