import Foundation

extension InlineStyle {
    /// On an opening bracket: the author said it is an ordinary one, and nothing is missing here.
    ///
    /// It is a mark on the bracket and no decision, so whether something is a hole follows from the paragraph alone. It
    /// goes wherever the bracket goes, and leaves with it. No other letter can carry it (`TextBlock.canonical`).
    public static let notAHole: InlineStyle = "not-a-hole"

    /// Whether the author ever sees it as a look of the text.
    public var isLook: Bool { self != .notAHole }
}

/// A place the author left open: what is missing, in brackets of their own. "She wore [what kind of coat]."
///
/// Nothing is stored about it. The brackets are the author's characters, so a hole survives Word, copying, versions and
/// older programs, and brackets from anywhere become holes by themselves.
public enum Hole {
    static let openers: Set<UInt16> = [0x5B, 0xFF3B], closers: Set<UInt16> = [0x5D, 0xFF3D]

    /// The holes in a paragraph's text, with their brackets, in reading order and never inside each other.
    ///
    /// - Parameters:
    ///   - text: in UTF-16, one unit for each element.
    ///   - isOrdinary: whether the author said the bracket at a position is no hole.
    static func ranges(in text: [UInt16], kind: BlockKind, isOrdinary: (Int) -> Bool) -> [Range<Int>] {
        var open: [Int] = [], found: [Range<Int>] = []
        for (index, unit) in text.enumerated() {
            if openers.contains(unit) {
                open.append(index)
            } else if closers.contains(unit), let start = open.popLast() {
                let range = start..<index + 1
                guard !isOrdinary(start), says(text[start + 1..<index]) else { continue }
                // In a script a direction may stand in brackets as a whole. That is how directions are written.
                if directions.contains(kind), text[..<start].allSatisfy(isBlank), text[(index + 1)...].allSatisfy(isBlank) { continue }
                // Brackets inside a hole are part of what is missing.
                found.removeAll { $0.lowerBound > start }
                found.append(range)
            }
        }
        return found
    }

    private static let directions: Set<BlockKind> = [.stageDirection, .parenthetical]

    private static func isBlank(_ unit: UInt16) -> Bool {
        unit == 0xFFFC || Unicode.Scalar(unit).map(\.properties.isWhitespace) ?? false
    }

    /// Whether anything stands in the brackets that somebody could be missing. "[12]" and "[3, 5–7]" point at a list of
    /// sources, and "[ ]" says nothing.
    private static func says(_ words: ArraySlice<UInt16>) -> Bool {
        let words = words.filter { !isBlank($0) }
        guard !words.isEmpty else { return false }
        let text = String(decoding: words, as: UTF16.self).unicodeScalars
        let isReference = text.allSatisfy { $0.properties.generalCategory == .decimalNumber || ",;.:-–—".unicodeScalars.contains($0) }
            && text.contains { $0.properties.generalCategory == .decimalNumber }
        return !isReference
    }
}

extension TextBlock {
    /// Where the holes are, with their brackets, in UTF-16 units. Not those in its footnotes and captions.
    public var holes: [Range<Int>] {
        guard mayHaveHoles else { return [] }
        let (text, ordinary) = bracketed
        return Hole.ranges(in: text, kind: kind, isOrdinary: ordinary.contains)
    }

    /// What would be a hole if the author had not said otherwise.
    public var ordinaryBrackets: [Range<Int>] {
        guard inlines.contains(where: Self.isOrdinaryBracket) else { return [] }
        let (text, ordinary) = bracketed
        return Hole.ranges(in: text, kind: kind) { _ in false }.filter { ordinary.contains($0.lowerBound) }
    }

    private var bracketed: (text: [UInt16], ordinary: Set<Int>) {
        var text: [UInt16] = [], ordinary: Set<Int> = []
        for inline in inlines {
            guard case .text(let words, let marks) = inline else {
                text.append(0xFFFC)
                continue
            }
            let start = text.count
            text += words.string.utf16
            if marks.styles.contains(.notAHole) { ordinary.formUnion(start..<text.count) }
        }
        return (text, ordinary)
    }

    /// Most paragraphs have no bracket, and this is asked at every key.
    private var mayHaveHoles: Bool {
        inlines.contains { inline in
            guard case .text(let text, _) = inline else { return false }
            // Both closing brackets, as they are written in UTF-8.
            var string = text.string
            return string.withUTF8 { bytes in
                bytes.indices.contains { bytes[$0] == 0x5D || bytes[$0] == 0xBD && $0 > 1 && bytes[$0 - 1] == 0xBC && bytes[$0 - 2] == 0xEF }
            }
        }
    }

    /// `plainText` for whoever reads the story: a hole says nothing about it, so its letters stand there as if they were
    /// a footnote. Every position is the same as in `plainText`.
    public var textToRead: String {
        let holes = holes
        guard !holes.isEmpty else { return plainText }
        var units = Array(plainText.utf16)
        for hole in holes { units.replaceSubrange(hole, with: repeatElement(0xFFFC, count: hole.count)) }
        return String(decoding: units, as: UTF16.self)
    }

