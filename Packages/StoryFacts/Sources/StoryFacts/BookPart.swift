import CryptoKit
import Foundation
import LanguageModels
import ProjectModel
import StoryMemory

/// A chapter, or a part of a long one, as it goes to whoever reads it, with everybody and every place named in it. Everything
/// that is asked about whole chapters is cut here, so that the same words are always cut the same way.
struct BookPart: Hashable, Sendable {
    var section: SectionID
    var language: LanguageTag
    var lines: [Line]
    /// With the ways they are written in it, the fullest first.
    var people: [[String]]
    var places: [[String]]

    var passage: String { lines.map { $0.shown.replacingOccurrences(of: "\u{FFFC}", with: "") }.joined(separator: "\n") }

    /// A paragraph, or a piece of one that is too long.
    struct Line: Hashable, Sendable {
        var block: BlockID
        /// Where it begins in the paragraph, in UTF-16 units.
        var start = 0
        var text: String
        var people: [[String]] = []
        var places: [[String]] = []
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

func fingerprint(_ parts: String...) -> String {
    SHA256.hash(data: Data(parts.joined(separator: "\u{0}").utf8)).map { String(format: "%02x", $0) }.joined()
}

// MARK: - Cutting

extension BookPart {
    /// The book in parts that a model can take. A chapter is one of them if it fits.
    ///
    /// Where a long one is cut follows from the identities of its paragraphs and not from how many words came before, so a
    /// change in one paragraph leaves most of the other parts as they were. Each part begins with the end of the one before.
    /// - Parameter room: how long a passage with its names may be, in bytes.
    static func parts(of pages: [Page], _ record: StoryRecord, room: Int) -> [BookPart] {
        var result: [BookPart] = [], at = 0
        // Some of it is for the names.
        let limit = max(room * 4 / 5, 200)
        while at < pages.count {
            let first = pages[at], end = pages[at...].firstIndex { $0.section != first.section || $0.source.tag != first.source.tag || $0.world != first.world } ?? pages.count
            let lines = pages[at..<end].flatMap { lines(of: $0, record, upTo: limit / 3) }
            for lines in cut(lines, limit) {
                var left = room - limit
                let people = named(lines.flatMap(\.people), &left), places = named(lines.flatMap(\.places), &left)
                result.append(BookPart(section: first.section, language: first.source.tag, lines: lines, people: people, places: places))
            }
            at = end
        }
        return result
    }

