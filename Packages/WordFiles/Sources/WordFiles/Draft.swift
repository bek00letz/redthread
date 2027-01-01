import Foundation
import ProjectModel

// Text on its way in. Languages are absolute here ("this is Romanian"), because what they have to differ from
// is only known once the sections are.

struct DraftText: Hashable, Sendable {
    var text: String
    var styles: Set<InlineStyle> = []
    var language: LanguageTag?
    var link: String?

    func hasSameMarks(as other: DraftText) -> Bool {
        styles == other.styles && language == other.language && link == other.link
    }
}

struct DraftPicture: Hashable, Sendable {
    var asset: AssetName
    /// The number the file gives it, so a caption can find its picture.
    var number: Int?
    var placement: PicturePlacement = .inText
    var alternativeText = ""
    var caption: [DraftBlock] = []
}

indirect enum DraftInline: Hashable, Sendable {
    case text(DraftText)
    case note([DraftBlock])
    case picture(DraftPicture)

    var isText: Bool { if case .text = self { true } else { false } }
}

struct DraftBlock: Hashable, Sendable {
    var kind: BlockKind = .paragraph
    var level: Int?
    /// The language of the paragraph itself, which matters when it has no words.
    var language: LanguageTag?
    var inlines: [DraftInline] = []

    /// The words alone, without notes and pictures.
    var plain: String {
        inlines.reduce(into: "") { result, inline in if case .text(let run) = inline { result += run.text } }
    }

    /// Nothing but spaces and signs that can't be seen.
    var isBlank: Bool {
        inlines.allSatisfy { inline in
            if case .text(let run) = inline { run.text.unicodeScalars.allSatisfy(\.isUnseen) } else { false }
        }
    }

    /// The lines of it, as line breaks divide them.
    var lines: [DraftBlock] {
        var empty = self
        empty.inlines = []
        var result = [empty]
        for inline in inlines {
            guard case .text(let run) = inline, run.text.contains("\u{2028}") else {
                result[result.count - 1].inlines.append(inline)
                continue
            }
            for (index, words) in run.text.split(separator: "\u{2028}", omittingEmptySubsequences: false).enumerated() {
                if index > 0 { result.append(empty) }
                var piece = run
                piece.text = String(words)
                result[result.count - 1].append(piece)
            }
        }
        return result
    }

    fileprivate var lastLanguage: LanguageTag? { if case .text(let run)? = inlines.last { run.language } else { nil } }

    mutating func append(_ run: DraftText) {
        guard !run.text.isEmpty else { return }
        if case .text(var last)? = inlines.last, last.hasSameMarks(as: run) {
            // Taken out first, so the text can grow in place.
            inlines.removeLast()
            last.text += run.text
            inlines.append(.text(last))
        } else {
            inlines.append(.text(run))
        }
    }

    /// Adds a caption to the picture with this number, or to the last picture. False if there is none.
    mutating func addCaption(_ caption: DraftBlock, picture number: Int?) -> Bool {
        if let number {
            for index in inlines.indices {
                guard case .picture(var picture) = inlines[index] else { continue }
                if picture.number == number {
                    picture.caption.append(caption)
                    inlines[index] = .picture(picture)
                    return true
                }
                for inner in picture.caption.indices where picture.caption[inner].addCaption(caption, picture: number) {
                    inlines[index] = .picture(picture)
                    return true
                }
            }
        }
        for index in inlines.indices.reversed() {
            guard case .picture(var picture) = inlines[index] else { continue }
            picture.caption.append(caption)
            inlines[index] = .picture(picture)
            return true
        }
        return false
    }
}

/// A paragraph with everything about it that may say how the book is divided.
struct DraftParagraph: Hashable, Sendable {
    var block = DraftBlock()
    var role = StyleRole.plain
    var styleName = ""
    /// 1 is the largest.
    var headingLevel: Int?
    var hasAutomaticNumber = false
    var startsPage = false
    /// A line drawn across the page instead of text.
    var isRule = false
    var marks: [Mark] = []
    /// What a reader that knows only its looks says about its line breaks.
    var lineBreak = LineBreak.line

    var isBlank: Bool { block.isBlank && !isRule }

    /// What a line break in the middle of it looks like where it was written.
    enum LineBreak: Hashable, Sendable {
        /// The same as a new paragraph, because those have neither a gap nor an indent there.
        case paragraph
        /// A new line, which can be told from a new paragraph.
        case line
        /// It belongs to a title, a quote or a list, which stays in one piece.
        case inOnePiece
    }

    /// Everything here that looks like a paragraph of its own, as one. ⇧Return makes a line that can look exactly like a
    /// new paragraph, or like an empty line. Nobody who wrote it so could see a difference, and here there would be one.
    func cut(_ lineBreak: LineBreak) -> [DraftParagraph] {
        let lines = block.lines
        guard lines.count > 1, lineBreak != .inOnePiece || !block.isBlank else { return [self] }
        let first = lines.firstIndex { !$0.isBlank } ?? 0, last = lines.lastIndex { !$0.isBlank } ?? 0
        var result: [DraftParagraph] = []
        for (index, line) in lines.enumerated() {
            let isInside = lineBreak == .inOnePiece && index > first && index <= last
            let goesOn = lineBreak == .line && index > 0 && !line.isBlank && !lines[index - 1].isBlank
            if isInside || goesOn {
                let end = result.count - 1
                result[end].block.append(DraftText(text: "\u{2028}", language: result[end].block.lastLanguage))
                for inline in line.inlines {
                    if case .text(let run) = inline { result[end].block.append(run) } else { result[end].block.inlines.append(inline) }
                }
                continue
            }
            var piece = self
            piece.block = line
            if line.isBlank {
                piece.role = .plain
                piece.headingLevel = nil
                piece.block.kind = .paragraph
                piece.block.level = nil
            }
            if index > 0 {
                piece.marks = []
                piece.startsPage = false
            }
            result.append(piece)
        }
        return result
    }
}

extension Unicode.Scalar {
    /// A space, or a sign that only tells a program something, such as where a line may be divided.
    fileprivate var isUnseen: Bool { properties.isWhitespace || properties.isDefaultIgnorableCodePoint }
}
