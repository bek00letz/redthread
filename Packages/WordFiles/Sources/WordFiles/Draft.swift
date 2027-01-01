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
    /// What gave it its level, when nothing else says that it is a heading.
    var levelFrom: String?
    var hasAutomaticNumber = false
    var startsPage = false
    /// A line drawn across the page instead of text.
    var isRule = false
    var marks: [Mark] = []
    /// A title, a quote or an item of a list stays in one piece, whatever lines are in it.
    var isOnePiece = false

    var isBlank: Bool { block.isBlank && !isRule }

    /// The same with its empty lines as paragraphs of their own, as if Return had made them. ⇧Return is there for a new line
    /// that is no new paragraph, so that stays one. But with nothing on it, it is an empty line like any other.
    var withEmptyLinesApart: [DraftParagraph] {
        let lines = block.lines
        guard lines.contains(where: \.isBlank), lines.count > 1, !isOnePiece || !block.isBlank else { return [self] }
        let first = lines.firstIndex { !$0.isBlank } ?? 0, last = lines.lastIndex { !$0.isBlank } ?? 0
        var result: [DraftParagraph] = []
        for (index, line) in lines.enumerated() {
            let isInside = isOnePiece && index > first && index <= last
            let goesOn = index > 0 && !line.isBlank && !lines[index - 1].isBlank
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

/// Pages and others give the text itself a level of the outline, so every paragraph would be a chapter. Whatever most of a book is
/// written in is its text, and no title, whatever level it has. A style that is called a heading is always one.
enum TextLevels {
    static func found(in drafts: [DraftParagraph]) -> Set<String> {
        var all = 0, letters: [String: Int] = [:], asText: [String: Int] = [:]
        for draft in drafts where !draft.isBlank {
            let words = draft.block.plain.trimmingCharacters(in: .whitespacesAndNewlines), count = words.utf16.count
            all += count
            guard let from = draft.levelFrom else { continue }
            letters[from, default: 0] += count
            if readsLikeText(words) { asText[from, default: 0] += count }
        }
        // A plan that is nothing but titles has no text either, and keeps them.
        return Set(letters.filter { from, count in count * 2 > all && asText[from, default: 0] * 2 > count }.keys)
    }

    private static func readsLikeText(_ words: String) -> Bool {
        if words.utf16.count > 100 { return true }
        let end = words.reversed().first { !"”“\"’'»«)".contains($0) }
        return end.map { ".!?…。！？".contains($0) } ?? false
    }
}
