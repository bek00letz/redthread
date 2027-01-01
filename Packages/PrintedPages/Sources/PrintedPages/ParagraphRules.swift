import Foundation
import ProjectModel

/// How one paragraph follows another: whether its first line is set in, and how much room there is above it.
/// Pages and e-books both ask this.
package struct ParagraphRules {
    package struct Place {
        /// The kind it looks like. Not its own where the app doesn't know that, or a section has a look of its own.
        package var kind: BlockKind
        package var look: PageDesign.Look
        /// How far the first line is set in, in points.
        package var indent = 0.0
        /// Empty lines above it.
        package var above = 0.0

        package init(kind: BlockKind, look: PageDesign.Look) { (self.kind, self.look) = (kind, look) }
    }

    private let design: PageDesign
    /// Everything in the middle, as on a title page.
    package var isCentred = false
    /// What an ordinary paragraph looks like here, where that isn't as in the rest of the book.
    package var usual: BlockKind?
    /// The next paragraph is the first of a chapter or scene.
    package private(set) var startsPiece = true
    private var previous: PageDesign.Look?, previousKind: BlockKind?
    /// What the source of a motto looks like, for the style sheet of an e-book. No paragraph of a project has this kind.
    package static let source: BlockKind = "source"
    private var isInSource = false

    package init(_ design: PageDesign) { self.design = design }

    /// The words of a motto were made a motto, a quote or a verse, and this ordinary paragraph below them was not: that is
    /// whom or what it is from. If all of it is ordinary, nobody knows which line that would be, and it is all set alike.
    private func isSource(_ block: TextBlock) -> Bool {
        usual == .epigraph && block.kind == .paragraph && (isInSource || [.epigraph, .quote, .verse].contains(previousKind))
    }

    package func place(_ block: TextBlock) -> Place {
        if isSource(block) {
            var place = Place(kind: Self.source, look: design.source)
            place.above = isInSource ? 0 : design.source.before
            return place
        }
        let own = block.kind, kind = own == .paragraph ? usual ?? own : design.looks[own] == nil ? .paragraph : own
        let look = design.look(kind, level: block.header.level), isSame = previousKind == own
        var place = Place(kind: kind, look: look)
        switch design.paragraphs {
        case .indented(let width, let always):
            // Books don't set in what begins a chapter, a scene, a quote or what follows a heading.
            let begins = startsPiece || previous?.staysWithNext == true || !isSame && own != .paragraph
            if !look.isPlain, !isCentred, always || !begins { place.indent = width }
        case .gap(let lines):
            if isSame, !look.isPlain { place.above = lines }
        }
        // Where two such rooms meet, there is the larger one.
        if !isSame { place.above = max(place.above, previous?.after ?? 0) }
        if !startsPiece, !isSame || look.staysWithNext && previous?.staysWithNext == true { place.above = max(place.above, look.before) }
        // What somebody says and how they say it is one speech.
        if let previousKind, look.joins.contains(previousKind) { place.above = 0 }
        return place
    }

    /// The paragraph is there, and the next one follows it.
    package mutating func passed(_ block: TextBlock, _ place: Place) {
        (previous, previousKind, startsPiece, isInSource) = (place.look, block.kind, false, isSource(block))
    }

    /// There was nothing but pictures in it. Text below a picture under the title still begins the chapter.
    package mutating func passedPictures() {
        if !startsPiece { (previous, previousKind, isInSource) = (PageDesign.Look(), nil, false) }
    }

    package mutating func beginPiece() { (startsPiece, previous, previousKind, isInSource) = (true, nil, nil, false) }
}

extension TextBlock {
    /// What a reader of a paragraph comes across, one after the other.
    package enum Piece {
        /// Put there by the app: the marks around a quote.
        case sign(String)
        /// - Parameter at: where the words stand in the paragraph.
        case words(String, Marks, at: Int)
        case footnote(Footnote)
        case picture(Picture)
        case unknown

        /// Something that needs a line. Text goes on below a picture, and spaces alone don't.
        package var hasLetters: Bool {
            switch self {
            case .words(let words, _, _): !words.allSatisfy(\.isWhitespace)
            case .footnote: true
            case .sign, .picture, .unknown: false
            }
        }
    }

    /// The same as this form shows it: a name of a script stands in capitals. Every letter keeps its place.
    /// - Parameter language: that of the paragraph.
    package func pieces(_ quotation: QuotationMarks?, in form: ProjectForm, _ language: LanguageTag) -> [Piece] {
        guard form.shown(kind) == .inCapitals else { return pieces(quotation) }
        return pieces(quotation).map { piece in
            guard case .words(let words, let marks, let place) = piece, let capitals = form.capitals(kind, marks.language ?? language) else { return piece }
            return .words(capitals.of(words), marks, at: place)
        }
    }

    package func pieces(_ quotation: QuotationMarks?) -> [Piece] {
        var result: [Piece] = quotation?.before.map { [.sign($0)] } ?? [], closing = quotation?.after, position = 0
        let end = quotation?.end ?? 0
        for inline in inlines {
            if let mark = closing, position >= end {
                result.append(.sign(mark))
                closing = nil
            }
            switch inline {
            case .text(let words, let marks):
                let words = words.string
                if let mark = closing, end < position + words.utf16.count {
                    let cut = String.Index(utf16Offset: end - position, in: words)
                    result += [.words(String(words[..<cut]), marks, at: position), .sign(mark), .words(String(words[cut...]), marks, at: end)]
                    closing = nil
                } else {
                    result.append(.words(words, marks, at: position))
                }
            case .footnote(let footnote): result.append(.footnote(footnote))
            case .picture(let picture): result.append(.picture(picture))
            case .unknown: result.append(.unknown)
            }
            position += inline.length
        }
        if let closing { result.append(.sign(closing)) }
        return result
    }
}

/// What becomes of a character of the author's.
package enum Letter {
    case itself, lineBreak, wideSpace, nothing

    package init(_ scalar: Unicode.Scalar) {
        self = switch scalar {
        // A line break of any kind is one.
        case "\n", "\r", "\u{B}", "\u{C}", "\u{85}", "\u{2028}", "\u{2029}": .lineBreak
        case "\t": .wideSpace
        case "\u{FFFC}", "\u{0}"..."\u{1F}", "\u{7F}"..."\u{9F}", "\u{FFFE}", "\u{FFFF}": .nothing
        default: .itself
        }
    }
}

extension Picture {
    /// It stands alone, after the paragraph it belongs to, and so doesn't part its words.
    /// - Parameter isShown: false if its file is gone.
    package func isPlate(isShown: Bool) -> Bool { isShown && [.fullPage, .spread].contains(placement) }
    /// The words before it end above, and those after it go on below. Not where there is nothing to see.
    package func partsWords(isShown: Bool) -> Bool { !isPlate(isShown: isShown) && (isShown || !caption.isEmpty) }
}

extension PageDesign {
    /// The most a picture in the text may take.
    package func room(for picture: Picture) -> Size {
        picture.placement == .ornament ? Size(width: textWidth / 2, height: leading * tallestOrnament) : Size(width: textWidth, height: textHeight * tallestPicture)
    }
}
