import Foundation
import Synchronization

/// The marks a quote has around it. They are part of how a quote looks, and never part of its text.
///
/// This is the one answer to which marks go where, for the page, for Word files and for print.
public struct QuotationMarks: Hashable, Sendable {
    /// Stands at the beginning of the paragraph.
    public var before: String?
    /// Stands after `end`.
    public var after: String?
    /// Where the words end, in UTF-16 units: before the footnotes and spaces that close the paragraph.
    public var end: Int

    public init(before: String?, after: String?, end: Int) {
        self.before = before
        self.after = after
        self.end = end
    }

    /// - Parameters:
    ///   - blocks: paragraphs that follow each other on the page. Neighbouring quotes are one quotation.
    ///   - language: that of the text around them.
    /// - Returns: for each paragraph its marks, or nil if it has none.
    public static func around(_ blocks: some Collection<TextBlock>, in language: LanguageTag) -> [QuotationMarks?] {
        var result: [QuotationMarks?] = []
        result.reserveCapacity(blocks.count)
        var rest = blocks[...]
        while let first = rest.first {
            guard first.kind == .quote else {
                result.append(nil)
                rest = rest.dropFirst()
                continue
            }
            let quotation = rest.prefix { $0.kind == .quote }
            result += marks(quotation.map(Paragraph.init), QuotationStyle.of(first.spoken ?? first.header.language ?? language))
            rest = rest.dropFirst(quotation.count)
        }
        return result
    }

    /// Words without the mark they begin with, or else the one they end with, and without the space that belongs to it.
    public static func removingMark(from words: String) -> String {
        func isPart(_ letter: Character) -> Bool { Paragraph.isMark(letter) || letter == "\u{A0}" }
        let rest = words.drop(while: isPart)
        if rest.startIndex != words.startIndex { return String(rest) }
        return String(words[..<(words.lastIndex { !isPart($0) }.map(words.index(after:)) ?? words.startIndex)])
    }

    private static func marks(_ paragraphs: [Paragraph], _ style: QuotationStyle) -> [QuotationMarks?] {
        // A paragraph without words has none, so the last one with words closes the quotation.
        let written = paragraphs.indices.filter { !paragraphs[$0].isBlank }
        guard let first = written.first, let last = written.last else { return paragraphs.map { _ in nil } }

        let opens = paragraphs[first].opening, closes = paragraphs[last].closing
        var isTyped = opens == .left && closes == .left
        // An apostrophe looks like a single mark. It counts only if there is one at each end.
        if opens == .maybe, closes == .maybe { isTyped = true }
        if isTyped, first != last || opens == .maybe { return paragraphs.map { _ in nil } }

        let isClosed = closes == .left || closes == .whole
        // Speech at the very edge of a quote brings its own marks. Two alike side by side can't be read.
        let touches = (!isClosed && style.outer.touches(paragraphs[last].last)) || written.contains { index in
            let paragraph = paragraphs[index]
            return paragraph.opening != .left && paragraph.opening != .whole && style.outer.touches(paragraph.first)
                && (index == first || style.continuing != .nothing)
        }
        let pair = touches ? style.inner : style.outer

        return paragraphs.indices.map { index in
            let paragraph = paragraphs[index]
            if paragraph.isBlank { return nil }
            let before: String? = if paragraph.opening == .left || paragraph.opening == .whole {
                nil
            } else if index == first {
                pair.opening
            } else {
                switch style.continuing {
                case .opening: pair.opening
                case .closing: pair.closing.trimmingCharacters(in: .whitespaces)
                case .nothing: nil
                }
            }
            let after = index == last && !isClosed ? pair.closing : nil
            return before == nil && after == nil ? nil : QuotationMarks(before: before, after: after, end: paragraph.end)
        }
    }
}

/// How a language quotes.
struct QuotationStyle: Sendable {
    struct Pair: Sendable {
        /// With the space some languages put inside.
        var opening: String, closing: String

        func touches(_ letter: Character?) -> Bool {
            guard let letter else { return false }
            return opening.contains(letter) || closing.contains(letter)
        }
    }

    /// What a paragraph begins with if the quotation began in an earlier one.
    enum Continuing: Sendable { case opening, closing, nothing }

    var outer: Pair, inner: Pair
    var continuing: Continuing

    private static let known = Mutex<[LanguageTag: QuotationStyle]>([:])

    static func of(_ language: LanguageTag) -> QuotationStyle {
        known.withLock { known in
            if let style = known[language] { return style }
            let style = QuotationStyle(language)
            known[language] = style
            return style
        }
    }