    /// The pieces without those in a hole.
    var inlinesOutsideHoles: [Inline] {
        let holes = holes
        guard !holes.isEmpty else { return inlines }
        var kept: [Inline] = [], start = 0
        for hole in holes {
            kept += slice(start..<hole.lowerBound)
            start = hole.upperBound
        }
        return kept + slice(start..<length)
    }

    /// Only an opening bracket can be an ordinary one. Whatever else was given the mark, for example by an older program
    /// that continued it while somebody typed, loses it here.
    static func withoutStrayMarks(_ inline: Inline) -> [Inline] {
        guard isOrdinaryBracket(inline), case .text(let text, let marks) = inline else { return [inline] }
        var plain = marks
        plain.styles.remove(.notAHole)
        var result: [Inline] = [], piece = String.UnicodeScalarView(), isBracket = false
        func flush() {
            if !piece.isEmpty { result.append(.text(ExactString(String(piece)), isBracket ? marks : plain)) }
            piece = String.UnicodeScalarView()
        }
        for scalar in text.string.unicodeScalars {
            let isOpener = scalar.value <= 0xFFFF && Hole.openers.contains(UInt16(scalar.value))
            if isOpener != isBracket { flush() }
            isBracket = isOpener
            piece.append(scalar)
        }
        flush()
        return result
    }
}

extension TextBlock {
    static func isOrdinaryBracket(_ inline: Inline) -> Bool {
        if case .text(_, let marks) = inline { marks.styles.contains(.notAHole) } else { false }
    }
}

/// A hole and where it is.
public struct OpenHole: Hashable, Sendable, Identifiable {
    public struct ID: Hashable, Sendable {
        public let block: BlockID
        /// Which one of its paragraph it is.
        public let number: Int
    }

    public let id: ID
    public let section: SectionID
    /// With its brackets, in the paragraph it is in, which may be one of a footnote or caption.
    public let range: Range<Int>
    /// What is missing, without the brackets.
    public let words: String

    public var block: BlockID { id.block }
}

extension ProjectSection {
    /// All that is left open, in reading order, also in footnotes and captions.
    public var holes: [OpenHole] {
        var found: [OpenHole] = []
        func add(_ block: TextBlock) {
            let holes = block.holes
            for (number, range) in holes.enumerated() {
                let words = TextBlock(header: block.header, inlines: block.slice(range.lowerBound + 1..<range.upperBound - 1)).plainText
                    .replacingOccurrences(of: "\u{FFFC}", with: "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
                found.append(OpenHole(id: .init(block: block.id, number: number), section: id, range: range, words: words))
            }
            for inline in block.inlines {
                switch inline {
                case .footnote(let footnote): footnote.content.forEach(add)
                case .picture(let picture): picture.caption.forEach(add)
                case .text, .unknown: break
                }
            }
        }
        blocks.forEach(add)
        return found
    }
}

extension Project {
    /// All that is left open, in the book's order, and then in what has no place yet.
    public var holes: [OpenHole] { outline.all.flatMap { sections[$0]?.holes ?? [] } }

    /// Those in what is printed and exported, which is everything that has its place.
    public var holesInBook: [OpenHole] {
        [OutlineZone.front, .body, .back].flatMap(outline.sections).flatMap { sections[$0]?.holes ?? [] }
    }

    /// Says that a hole is none: its brackets are ordinary ones. Or that it is one after all.
    /// - Parameter position: of the opening bracket in its section.
    public mutating func setHole(_ isHole: Bool, at position: Int, in id: SectionID) throws {
        try mark(position..<position + 1, in: id) { marks in
            if isHole { marks.styles.remove(.notAHole) } else { marks.styles.insert(.notAHole) }
        }
    }

    /// The same for one from the list, which can also be in a footnote or caption.
    public mutating func setHole(_ isHole: Bool, _ hole: OpenHole) throws {
        try edit(hole.section) { section in
            func changed(_ blocks: [TextBlock]) -> [TextBlock] { blocks.map { $0.settingHole(isHole, hole) } }
            section.setContent(
                opening: changed(section.opening),
                scenes: section.scenes.map { ProjectScene(header: $0.header, blocks: changed($0.blocks)) }
            )
            return nil
        }
    }
}

private extension TextBlock {
    func settingHole(_ isHole: Bool, _ hole: OpenHole) -> TextBlock {
        guard id != hole.block else {
            let start = hole.range.lowerBound
            let bracket = slice(start..<start + 1).map { inline -> Inline in
                guard case .text(let text, var marks) = inline else { return inline }
                if isHole { marks.styles.remove(.notAHole) } else { marks.styles.insert(.notAHole) }
                return .text(text, marks)
            }
            return TextBlock(header: header, inlines: slice(0..<start) + bracket + slice(start + 1..<length))
        }
        guard paragraph(hole.block) != nil else { return self }
        return TextBlock(header: header, inlines: inlines.map { inline in
            switch inline {
            case .text, .unknown: return inline
            case .footnote(let footnote):
                return .footnote(Footnote(id: footnote.id, content: footnote.content.map { $0.settingHole(isHole, hole) }, extras: footnote.extras))
            case .picture(var picture):
                picture.caption = picture.caption.map { $0.settingHole(isHole, hole) }
                return .picture(picture)
            }
        })
    }
}
