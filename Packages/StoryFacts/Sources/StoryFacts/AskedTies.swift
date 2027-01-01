import Foundation
import LanguageModels
import ProjectModel
import StoryMemory

/// A chapter, or a part of a long one, and the people in it. The same words and people always make the same question, so an
/// answer can be kept until one of them changes.
public struct TieQuestion: Hashable, Sendable {
    public var passage: String
    /// Everybody known who is named there, with the ways they are written in it, the fullest first.
    public var people: [[String]]
    public var language: LanguageTag

    public init(passage: String, people: [[String]], language: LanguageTag) {
        (self.passage, self.people, self.language) = (passage, people, language)
    }
}

/// One line of an answer, as the model gave it: the first is the `tie` of the second. None of it is believed yet.
public struct SaidTie: Hashable, Sendable {
    public var one: String
    public var tie: String
    public var two: String
    public var quote: String

    public init(_ one: String, _ tie: String, _ two: String, quote: String) {
        (self.one, self.tie, self.two, self.quote) = (one, tie, two, quote)
    }
}

/// Whoever reads a chapter and says how its people are tied to each other, usually a language model. Tests use fakes. Problems
/// are thrown as `ModelProblem`.
public protocol TieSuggester: Sendable {
    /// Changes whenever the model or the way it is asked changes, so its answers are not taken for another's.
    var fingerprint: String { get }
    /// How long a passage with its people may be, in bytes.
    var room: Int { get }
    func ties(in question: TieQuestion) async throws -> [SaidTie]
    /// What `ties` asks, exactly as it goes.
    func questions(for question: TieQuestion) -> [ModelQuestion]
}

public extension TieSuggester {
    func questions(for question: TieQuestion) -> [ModelQuestion] {
        [ModelQuestion("", about: ([question.passage] + question.people.map { $0.joined(separator: ", ") }).joined(separator: "\n"), mostTokens: 0)]
    }
}

/// A part of the book nobody has been asked about yet, as it is now.
public struct OpenTies: Hashable, Sendable, Identifiable {
    /// The same for the same words, people, language and model.
    public var id: String
    public var section: SectionID
    public var question: TieQuestion
    var lines: [BookPart.Line]

    /// The parts of a book in which two people are named. Where only one is, nobody is tied to anybody.
    static func all(_ parts: [BookPart], for suggester: any TieSuggester) -> [OpenTies] {
        parts.filter { $0.people.count > 1 }.map { part in
            let passage = part.passage, people = part.people.map { $0.joined(separator: "\n") }.joined(separator: "\n\n")
            return OpenTies(
                id: fingerprint(part.language.description, passage, people, suggester.fingerprint), section: part.section,
                question: TieQuestion(passage: passage, people: part.people, language: part.language), lines: part.lines
            )
        }
    }
}

/// What a model said about ties. It belongs in the app's cache on this Mac, never in the project. It holds names and single
/// words, and of every quote only where it was and a fingerprint.
public struct TieCache: KeptAnswers, Codable, Hashable, Sendable {
    struct Found: KeptWords, Codable, Hashable, Sendable {
        var one: String
        var tie: String
        var two: String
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
    public mutating func bringBack(_ earlier: TieCache) { answers.merge(earlier.answers) { $1 } }

    /// Keeps what holds: both are people who were asked about, the tie is a word for one, and the quote stands in one place of
    /// the text. A word that is not on the list has to be the book's own.
    public mutating func keep(_ said: [SaidTie], about open: OpenTies) {
        let people = open.question.people
        func who(_ name: String) -> (person: Int, name: String)? {
            for (index, names) in people.enumerated() { if let name = names.first(where: { Quote.isSame($0, name) }) { return (index, name) } }
            return nil
        }
        var found: [Found] = []
        for tie in said {
            guard let one = who(tie.one), let two = who(tie.two), one.person != two.person, let word = TieWord(tie.tie),
                  word.isListed || Quote.find(tie.tie, in: tie.quote) != nil else { continue }
            guard let (line, range) = open.lines.place(of: tie.quote, naming: [one.name, two.name]) else { continue }
            let quote = String(line.text[range])
            // A name alone says nothing.
            if who(quote) != nil { continue }
            let new = Found(
                one: one.name, tie: tie.tie, two: two.name, block: line.block.description, start: line.start + range.lowerBound.utf16Offset(in: line.text),
                length: quote.utf16.count, words: fingerprint(quote)
            )
            if !found.contains(new) { found.append(new) }
        }
        answers[open.id] = found
    }
}

// MARK: - Checking

extension TieCache {
    /// What was said, as far as the text still says it and it is clear who is meant. Asked anew at every reading, because the
    /// words may have changed and somebody may have turned out to be somebody else.
    func ties(_ finders: [Finder], _ record: StoryRecord) -> [Tie] {
        guard !answers.isEmpty else { return [] }
        var text = KeptFinder(finders, record)
        return answers.sorted { $0.key < $1.key }.flatMap(\.value).compactMap { found in
            guard let (finder, range) = text.find(found) else { return nil }
            let page = finder.page
            // A dream, a question or a condition says nothing.
            guard let index = page.tokens.firstIndex(where: { $0.range.overlaps(range) }), finder.saying(at: index) != nil, let word = TieWord(found.tie),
                  let one = text.who(found.one, .person, on: page), let two = text.who(found.two, .person, on: page), one != two else { return nil }
            return Tie(
                word.isOfSecond ? two : one, word.isOfSecond ? one : two, word.relation, in: page.world, word: word.word, quotes: [page.passage(range)], basis: .model
            )
        }
    }
}
