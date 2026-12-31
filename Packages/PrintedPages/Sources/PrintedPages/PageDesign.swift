import Foundation
import ProjectModel

/// Everything that decides how pages look. All of it is data: a manuscript, a book, a screenplay and a play differ only in
/// what stands here.
///
/// Lengths are in points, 72 to an inch, unless they say otherwise.
public struct PageDesign: Hashable, Sendable {
    public struct Size: Hashable, Sendable {
        public var width: Double, height: Double
        public init(width: Double, height: Double) { (self.width, self.height) = (width, height) }

        public static let a4 = Size(width: 595.28, height: 841.89)
        public static let letter = Size(width: 612, height: 792)
        public static let a5 = Size(width: 419.53, height: 595.28)
        /// The usual novel in the United States, 5.5 by 8.5 inches.
        public static let digest = Size(width: 396, height: 612)
    }

    public struct Margins: Hashable, Sendable {
        /// Where the book is bound. The left side of a page that isn't bound.
        public var inner: Double
        public var outer: Double, top: Double, bottom: Double
    }

    /// How one paragraph is told from the next.
    public enum Paragraphs: Hashable, Sendable {
        /// The first line is set in.
        /// - Parameter always: also the first one of a chapter or scene, which books leave alone.
        case indented(Double, always: Bool)
        /// Empty space, in lines.
        case gap(Double)
    }

    public enum Edge: Hashable, Sendable { case even, ragged, centred, opposite }

    /// How a kind of paragraph differs from ordinary text.
    public struct Look: Hashable, Sendable {
        /// From the two sides of the text.
        public var insets = Pair(0, 0)
        /// Nil for the way ordinary text is set.
        public var edge: Edge?
        /// Times the size of the text.
        public var scale = 1.0
        public var isBold = false, isItalic = false
        /// Every paragraph looks alike, with no first line set in: verse, headings.
        public var isPlain = true
        /// How far the other lines of a paragraph are set in, so that a long line of verse is still one.
        public var turnover = 0.0
        /// Empty lines before the first and after the last of its kind.
        public var before = 0.0, after = 0.0
        /// Never the last thing on a page.
        public var staysWithNext = false
        /// Never the first thing on a page, because it ends what is above it.
        public var staysWithLast = false
        /// Below one of these there is no room above it.
        public var joins: Set<BlockKind> = []

        public struct Pair: Hashable, Sendable {
            public var start: Double, end: Double
            public init(_ start: Double, _ end: Double) { (self.start, self.end) = (start, end) }
        }
        public init() {}
        fileprivate init(_ change: (inout Look) -> Void) { change(&self) }
    }

    /// What stands above or below the text of every page.
    public enum Furniture: Hashable, Sendable {
        /// Author, title and number in one corner. Every sheet says what it belongs to, because they get mixed up.
        case manuscript
        /// The title of the book on the left page, that of the chapter on the right one. Only a number where a chapter opens.
        case book
        /// Only a number, with a full stop. The first page of a screenplay has none.
        case script(numbersFirst: Bool)
    }

    public var size: Size
    public var margins: Margins
    /// Left and right pages mirror each other, because they are bound.
    public var isBound: Bool
    /// The PostScript name of the font, and those to go on with where it is missing or lacks a letter.
    public var font: String
    public var otherFonts: [String]
    public var textSize: Double
    /// From one line to the next.
    public var leading: Double
    /// Both edges are straight.
    public var isJustified: Bool
    public var hyphenates: Bool
    /// Figures that go up and down like small letters, where the font has them.
    public var hasOldFigures: Bool
    public var paragraphs: Paragraphs
    /// The sign between two scenes, or nil for an empty line.
    public var sceneSign: String?
    /// What an empty line turns into at the top or foot of a page, where nobody would see it. Nil where the heading of the
    /// next scene says it anyway.
    public var sceneSignAtEdge: String?
    /// Empty lines above the title of a chapter, and between it and the text.
    public var openingDrop: Double, openingGap: Double
    public var openingName: Look, openingTitle: Look
    public var isNameInSmallCapitals: Bool
    /// Times the size of the text. Captions are as large.
    public var noteScale: Double
    /// How much of the height of the text a picture in it may take, and how many lines an ornament may.
    public var tallestPicture = 0.75, tallestOrnament = 3.0
    public var furniture: Furniture
    public var looks: [BlockKind: Look]
    /// Whom or what a motto is from. No kind of paragraph: `ParagraphRules` knows where it is.
    public var source: Look
    /// A name and what is said below it stay together. Where a page ends in the middle, it ends after a sentence, says that there
    /// is more, and the next one begins with the name.
    public var keepsSpeeches = false

