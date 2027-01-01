import Foundation
import LanguageModels
import ProjectModel

/// What the author selected, as a model may get it: these words, a little around them, and the names in it. Nothing else of
/// the book is in here.
public struct SelectedWords: Hashable, Sendable {
    /// Why there is no help with a selection.
    public enum Unsuited: Error, Hashable, Sendable {
        /// Nothing is selected, or no words. There is no help with an empty place.
        case nothing
        /// More than a few sentences.
        case tooLong
        /// What is missing there is for the author to say.
        case hole
        /// A title, a name above somebody's lines, or something else that isn't running text.
        case notText
    }

    /// A few sentences. Longer ones would be a chapter rewritten.
    public static let mostSentences = 6, mostCharacters = 800
    /// So much is read before the words, and as much after them.
    static let around = 300

    /// The words in one paragraph.
    struct Part: Hashable, Sendable {
        var block: BlockID
        /// The whole paragraph. If it reads otherwise later, nothing is changed.
        var was: ExactString
        /// In UTF-16 units of the paragraph.
        var range: Range<Int>
        /// With signs for what the model doesn't see.
        var text: String
        /// What the signs stand for: a hole with its brackets, or a footnote or picture.
        var kept: [String: String]
        /// The words begin inside of something somebody says.
        var isInSpeech: Bool
    }

    public let section: SectionID
    public let language: LanguageTag
    let parts: [Part]
    /// As they go to the model.
    public let text: String
    public let before: String
    public let after: String
    /// Those of the book that are in the words or around them.
    public let names: [String]
    /// Every name in the book. They never go anywhere, and only help to see that nobody new comes in.
    let known: Set<String>

    /// A line that ends inside a paragraph, and the end of a paragraph.
    static let line: Character = "⏎", paragraph: Character = "¶"

    /// - Parameter names: every way people and places of the book are written.
    public init(_ range: Range<Int>, in id: SectionID, of project: Project, names: Set<String>) throws(Unsuited) {
        guard let section = project.sections[id], !range.isEmpty else { throw .nothing }
        var parts: [Part] = [], touched: [TextBlock] = []
        for (block, place) in section.blocks(touching: range) where !place.isEmpty {
            guard let start = section.position(of: block.id) else { continue }
            guard let words = Self.whole((place.lowerBound - start)..<(place.upperBound - start), in: block) else { continue }
            guard Self.kinds.contains(block.kind) else { throw .notText }
            parts.append(try Part(words, in: block))
            touched.append(block)
        }
        guard let first = parts.first, let last = parts.last else { throw .nothing }
        let text = parts.map(\.text).joined(separator: " \(Self.paragraph) ")
        guard parts.contains(where: \.hasWords) else { throw parts.contains { $0.text.contains("[") } ? .hole : .nothing }
        var sentences = 0
        text.enumerateSubstrings(in: text.startIndex..., options: [.bySentences, .substringNotRequired]) { _, _, _, _ in sentences += 1 }
        guard text.count <= Self.mostCharacters, sentences <= Self.mostSentences else { throw .tooLong }

        (self.section, self.parts, self.text, known) = (id, parts, text, names)
        language = touched[0].header.language ?? project.language(of: id)
        let blocks = section.blocks
        func read(_ block: TextBlock, _ range: Range<Int>? = nil) -> String {
            let units = Array(block.textToRead.utf16)
            return String(decoding: units[range ?? 0..<units.count], as: UTF16.self).replacing("\u{FFFC}", with: "…").replacing("\u{2028}", with: " ")
        }
        var before = read(touched[0], 0..<first.range.lowerBound), after = read(touched.last!, last.range.upperBound..<touched.last!.length)
        // At the edge of a paragraph the one beside it says more than nothing.
        if !before.contains(where: \.isLetter), let index = blocks.firstIndex(where: { $0.id == first.block }) {
            before = blocks[..<index].last { $0.plainText.contains(where: \.isLetter) }.map { read($0) + " " + before } ?? before
        }
        if !after.contains(where: \.isLetter), let index = blocks.firstIndex(where: { $0.id == last.block }) {
            after = blocks[(index + 1)...].first { $0.plainText.contains(where: \.isLetter) }.map { after + " " + read($0) } ?? after
        }
        (self.before, self.after) = (Self.near(before, isBefore: true), Self.near(after, isBefore: false))
        let all = [self.before, text, self.after].joined(separator: "\n")
        self.names = names.filter { !Quote.places(of: $0, in: all).isEmpty }.sorted()
    }

    /// Running text. A heading has words of its own, and the name above somebody's lines is a name.
    private static let kinds: Set<BlockKind> = [.paragraph, .quote, .epigraph, .letter, .verse, .action, .dialogue, .parenthetical, .stageDirection]

