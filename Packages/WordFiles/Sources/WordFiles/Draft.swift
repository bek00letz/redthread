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

    /// Nothing but spaces.
    var isBlank: Bool {
        inlines.allSatisfy { inline in
            if case .text(let run) = inline { run.text.allSatisfy(\.isWhitespace) } else { false }
        }
    }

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

    var isBlank: Bool { block.isBlank && !isRule }
}
