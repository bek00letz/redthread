import Foundation

/// How the words of a line look beside how they are stored.
///
/// The capitals of a name and the round brackets of an aside belong to the page, like the marks around a quote. The
/// project says "Ansgar", so search, renaming and the cards meet the name as it is. The writing page, paper, Word and
/// other apps all ask here, so they show the same.
public enum ShownWords: Hashable, Sendable {
    case asTyped, inCapitals, inBrackets
}

extension ProjectForm {
    public func shown(_ kind: BlockKind) -> ShownWords { element(kind)?.shown ?? .asTyped }

    /// The brackets the page puts around a line, or nil. There are none where the author typed them, or another app did.
    public func brackets(around block: TextBlock) -> (opening: String, closing: String)? {
        shown(block.kind) == .inBrackets && !Self.isInBrackets(block.plainText) ? ("(", ")") : nil
    }

    /// Everything the page puts around these paragraphs: the marks of a quote, and the brackets of an aside. Those close behind
    /// its last words or footnote, and before a picture at its end, which stands by itself.
    public func marks(around blocks: some Collection<TextBlock>, in language: LanguageTag) -> [QuotationMarks?] {
        var marks = QuotationMarks.around(blocks, in: language)
        for (index, block) in blocks.enumerated() where shown(block.kind) == .inBrackets {
            var place = 0, end: Int?
            for inline in block.inlines {
                place += inline.length
                switch inline {
                case .text(let words, _): if !words.string.allSatisfy(\.isWhitespace) { end = place }
                case .footnote: end = place
                default: break
                }
            }
            marks[index] = brackets(around: block).map { QuotationMarks(before: $0.opening, after: $0.closing, end: end ?? place) }
        }
        return marks
    }

    /// The capitals a line is shown in, or nil.
    /// - Parameter language: that of the words.
    public func capitals(_ kind: BlockKind, _ language: LanguageTag?) -> Capitals? { shown(kind) == .inCapitals ? Capitals(language) : nil }

    /// A paragraph as the page shows it, for wherever it goes with its looks and not with its places.
    public func shown(_ block: TextBlock, language: LanguageTag?) -> [Inline] {
        switch shown(block.kind) {
        case .asTyped: return block.inlines
        case .inCapitals:
            return block.inlines.map { inline in
                guard case .text(let text, let marks) = inline else { return inline }
                return .text(ExactString(Capitals(marks.language ?? block.header.language ?? language).of(text.string)), marks)
            }
        case .inBrackets:
            guard let (opening, closing) = brackets(around: block) else { return block.inlines }
            // They look like the words they stand at.
            func marks(_ inline: Inline?) -> Marks {
                guard case .text(_, var marks)? = inline else { return .none }
                marks.styles.remove(.notAHole)
                return marks
            }
            return [.text(ExactString(opening), marks(block.inlines.first))] + block.inlines + [.text(ExactString(closing), marks(block.inlines.last))]
        }
    }

    /// Words without the bracket they begin with, or else the one they end with.
    public static func removingBracket(from words: String) -> String {
        if let first = words.first, "(（".contains(first) { return String(words.dropFirst()) }
        if let last = words.last, ")）".contains(last) { return String(words.dropLast()) }
        return words
    }

    /// Whether the first bracket is closed by the last one.
    public static func isInBrackets(_ text: String) -> Bool {
        let text = text.trimmingCharacters(in: .whitespaces)
        guard let first = text.first, let last = text.last, "(（".contains(first), ")）".contains(last) else { return false }
        var depth = 0
        for (index, letter) in zip(text.indices, text) {
            if "(（".contains(letter) { depth += 1 }
            if ")）".contains(letter) { depth -= 1 }
            if depth == 0 { return text.index(after: index) == text.endIndex }
        }
        return false
    }

    /// Whether another bracket is still open at the end of these words, so that ")" closes that one.
    static func hasOpenBracket(_ text: String) -> Bool {
        text.reduce(0) { depth, letter in "(（".contains(letter) ? depth + 1 : ")）".contains(letter) ? max(0, depth - 1) : depth } > 0
    }

    /// One line that is always over at Return: what comes behind it is something else.
    func isOneLine(_ kind: BlockKind) -> Bool {
        isScript && [.sceneHeading, .cue, .parenthetical, .transition].contains(kind)
    }
}

/// The capital of every letter, one for one, so that each place in the words is the same place in what is shown. "ß"
/// would become two letters and stays as it is.
public struct Capitals {
    private let locale: Locale?

    /// - Parameter language: Turkish has its own capital for "i".
    public init(_ language: LanguageTag?) {
        let code = language.flatMap { Locale.Language(identifier: $0.name.string).languageCode?.identifier }
        locale = code.flatMap { ["tr", "az", "el", "lt"].contains($0) ? Locale(identifier: $0) : nil }
    }

    public func of(_ scalar: Unicode.Scalar) -> Unicode.Scalar {
        if scalar.isASCII, locale == nil || !"iI".unicodeScalars.contains(scalar) {
            return (0x61...0x7A).contains(scalar.value) ? Unicode.Scalar(scalar.value - 32) ?? scalar : scalar
        }
        let own = String(scalar), capital = locale.map { own.uppercased(with: $0) } ?? scalar.properties.uppercaseMapping
        let all = capital.unicodeScalars
        guard all.count == 1, let first = all.first, first.utf16.count == scalar.utf16.count else { return scalar }
        return first
    }

    public func of(_ text: String) -> String {
        var result = String.UnicodeScalarView()
        for scalar in text.unicodeScalars { result.append(of(scalar)) }
        return String(result)
    }
}
