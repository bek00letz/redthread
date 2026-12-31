import LanguageModels
import ProjectModel
import StoryMemory

/// A phrase whose kind the words alone don't show, such as "had a plan". It carries nothing about the rest of the
/// project, so the same words always get the same answer.
public struct PhraseQuestion: Hashable, Sendable {
    public var phrase: String
    public var about: EntityKind
    public var language: LanguageTag

    public init(phrase: String, about: EntityKind, language: LanguageTag) {
        self.phrase = phrase
        self.about = about
        self.language = language
    }
}

/// A language model that says what kind of thing a phrase is. It never sees whose it is and adds no words of its own.
/// Tests use fakes and recorded answers. Problems are thrown as `ModelProblem`.
public protocol PhraseSorter: Sendable {
    /// Changes whenever the model or the way it is asked changes, so old answers are not reused.
    var fingerprint: String { get }
    /// One of the words in `KindRow.means`, the name of a kind, or anything else for a phrase that fits none.
    func sort(_ question: PhraseQuestion) async throws -> String
    /// What `sort` asks, exactly as it goes.
    func questions(for question: PhraseQuestion) -> [ModelQuestion]
}

public extension PhraseSorter {
    func questions(for question: PhraseQuestion) -> [ModelQuestion] { [ModelQuestion("", about: question.phrase, mostTokens: 0)] }
}

/// What earlier readings left behind. It belongs in the app's cache on this Mac, never in the project.
/// Losing it costs time, not facts.
public struct FactCache: Codable, Hashable, Sendable {
    /// The word for the kind of each phrase, by a fingerprint of the question. The same words are never asked about twice.
    var answers: [String: String] = [:]
    /// Which sorter gave them.
    public internal(set) var sorter = ""
    /// What another sorter said, for phrases this one wasn't asked about yet. Nil if there is nothing.
    var older: [String: String]?

    public init() {}

    /// Another sorter is asked again, and this is what it said earlier. What it wasn't asked about keeps the answers from here.
    public mutating func bringBack(_ earlier: FactCache) {
        let here = answers.merging(older ?? [:]) { first, _ in first }
        self = earlier
        older = here.isEmpty ? nil : here
    }

    /// Keeps what the model said about a phrase.
    public mutating func keep(_ answer: String, about phrase: OpenPhrase) { answers[Self.key(phrase.question)] = answer }

    static func key(_ question: PhraseQuestion) -> String {
        fingerprint(question.language.description, question.about.rawValue, question.phrase)
    }
}

extension [KindRow] {
    /// The kind an answer means: the name of a kind or one of the words that explain it. Anything else is no fact.
    func kind(_ answer: String, about: EntityKind) -> FactKind? {
        let said = Self.plain(answer)
        guard said.count > 2 else { return nil }
        return first { row in
            row.about == about && ([row.kind.name.string] + row.means.split(separator: ",").map(String.init)).contains { means in
                let means = Self.plain(means)
                return means == said || means == said + "s" || means + "s" == said
            }
        }?.kind
    }

    private static func plain(_ text: String) -> String {
        var words = text.lowercased().split { !$0.isLetter }.map(String.init)
        if ["a", "an", "the"].contains(words.first) { words.removeFirst() }
        return words.joined(separator: " ")
    }
}
