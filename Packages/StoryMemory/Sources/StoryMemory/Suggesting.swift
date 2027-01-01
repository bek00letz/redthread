import Foundation
import LanguageModels
import ProjectModel

/// What a model says about one passage, exactly as it said it. Nothing here is believed until it is
/// found in the text, and a claim that two names are one person is never enough by itself.
public struct Suggestion: Codable, Hashable, Sendable {
    public enum Form: String, Codable, Hashable, Sendable {
        case name
        /// A title or role used in place of a name, such as "the captain".
        case title
        /// Someone only implied, such as "her father".
        case implied
    }

    public struct Name: Codable, Hashable, Sendable {
        public var written: String
        /// A model always says one or the other. Plain rules often can't.
        public var kind: FoundKind
        public var form: Form
        /// The fullest name the model thinks this person or place has.
        public var sameAs: String?

        public init(_ written: String, _ kind: EntityKind, form: Form = .name, sameAs: String? = nil) {
            self.init(written, as: .known(kind), form: form, sameAs: sameAs)
        }

        public init(_ written: String, as kind: FoundKind, form: Form = .name, sameAs: String? = nil) {
            self.written = written
            self.kind = kind
            self.form = form
            self.sameAs = sameAs
        }
    }

    public struct Inside: Codable, Hashable, Sendable {
        public var inner: String
        public var outer: String
        /// The words that say so.
        public var quote: String

        public init(_ inner: String, in outer: String, quote: String) {
            self.inner = inner
            self.outer = outer
            self.quote = quote
        }
    }

    public var names: [Name]
    public var inside: [Inside]
    /// Words it was asked about one by one, and said that they name nobody and no place. What it only left out is not here.
    public var notNames: [String]

    public init(names: [Name] = [], inside: [Inside] = [], notNames: [String] = []) {
        self.names = names
        self.inside = inside
        self.notNames = notNames
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        names = try container.decode([Name].self, forKey: .names)
        inside = try container.decode([Inside].self, forKey: .inside)
        // Older answers don't say.
        notNames = try container.decodeIfPresent([String].self, forKey: .notNames) ?? []
    }
}

/// A few paragraphs to read. It carries nothing about the rest of the project, so the same words always
/// give the same question and an answer can be kept until those words change. Nor does it say what plain rules
/// found: the answer has to be the model's own, or agreeing means nothing.
public struct SuggestionRequest: Hashable, Sendable {
    /// Usually one. A model that takes more at once gets several that follow each other.
    public var passages: [String]
    public var language: LanguageTag

    public init(passage: String, language: LanguageTag) { self.init(passages: [passage], language: language) }
    public init(passages: [String], language: LanguageTag) { (self.passages, self.language) = (passages, language) }

    /// All of it, as it stands in the book.
    public var passage: String { passages.joined(separator: "\n") }
}

/// Whoever names people and places, usually a language model. Tests use fakes and recorded answers. Problems are thrown as
/// `ModelProblem`.
public protocol NameSuggester: Sendable {
    /// Changes whenever the model or the way it is asked changes, so old answers are not reused.
    var fingerprint: String { get }
    /// About how many words it is asked about at once, where passages follow each other. 0 for one passage at a time.
    var wordsAtOnce: Int { get }
    func suggest(_ request: SuggestionRequest) async throws -> Suggestion
    /// What `suggest` asks, exactly as it goes, so that the author can be told before. What a later question takes from an earlier
    /// answer is guessed.
    func questions(for request: SuggestionRequest) -> [ModelQuestion]
}

public extension NameSuggester {
    var wordsAtOnce: Int { 0 }
    func questions(for request: SuggestionRequest) -> [ModelQuestion] { [ModelQuestion("", about: request.passage, mostTokens: 0)] }
}

/// A second reader, such as Draftline's engine. It can support or question a link between names.
/// It can never make one certain.
public protocol SecondOpinion: Sendable {
    func opinions(on texts: [WorldText]) async throws -> [NameOpinion]
}

public struct WorldText: Hashable, Sendable {
    public var world: WorldID
    public var language: LanguageTag
    public var paragraphs: [String]
}

public struct NameOpinion: Hashable, Sendable {
    public var world: WorldID
    public var first: String
    public var second: String
    public var areTheSame: Bool

    public init(world: WorldID, _ first: String, _ second: String, areTheSame: Bool) {
        self.world = world
        self.first = first
        self.second = second
        self.areTheSame = areTheSame
    }
}

/// Something the author said. Answers always win, and they name words and passages rather than anything
/// the reading worked out, so they still hold after a new reading. A later answer replaces an earlier one.
public enum AuthorAnswer: Hashable, Sendable {
    /// - Parameter firstStays: they go by the first name from now on. Otherwise by the fuller one of the two.
    case same(String, String, in: WorldID, firstStays: Bool = false)
    case different(String, String, in: WorldID)
    /// Everyone written this way in this world is one person, or one place. Like `same`, it settles every mention
    /// of the name at once, except those that look like something else, such as "the Marta" or "Rose petals".
    case onlyOne(String, in: WorldID)
    case notAName(String, in: WorldID)
    case kind(String, EntityKind, in: WorldID)
    /// These words mean this person or place. A new identity makes a new one, which is how two people share a name.
    case mention(Passage, is: ItemID)
    case inside(String, String, in: WorldID)
    case notInside(String, String, in: WorldID)
}