    /// The usual look of an ordinary paragraph.
    package static let plain = Look { $0.isPlain = false }

    package func look(_ kind: BlockKind, level: Int?) -> Look {
        guard var look = looks[kind] else { return Self.plain }
        if kind == .heading, level ?? 1 > 1 { look.scale = 1 + (look.scale - 1) / 2 }
        return look
    }

    /// Empty lines above the few words of a title page, a dedication or a motto.
    package var displayDrop: Double { (textHeight / leading / 3).rounded(.down) }

    public var textWidth: Double { size.width - margins.inner - margins.outer }
    public var textHeight: Double { size.height - margins.top - margins.bottom }

    // MARK: Those that there are

    /// Double spaced, ragged, on the paper of an office: for an editor, an agent, or a reader with a pencil.
    public static func manuscript(_ size: Size) -> PageDesign {
        PageDesign(
            size: size, margins: Margins(inner: 72, outer: 72, top: 84, bottom: 72), isBound: false,
            font: "TimesNewRomanPSMT", otherFonts: ["STIXTwoText"], textSize: 12, leading: 24, isJustified: false, hyphenates: false,
            hasOldFigures: false, paragraphs: .indented(36, always: true), sceneSign: "* * *", sceneSignAtEdge: "* * *",
            openingDrop: 4, openingGap: 1, openingName: Look { $0.edge = .centred }, openingTitle: Look { $0.edge = .centred },
            isNameInSmallCapitals: false, noteScale: 1, furniture: .manuscript, looks: looks(36, scale: 1), source: source(36, scale: 1)
        )
    }

    /// The pages of a novel.
    public static func book(_ size: Size) -> PageDesign {
        PageDesign(
            size: size, margins: Margins(inner: 56, outer: 48, top: 66, bottom: 62), isBound: true,
            font: "STIXTwoText", otherFonts: ["TimesNewRomanPSMT"], textSize: 10.6, leading: 14.4, isJustified: true, hyphenates: true,
            hasOldFigures: true, paragraphs: .indented(15, always: false), sceneSign: nil, sceneSignAtEdge: "*",
            openingDrop: 4, openingGap: 2, openingName: Look { $0.edge = .centred; $0.after = 0.5 },
            openingTitle: Look { $0.edge = .centred; $0.scale = 2 },
            isNameInSmallCapitals: true, noteScale: 0.82, furniture: .book, looks: looks(20, scale: 0.95), source: source(20, scale: 0.95)
        )
    }

    /// The block of text of every script, in the same place on any paper. So a page ends at the same word everywhere, and what
    /// is a minute on one is a minute on the other.
    private static let scriptWidth = 432.0, scriptHeight = 648.0
    /// Paper such a page can fill. On any other it keeps its size.
    package static func holdsScript(_ paper: Size) -> Bool {
        (scriptWidth + 144...scriptWidth + 216).contains(paper.width) && (scriptHeight + 108...scriptHeight + 396).contains(paper.height)
    }

    private static func script(_ size: Size, _ change: (inout PageDesign) -> Void) -> PageDesign {
        var design = manuscript(size)
        design.margins = Margins(inner: 108, outer: size.width - 108 - scriptWidth, top: 72, bottom: size.height - 72 - scriptHeight)
        (design.sceneSign, design.sceneSignAtEdge, design.openingDrop, design.keepsSpeeches) = (nil, nil, 0, true)
        design.paragraphs = .gap(1)
        change(&design)
        return design
    }