    /// The system knows the marks of every language. It does not know how they are used over several paragraphs.
    private init(_ language: LanguageTag) {
        let locale = Locale(identifier: language.name.string)
        let code = locale.language.languageCode?.identifier
        // French sets its marks apart with a space that never breaks. Swiss French does not.
        let space = code == "fr" && locale.region?.identifier != "CH" ? "\u{A0}" : ""
        func pair(_ opening: String?, _ closing: String?, _ usual: (String, String)) -> Pair {
            guard let opening, let closing, !opening.isEmpty, !closing.isEmpty else { return Pair(opening: usual.0, closing: usual.1) }
            return opening == "«" ? Pair(opening: opening + space, closing: space + closing) : Pair(opening: opening, closing: closing)
        }
        outer = pair(locale.quotationBeginDelimiter, locale.quotationEndDelimiter, ("“", "”"))
        inner = pair(locale.alternateQuotationBeginDelimiter, locale.alternateQuotationEndDelimiter, ("‘", "’"))
        // Some languages use the same marks inside as outside.
        if inner.opening == outer.opening { inner = outer.opening == "“" ? Pair(opening: "‘", closing: "’") : Pair(opening: "“", closing: "”") }
        continuing = switch code {
        case "es": .closing
        case "ru", "uk", "be": .nothing
        default: .opening
        }
    }
}

/// What the author typed at the edges of one paragraph.
private struct Paragraph {
    enum Edge {
        /// No mark, or one that belongs to speech inside the paragraph.
        case none
        /// A mark whose other half is not in this paragraph.
        case left
        /// The marks go around the whole paragraph.
        case whole
        /// A single mark without its other half, which may be an apostrophe.
        case maybe
    }

    var isBlank = true
    var first: Character?, last: Character?
    var end = 0
    var opening = Edge.none, closing = Edge.none

    init(_ block: TextBlock) {
        // This runs for every quote of a chapter at every key, so only the edges are looked at if they hold no mark.
        let text = block.plainText
        func isAside(_ letter: Character) -> Bool { letter == "\u{FFFC}" || letter.isWhitespace }
        guard let start = text.firstIndex(where: { !isAside($0) }), let stop = text.lastIndex(where: { !isAside($0) }) else { return }
        isBlank = false
        first = text[start]
        last = text[stop]
        end = block.length - text[text.index(after: stop)...].utf16.count

        guard Self.isMark(text[start]) || Self.isMark(text[stop]) else { return }
        let letters = Array(text[start...stop])
        opening = Self.edge(letters, Self.closers)
        closing = Self.edge(letters.reversed(), Self.openers)
        // A lone mark is the beginning of a quotation somebody is typing, not the end of one.
        if letters.count == 1, opening == .left { (closing, last) = (.none, nil) }
    }

    /// For each mark that can begin a quotation, those that can end it. Languages disagree, so there are several.
    private static let closers: [Character: Set<Character>] = [
        "“": ["”", "“"], "„": ["“", "”"], "”": ["”"], "\"": ["\""], "«": ["»"], "»": ["«", "»"],
        "「": ["」"], "『": ["』"], "‘": ["’", "‘"], "‚": ["‘", "’"], "’": ["’"], "'": ["'"], "‹": ["›"], "›": ["‹", "›"],
    ]
    /// The same table, read from the end.
    private static let openers = closers.reduce(into: [Character: Set<Character>]()) { result, entry in
        for closer in entry.value { result[closer, default: []].insert(entry.key) }
    }
    static func isMark(_ letter: Character) -> Bool { closers[letter] != nil || openers[letter] != nil }

    private static let singles: Set<Character> = ["‘", "’", "‚", "'", "‹", "›"]

    /// What the mark at the beginning of these letters is. Read backwards, the one at the end.
    private static func edge(_ letters: [Character], _ partners: [Character: Set<Character>]) -> Edge {
        guard let mark = letters.first, let ends = partners[mark] else { return .none }
        let isSingle = singles.contains(mark)
        var depth = 1
        for index in letters.indices.dropFirst() {
            let letter = letters[index]
            if ends.contains(letter) {
                // In "don't" it is an apostrophe, and in Hebrew a straight mark can stand inside a short form.
                let isInWord = (isSingle || mark == "\"") && letters[index - 1].isLetter && index + 1 < letters.count && letters[index + 1].isLetter
                if isInWord { continue }
                depth -= 1
                if depth == 0 { return index == letters.count - 1 ? .whole : .none }
            } else if letter == mark {
                depth += 1
            }
        }
        return isSingle ? .maybe : .left
    }
}

extension TextBlock {
    /// The language all its words are marked as, if they are.
    fileprivate var spoken: LanguageTag? {
        var found: LanguageTag?
        for case .text(let text, let marks) in inlines where !text.string.allSatisfy(\.isWhitespace) {
            guard let language = marks.language, found == nil || found == language else { return nil }
            found = language
        }
        return found
    }
}
