import CryptoKit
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
    var lines: [Line]

    /// A paragraph, or a piece of one that is too long.
    struct Line: Hashable, Sendable {
        var block: BlockID
        /// Where it begins in the paragraph, in UTF-16 units.
        var start = 0
        var text: String
        var people: [[String]] = []
        var kind = BlockKind.paragraph

        /// As a model gets it. A cue is only a name on a line of its own, and without its style nobody could tell that this one
        /// says the lines below it. Quotes are looked for in `text`, so the signs never count as the book's.
        var shown: String {
            switch kind {
            case .cue: text + ":"
            case .parenthetical: text.hasPrefix("(") ? text : "(\(text))"
            default: text
            }
        }
        /// Said by whoever the cue above it names.
        var hasSpeakerAbove: Bool { kind == .dialogue || kind == .parenthetical }
    }
}

/// What a model said about ties. It belongs in the app's cache on this Mac, never in the project. It holds names and single
/// words, and of every quote only where it was and a fingerprint.
public struct TieCache: Codable, Hashable, Sendable {
    struct Found: Codable, Hashable, Sendable {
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
            // Where the same words stand twice, the place that names one of them is meant.
            let places = open.lines.flatMap { line in Quote.places(of: tie.quote, in: line.text).map { (line, $0) } }
            let named = places.first { line, _ in [one, two].contains { !Quote.places(of: $0.name, in: line.text).isEmpty } }
            guard let (line, range) = named ?? places.first else { continue }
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

    /// Without what was said of paragraphs that a newer answer is about.
    /// - Parameter parts: the book as it is cut now.
    mutating func drop(besides parts: [OpenTies]) {
        let answered = parts.filter { answers[$0.id] != nil }, current = Set(answered.map(\.id)), blocks = Set(answered.flatMap { $0.lines.map(\.block.description) })
        for (id, ties) in answers where !current.contains(id) {
            let left = ties.filter { !blocks.contains($0.block) }
            answers[id] = left.isEmpty ? nil : left
        }
    }
}

func fingerprint(_ parts: String...) -> String {
    SHA256.hash(data: Data(parts.joined(separator: "\u{0}").utf8)).map { String(format: "%02x", $0) }.joined()
}

// MARK: - Cutting

extension OpenTies {
    /// The book in parts that a model can take. A chapter is one of them if it fits.
    ///
    /// Where a long one is cut follows from the identities of its paragraphs and not from how many words came before, so a
    /// change in one paragraph leaves most of the other parts as they were. Each part begins with the end of the one before.
    static func parts(of pages: [Page], _ record: StoryRecord, for suggester: any TieSuggester) -> [OpenTies] {
        var result: [OpenTies] = [], at = 0
        // Some of it is for the names.
        let limit = max(suggester.room * 4 / 5, 200)
        while at < pages.count {
            let first = pages[at], end = pages[at...].firstIndex { $0.section != first.section || $0.source.tag != first.source.tag || $0.world != first.world } ?? pages.count
            let lines = pages[at..<end].flatMap { lines(of: $0, record, upTo: limit / 3) }
            for part in cut(lines, limit) {
                let people = named(in: part, upTo: suggester.room - limit)
                guard people.count > 1 else { continue }
                let passage = part.map { $0.shown.replacingOccurrences(of: "\u{FFFC}", with: "") }.joined(separator: "\n"), tag = first.source.tag
                let id = fingerprint(tag.description, passage, people.map { $0.joined(separator: "\n") }.joined(separator: "\n\n"), suggester.fingerprint)
                result.append(OpenTies(id: id, section: first.section, question: TieQuestion(passage: passage, people: people, language: tag), lines: part))
            }
            at = end
        }
        return result
    }

    private static func lines(of page: Page, _ record: StoryRecord, upTo limit: Int) -> [Line] {
        let text = page.source.block.textToRead
        let names = page.tokens.compactMap { token -> (range: Range<Int>, item: ItemID)? in
            guard let person = token.person, record.entity(person.item)?.isNamed == true else { return nil }
            return (token.range, person.item)
        }
        func line(_ range: Range<Int>) -> Line {
            let here = names.filter { range.contains($0.range) }
            let people = here.map(\.item).reduce(into: [ItemID]()) { if !$0.contains($1) { $0.append($1) } }
            return Line(block: page.block, start: range.lowerBound, text: text.words(at: range), people: people.map { item in
                here.filter { $0.item == item }.map { text.words(at: $0.range) }.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
            }, kind: page.kind)
        }
        guard text.utf8.count > limit else { return [line(0..<text.utf16.count)] }
        // A paragraph that is longer than a part has to be cut as well, between sentences.
        var pieces: [Range<Int>] = [], start = 0, end = 0
        text.enumerateSubstrings(in: text.startIndex..., options: [.bySentences, .substringNotRequired]) { _, _, range, _ in
            let last = range.upperBound.utf16Offset(in: text)
            if end > start, text.words(at: start..<last).utf8.count > limit { pieces.append(start..<end); start = end }
            end = last
        }
        if start < text.utf16.count { pieces.append(start..<text.utf16.count) }
        return pieces.map(line)
    }