    private static func lines(of page: Page, _ record: StoryRecord, upTo limit: Int) -> [Line] {
        let text = page.source.block.textToRead
        // "The kitchen" is as good a name for a room as any. "The doctor" may be somebody else tomorrow.
        let people = page.tokens.compactMap { token in token.person.flatMap { record.entity($0.item)?.isNamed == true ? (token.range, $0.item) : nil } }
        let places = page.tokens.compactMap { token in token.place.map { (token.range, $0.item) } }
        func written(_ names: [(range: Range<Int>, item: ItemID)], in range: Range<Int>) -> [[String]] {
            let here = names.filter { range.contains($0.range) }
            return here.map(\.item).reduce(into: [ItemID]()) { if !$0.contains($1) { $0.append($1) } }.map { item in
                here.filter { $0.item == item }.map { text.words(at: $0.range) }.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
            }
        }
        func line(_ range: Range<Int>) -> Line {
            Line(block: page.block, start: range.lowerBound, text: text.words(at: range), people: written(people, in: range), places: written(places, in: range), kind: page.kind)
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
    private static func named(_ all: [[String]], _ room: inout Int) -> [[String]] {
        var found: [(names: [String], count: Int)] = []
        for names in all {
            if let index = found.firstIndex(where: { !Set($0.names).isDisjoint(with: names) }) {
                found[index].names += names.filter { !found[index].names.contains($0) }
                found[index].count += 1
            } else { found.append((names, 1)) }
        }
        var left = room
        let kept = found.enumerated().sorted { ($1.element.count, $0.offset) < ($0.element.count, $1.offset) }.prefix { _, one in
            left -= one.names.reduce(2) { $0 + $1.utf8.count + 2 }
            return left >= 0
        }
        room = max(left, 0)
        return kept.sorted { $0.offset < $1.offset }.map { $0.element.names.sorted { ($1.count, $0) < ($0.count, $1) } }
    }
}

// MARK: - Answers

/// Where some words of the book were, without the words.
protocol KeptWords {
    var block: String { get }
    /// In UTF-16 units.
    var start: Int { get }
    var length: Int { get }
    /// Their fingerprint.
    var words: String { get }
}

/// What came of asking about parts, by the identity of the question. An answer stays until a newer one is about the same paragraphs.
protocol KeptAnswers {
    associatedtype Found: KeptWords
    var answers: [String: [Found]] { get set }
}

extension KeptAnswers {
    /// Without what was said of paragraphs that a newer answer is about.
    /// - Parameter parts: the book as it is cut now.
    mutating func drop(besides parts: [(id: String, lines: [BookPart.Line])]) {
        let answered = parts.filter { answers[$0.id] != nil }, current = Set(answered.map(\.id)), blocks = Set(answered.flatMap { $0.lines.map(\.block.description) })
        for (id, found) in answers where !current.contains(id) {
            let left = found.filter { !blocks.contains($0.block) }
            answers[id] = left.isEmpty ? nil : left
        }
    }
}

extension [BookPart.Line] {
    /// Where the words of an answer stand. If they do more than once, the place that names one of those they are about is meant.
    func place(of quote: String, naming names: [String]) -> (line: BookPart.Line, range: Range<String.Index>)? {
        let places = flatMap { line in Quote.places(of: quote, in: line.text).map { (line, $0) } }
        return places.first { line, _ in names.contains { !Quote.places(of: $0, in: line.text).isEmpty } } ?? places.first
    }
}

/// Finds again what was kept, in the text as it is now.
struct KeptFinder {
    let finders: [Finder]
    let record: StoryRecord
    private let byBlock: [String: Finder]
    private var sections: [SectionID: [Page]] = [:]

    init(_ finders: [Finder], _ record: StoryRecord) {
        (self.finders, self.record) = (finders, record)
        byBlock = Dictionary(finders.map { ($0.page.block.description, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Where the words are now: at the same place, or wherever the paragraph has them.
    func find(_ kept: some KeptWords) -> (finder: Finder, range: Range<Int>)? {
        guard let finder = byBlock[kept.block] else { return nil }
        let page = finder.page, length = page.text.utf16.count
        return ([kept.start] + page.tokens.map(\.range.lowerBound)).lazy.map { $0..<$0 + kept.length }.first {
            $0.lowerBound >= 0 && $0.upperBound <= length && fingerprint(page.text.words(at: $0)) == kept.words
        }.map { (finder, $0) }
    }

    /// Who or what place is called that on a page, or else in its chapter. Where two have the name, nobody knows which of them it was.
    mutating func who(_ name: String, _ kind: EntityKind, on page: Page) -> ItemID? {
        if sections[page.section] == nil { sections[page.section] = finders.map(\.page).filter { $0.section == page.section } }
        for pages in [[page], sections[page.section]!] {
            let called = pages.flatMap { page in page.tokens.compactMap { kind == .person ? $0.person : $0.place }.filter { page.text.words(at: $0.range) == name } }
            if called.isEmpty { continue }
            guard let sure = called.first(where: \.isSure)?.item, called.allSatisfy({ $0.item == sure }) else { return nil }
            // At the beginning of a sentence a name may be another word, and is still nobody else's.
            return called.allSatisfy(\.isSure) || record.whoMayBeMeant(by: sure) == [sure] ? sure : nil
        }
        return nil
    }
}