    /// What the help is called for these words, wherever it is offered.
    public static func title(for words: String) -> String {
        var count = 0
        words.enumerateSubstrings(in: words.startIndex..., options: [.byWords, .substringNotRequired]) { _, _, _, stop in
            count += 1
            stop = count > 1
        }
        return count == 1 ? "Another word" : "Another way to say this"
    }

    public var title: String { Self.title(for: text) }

    /// Whether the paragraphs still read as they did when the words were selected.
    public func isStill(in project: Project) -> Bool { parts.allSatisfy { part in project.sections[section]?.block(part.block)?.plainText == part.was.string } }

    /// All that the words and what is around them say. Nothing beyond it may come into a version.
    var given: String { ([before, text, after] + names).joined(separator: "\n") }

    /// The words without spaces at their ends, and no word or hole cut in two. Nil if there is nothing.
    private static func whole(_ range: Range<Int>, in block: TextBlock) -> Range<Int>? {
        let text = block.plainText as NSString
        var low = range.lowerBound, high = range.upperBound
        func isSpace(_ index: Int) -> Bool { Unicode.Scalar(text.character(at: index)).map(\.properties.isWhitespace) ?? false }
        while low < high, isSpace(low) { low += 1 }
        while low < high, isSpace(high - 1) { high -= 1 }
        guard low < high else { return nil }
        text.enumerateSubstrings(in: NSRange(location: 0, length: text.length), options: [.byWords, .substringNotRequired]) { _, word, _, _ in
            if word.location < low, word.upperBound > low { low = word.location }
            if word.location < high, word.upperBound > high { high = word.upperBound }
        }
        for hole in block.holes where hole.overlaps(low..<high) { (low, high) = (min(low, hole.lowerBound), max(high, hole.upperBound)) }
        return low..<high
    }

    /// Whole sentences next to the words, as many as there is room for.
    private static func near(_ text: String, isBefore: Bool) -> String {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count > around else { return text }
        var sentences: [Range<String.Index>] = []
        text.enumerateSubstrings(in: text.startIndex..., options: [.bySentences, .substringNotRequired]) { _, sentence, _, _ in sentences.append(sentence) }
        let found = isBefore ? sentences.first { text[$0.lowerBound...].count <= around }.map { text[$0.lowerBound...] }
            : sentences.last { text[..<$0.upperBound].count <= around }.map { text[..<$0.upperBound] }
        if let found { return found.trimmingCharacters(in: .whitespaces) }
        // One long sentence, up to a whole word.
        let cut = isBefore ? text.suffix(around).drop { !$0.isWhitespace } : Substring(text.prefix(around).reversed().drop { !$0.isWhitespace }.reversed().map(String.init).joined())
        return cut.trimmingCharacters(in: .whitespaces)
    }
}

extension SelectedWords.Part {
    fileprivate init(_ range: Range<Int>, in block: TextBlock) throws(SelectedWords.Unsuited) {
        let units = Array(block.plainText.utf16), whole = block.plainText
        // These have a meaning of their own in what is sent.
        if whole.contains(SelectedWords.line) || whole.contains(SelectedWords.paragraph) { throw .notText }
        // "[12]" can be the author's own.
        var number = (whole.matches(of: /\[(\d{1,6})\]/).compactMap { Int($0.output.1) }.max() ?? 0) + 1
        var text = "", kept: [String: String] = [:], position = range.lowerBound
        func words(to end: Int) { if position < end { text += String(decoding: units[position..<end], as: UTF16.self) } }
        func keep(_ piece: Range<Int>) {
            words(to: piece.lowerBound)
            text += "[\(number)]"
            kept["[\(number)]"] = String(decoding: units[piece], as: UTF16.self)
            (number, position) = (number + 1, piece.upperBound)
        }
        let holes = block.holes.filter { $0.overlaps(range) }
        for index in range where index >= position {
            if let hole = holes.first(where: { $0.lowerBound == index }) { keep(hole) } else if units[index] == 0xFFFC { keep(index..<index + 1) } else if units[index] == 0x2028 {
                words(to: index)
                text += " \(SelectedWords.line) "
                position = index + 1
            }
        }
        words(to: range.upperBound)
        self.init(
            block: block.id, was: ExactString(whole), range: range, text: text, kept: kept,
            isInSpeech: block.kind == .dialogue || Speech.isOpen(after: String(decoding: units[..<range.lowerBound], as: UTF16.self))
        )
    }

    /// Something besides signs.
    var hasWords: Bool { kept.keys.reduce(text) { $0.replacing($1, with: "") }.contains(where: \.isLetter) }
}