    private static func cut(_ lines: [Line], _ limit: Int) -> [[Line]] {
        let sizes = lines.map { $0.shown.utf8.count + 1 }
        var parts: [[Line]] = [], start = 0
        while start < lines.count {
            var end = start, size = 0, half = start
            while end < lines.count, end == start || size + sizes[end] <= limit {
                size += sizes[end]
                end += 1
                if size < limit / 2 { half = end }
            }
            guard end < lines.count else { parts.append(Array(lines[start...])); break }
            let next = (min(half + 1, end)...end).min { order(lines[$0]) < order(lines[$1]) }!
            parts.append(Array(lines[start..<next]))
            // Whoever is "his sister" at the beginning of a part was named just before.
            var overlap = next, before = 0
            while overlap - 1 > start, next - overlap < 3, before + sizes[overlap - 1] <= limit / 8 { overlap -= 1; before += sizes[overlap] }
            // A speech that goes on takes the name of its speaker along, unless that is far above.
            var cue = overlap, above = 0
            while cue > start, lines[cue].hasSpeakerAbove, above <= limit / 8 { cue -= 1; above += sizes[cue] }
            start = cue > start && lines[cue].kind == .cue ? cue : overlap
        }
        return parts
    }

    /// Any order will do, as long as it has nothing to do with where a paragraph is.
    private static func order(_ line: Line) -> String { String(line.block.uuid.uuidString.reversed()) + "\(line.start)" }

    /// Everybody named in some lines, each with the ways they are written there. Those named most, if there are too many.
    private static func named(in lines: [Line], upTo limit: Int) -> [[String]] {
        var people: [(names: [String], count: Int)] = []
        for names in lines.flatMap(\.people) {
            if let index = people.firstIndex(where: { !Set($0.names).isDisjoint(with: names) }) {
                people[index].names += names.filter { !people[index].names.contains($0) }
                people[index].count += 1
            } else { people.append((names, 1)) }
        }
        var room = limit
        let kept = people.enumerated().sorted { ($1.element.count, $0.offset) < ($0.element.count, $1.offset) }.prefix { _, one in
            room -= one.names.reduce(2) { $0 + $1.utf8.count + 2 }
            return room >= 0
        }
        return kept.sorted { $0.offset < $1.offset }.map { $0.element.names.sorted { ($1.count, $0) < ($0.count, $1) } }
    }
}

// MARK: - Checking

extension TieCache {
    /// What was said, as far as the text still says it and it is clear who is meant. Asked anew at every reading, because the
    /// words may have changed and somebody may have turned out to be somebody else.
    func ties(_ finders: [Finder], _ record: StoryRecord) -> [Tie] {
        guard !answers.isEmpty else { return [] }
        let byBlock = Dictionary(finders.map { ($0.page.block.description, $0) }, uniquingKeysWith: { first, _ in first })
        var sections: [SectionID: [Page]] = [:]
        return answers.sorted { $0.key < $1.key }.flatMap(\.value).compactMap { found in
            guard let finder = byBlock[found.block], let range = finder.page.find(found) else { return nil }
            let page = finder.page
            // A dream, a question or a condition says nothing.
            guard let index = page.tokens.firstIndex(where: { $0.range.overlaps(range) }), finder.saying(at: index) != nil, let word = TieWord(found.tie) else { return nil }
            if sections[page.section] == nil { sections[page.section] = finders.map(\.page).filter { $0.section == page.section } }
            func who(_ name: String) -> ItemID? {
                for pages in [[page], sections[page.section]!] {
                    let called = pages.flatMap { page in page.tokens.compactMap(\.person).filter { page.text.words(at: $0.range) == name } }
                    if called.isEmpty { continue }
                    // Where two have the name, nobody knows which of them it was.
                    return called.allSatisfy { $0.isSure && $0.item == called[0].item } ? called[0].item : nil
                }
                return nil
            }
            guard let one = who(found.one), let two = who(found.two), one != two else { return nil }
            return Tie(
                word.isOfSecond ? two : one, word.isOfSecond ? one : two, word.relation, in: page.world, word: word.word, quotes: [page.passage(range)], basis: .model
            )
        }
    }
}

extension Page {
    /// Where the words are now: at the same place, or wherever the paragraph has them.
    fileprivate func find(_ found: TieCache.Found) -> Range<Int>? {
        let length = text.utf16.count
        return ([found.start] + tokens.map(\.range.lowerBound)).lazy.map { $0..<$0 + found.length }.first {
            $0.lowerBound >= 0 && $0.upperBound <= length && StoryFacts.fingerprint(text.words(at: $0)) == found.words
        }
    }
}