    /// Courier, 54 lines, everything where people who make films look for it.
    public static func screenplay(_ size: Size) -> PageDesign {
        script(size) {
            ($0.font, $0.otherFonts, $0.leading) = ("Courier", ["CourierNewPSMT"], 12)
            $0.furniture = .script(numbersFirst: false)
            let told = Look { $0.isPlain = false; $0.edge = .ragged; $0.before = 1; $0.after = 1 }
            $0.looks.merge([
                .sceneHeading: Look { $0.edge = .ragged; $0.before = 1; $0.after = 1; $0.staysWithNext = true },
                .action: told, .stageDirection: told,
                .cue: Look { $0.edge = .ragged; $0.insets = .init(158.4, 0); $0.before = 1; $0.staysWithNext = true },
                .parenthetical: Look { $0.edge = .ragged; $0.insets = .init(115.2, 144); $0.staysWithNext = true; $0.joins = [.cue, .dialogue] },
                .dialogue: Look { $0.edge = .ragged; $0.insets = .init(72, 108); $0.after = 1; $0.joins = [.cue, .parenthetical] },
                .transition: Look { $0.edge = .opposite; $0.before = 1; $0.after = 1; $0.staysWithLast = true },
            ]) { $1 }
        }
    }

    /// Names in the middle, setting and directions in the right half, what is said across the page.
    public static func stagePlay(_ size: Size) -> PageDesign {
        script(size) {
            $0.leading = 14.4
            $0.furniture = .script(numbersFirst: true)
            let told = Look { $0.edge = .ragged; $0.insets = .init(216, 0); $0.before = 1; $0.after = 1 }
            $0.looks.merge([
                .heading: Look { $0.edge = .centred; $0.before = 1; $0.after = 1; $0.staysWithNext = true },
                .sceneHeading: Look { $0.edge = .ragged; $0.insets = .init(216, 0); $0.before = 1; $0.after = 1; $0.staysWithNext = true },
                .stageDirection: told, .action: told,
                .cue: Look { $0.edge = .centred; $0.before = 1; $0.staysWithNext = true },
                .parenthetical: Look { $0.edge = .centred; $0.staysWithNext = true; $0.joins = [.cue, .dialogue] },
                .dialogue: Look { $0.edge = .ragged; $0.after = 1; $0.joins = [.cue, .parenthetical] },
                .transition: Look { $0.edge = .opposite; $0.before = 1; $0.after = 1; $0.staysWithLast = true },
            ]) { $1 }
        }
    }

    /// Below the words of a motto and as far in, at the other edge.
    private static func source(_ step: Double, scale: Double) -> Look {
        Look { $0.insets = .init(step * 3, 0); $0.scale = scale; $0.edge = .opposite; $0.before = 0.5; $0.after = 1 }
    }

    /// - Parameter step: how far something is set in.
    private static func looks(_ step: Double, scale: Double) -> [BlockKind: Look] {
        let set = Look.Pair(step, step)
        return [
            .heading: Look { $0.edge = .ragged; $0.isBold = true; $0.scale = 1 + (scale < 1 ? 0.2 : 0); $0.before = 1; $0.after = 0.5; $0.staysWithNext = true },
            .quote: Look { $0.insets = set; $0.scale = scale; $0.isPlain = false; $0.before = 0.5; $0.after = 0.5 },
            .epigraph: Look { $0.insets = .init(step * 3, 0); $0.scale = scale; $0.edge = .ragged; $0.before = 0.5; $0.after = 1 },
            .letter: Look { $0.insets = set; $0.isPlain = false; $0.before = 0.5; $0.after = 0.5 },
            .verse: Look { $0.insets = .init(step, 0); $0.edge = .ragged; $0.turnover = step; $0.before = 0.5; $0.after = 0.5 },
            // For a page of script inside a novel, and for a play as an e-book.
            .sceneHeading: Look { $0.edge = .ragged; $0.isBold = true; $0.before = 1; $0.after = 0.5; $0.staysWithNext = true },
            .action: Look { $0.edge = .ragged; $0.after = 0.5 },
            .cue: Look { $0.insets = .init(step * 4, 0); $0.edge = .ragged; $0.before = 0.5; $0.staysWithNext = true },
            .dialogue: Look { $0.insets = .init(step * 2, step * 2); $0.edge = .ragged; $0.after = 0.5 },
            .parenthetical: Look { $0.insets = .init(step * 3, step * 2); $0.edge = .ragged; $0.staysWithNext = true },
            .transition: Look { $0.edge = .opposite; $0.before = 0.5; $0.after = 0.5 },
            .stageDirection: Look { $0.insets = .init(step, step); $0.edge = .ragged; $0.isItalic = true; $0.before = 0.5; $0.after = 0.5 },
        ]
    }
}
