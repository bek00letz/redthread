import Foundation
import LanguageModels
import ProjectModel
import StoryMemory

/// A chapter, or a part of a long one, and everybody and every place in it. The same words and names always make the same
/// question, so an answer can be kept until one of them changes.
public struct FactQuestion: Hashable, Sendable {
    public var passage: String
    /// Everybody known who is named there, with the ways they are written in it, the fullest first.
    public var people: [[String]]
    public var places: [[String]]
    public var language: LanguageTag

    public init(passage: String, people: [[String]], places: [[String]], language: LanguageTag) {
        (self.passage, self.people, self.places, self.language) = (passage, people, places, language)
    }
}

/// One line of an answer, as the model gave it. None of it is believed yet.
public struct SaidFact: Hashable, Sendable {
    public var about: String
    public var kind: String
    public var quote: String
    /// The words that show who "he" or "I" is, where the sentence doesn't name them.
    public var shownBy: String?

    public init(_ about: String, _ kind: String, quote: String, shownBy: String? = nil) {
        (self.about, self.kind, self.quote, self.shownBy) = (about, kind, quote, shownBy)
    }
}

/// Whoever reads a chapter and says what it tells about its people and places, usually a language model. Tests use fakes.
/// Problems are thrown as `ModelProblem`.
public protocol FactSuggester: Sendable {
    /// Changes whenever the model or the way it is asked changes, so its answers are not taken for another's.
    var fingerprint: String { get }
    /// How long a passage with its names may be, in bytes.
    var room: Int { get }
    func facts(in question: FactQuestion) async throws -> [SaidFact]
    /// What `facts` asks, exactly as it goes.
    func questions(for question: FactQuestion) -> [ModelQuestion]
}

public extension FactSuggester {
    func questions(for question: FactQuestion) -> [ModelQuestion] {
        let names = (question.people + question.places).map { $0.joined(separator: ", ") }
        return [ModelQuestion("", about: ([question.passage] + names).joined(separator: "\n"), mostTokens: 0)]
    }
}

/// A part of the book nobody has been asked about yet, as it is now.
public struct OpenFacts: Hashable, Sendable, Identifiable {
    /// The same for the same words, names, language and model.
    public var id: String
    public var section: SectionID
    public var question: FactQuestion
    var lines: [BookPart.Line]
    var kinds: [KindRow]

    /// The parts of a book in which anybody or any place is named.
    static func all(_ parts: [BookPart], for suggester: any FactSuggester, _ kinds: [KindRow]) -> [OpenFacts] {
        parts.filter { !$0.people.isEmpty || !$0.places.isEmpty }.map { part in
            let passage = part.passage
            func list(_ names: [[String]]) -> String { names.map { $0.joined(separator: "\n") }.joined(separator: "\n\n") }
            return OpenFacts(
                id: fingerprint("facts", part.language.description, passage, list(part.people), list(part.places), suggester.fingerprint), section: part.section,
                question: FactQuestion(passage: passage, people: part.people, places: part.places, language: part.language), lines: part.lines, kinds: kinds
            )
        }
    }
}

extension [KindRow] {
    /// What a model that reads chapters is asked about. How people are tied to each other is a question of its own.
    public var asked: [KindRow] { filter { $0.kind != .ties } }
}

/// What a model said about people and places. It belongs in the app's cache on this Mac, never in the project. It holds names and
/// kinds, and of every quote only where it was and a fingerprint.
public struct SaidFactCache: KeptAnswers, Codable, Hashable, Sendable {
    struct Found: KeptWords, Codable, Hashable, Sendable {
        var name: String
        var isPlace: Bool
        var kind: String
        var block: String
        var start: Int
        var length: Int
        var words: String
    }

    /// By the identity of the question.
    var answers: [String: [Found]] = [:]

    public init() {}

    /// Takes what another model said earlier as well. What is about the same words goes as soon as the one that is asked now
    /// has said something about them.
    public mutating func bringBack(_ earlier: SaidFactCache) { answers.merge(earlier.answers) { $1 } }

    /// Keeps what holds: it is about somebody or somewhere on the list, in a kind that is one of theirs, the quote stands in the text,
    /// and if its sentence doesn't name who it is about, other words of the text do.
    public mutating func keep(_ said: [SaidFact], about open: OpenFacts) {
        let kinds = open.kinds.asked
        func who(_ name: String) -> (names: [String], kind: EntityKind, name: String)? {
            for (all, kind) in [(open.question.people, EntityKind.person), (open.question.places, .place)] {
                for names in all { if let name = names.first(where: { Quote.isSame($0, name) }) { return (names, kind, name) } }
            }
            return nil
        }
        func isNamed(_ names: [String], in text: some StringProtocol) -> Bool { names.contains { !Quote.places(of: $0, in: String(text)).isEmpty } }
        var found: [Found] = []
        for fact in said {
            guard let one = who(fact.about), let kind = kinds.kind(fact.kind, about: one.kind), let (line, range) = open.lines.place(of: fact.quote, naming: one.names)
            else { continue }
            let quote = String(line.text[range])
            // A name alone says nothing.
            if who(quote) != nil { continue }
            if !isNamed(one.names, in: line.text[line.text.sentences(around: range)]) {
                // "He" and "I" are only somebody if the book shows who.
                guard let shown = fact.shownBy, isNamed(one.names, in: shown), open.lines.contains(where: { Quote.find(shown, in: $0.text) != nil }) else { continue }
            }
            let new = Found(
                name: one.name, isPlace: one.kind == .place, kind: kind.name.string, block: line.block.description,
                start: line.start + range.lowerBound.utf16Offset(in: line.text), length: quote.utf16.count, words: fingerprint(quote)
            )
            if !found.contains(new) { found.append(new) }
        }
        answers[open.id] = found
    }

    /// What was said, as far as it is still clear who is meant and the words are there. What they are worth is for `FactReader` to
    /// say, as with everything that somebody else read.
    func facts(_ finders: [Finder], _ record: StoryRecord) -> [ReadFacts.One] {
        guard !answers.isEmpty else { return [] }
        var text = KeptFinder(finders, record)
        return answers.sorted { $0.key < $1.key }.flatMap(\.value).compactMap { found in
            guard let (finder, range) = text.find(found), let who = text.who(found.name, found.isPlace ? .place : .person, on: finder.page) else { return nil }
            return .init(about: who, FactKind(name: ExactString(found.kind)), finder.page.passage(range))
        }
    }
}

extension String {
    /// The whole sentences that some words of it are in.
    fileprivate func sentences(around words: Range<Index>) -> Range<Index> {
        var all = words
        enumerateSubstrings(in: startIndex..., options: [.bySentences, .substringNotRequired]) { _, sentence, _, _ in
            if sentence.overlaps(words) { all = min(all.lowerBound, sentence.lowerBound)..<max(all.upperBound, sentence.upperBound) }
        }
        return all
    }
}
