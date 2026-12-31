import CoreText
import Foundation
import ProjectModel

/// Turns one section into rows for the paginator: what each paragraph says, how it looks and where its lines end.
struct Composer {
    private let design: PageDesign, language: LanguageTag, fonts: Fonts, breaker: LineBreaker
    private(set) var sizes: PictureSizes, texts: [SetText], report: PageReport
    private(set) var rows: [Paginator.Row] = [], notes: [[SetLine]] = []
    var section: SectionID?
    /// Everything in the middle, as on a title page.
    var isCentred = false
    /// How an ordinary paragraph looks here, where that isn't as in the rest of the book.
    var usual: PageDesign.Look?
    /// How many footnotes the book has so far.
    var notesBefore = 0
    /// The next paragraph is the first of a chapter or scene.
    private var startsPiece = true
    /// The next row stays on the page of the one above.
    private var isHeld = false
    private var previous: PageDesign.Look?, previousKind: BlockKind?

    init(_ design: PageDesign, _ language: LanguageTag, _ fonts: Fonts, _ sizes: PictureSizes, _ texts: [SetText], _ report: PageReport) {
        (self.design, self.language, self.fonts, self.sizes, self.texts, self.report) = (design, language, fonts, sizes, texts, report)
        breaker = LineBreaker(fonts: fonts)
    }

    // MARK: Rows

    /// Empty lines that are there even at the top of a page.
    mutating func drop(_ lines: Double) {
        if lines > 0 { rows.append(.init(height: lines * design.leading, mayStartPage: !isHeld)) }
    }

    /// Room between two paragraphs. Where two such rooms meet, there is the larger one.
    private mutating func space(_ lines: Double) {
        guard lines > 0, let last = rows.last else { return }
        if last.isSpace {
            rows[rows.count - 1].height = max(last.height, lines * design.leading)
        } else {
            rows.append(.init(height: lines * design.leading, mayStartPage: !isHeld, isSpace: true))
        }
    }

    private func edge(_ look: PageDesign.Look) -> PageDesign.Edge { look.edge ?? (isCentred ? .centred : design.isJustified ? .even : .ragged) }

    /// Large letters need more than one line of the text.
    private func height(_ look: PageDesign.Look) -> Double { design.leading * max(1, (look.scale - 0.25).rounded(.up)) }

    /// Breaks a paragraph into lines and puts each where it stands from left to right.
    private mutating func set(_ text: SetText, _ look: PageDesign.Look, indent: Double = 0) -> [SetLine] {
        let edge = edge(look), insets = look.insets
        let measure = LineBreaker.Measure(
            width: max(design.textWidth - insets.start - insets.end, design.textWidth / 4), first: indent, others: look.turnover,
            isJustified: edge == .even, hyphenates: design.hyphenates && edge == .even
        )
        texts.append(text)
        let attributed = fonts.attributed(text)
        return breaker.lines(text, attributed, number: texts.count - 1, measure).map { line in
            var line = line
            if edge == .centred || edge == .opposite || text.isRightToLeft {
                let free = measure.width - line.x - Fonts.width(fonts.line(attributed, line))
                line.x = switch edge {
                case .centred: (text.isRightToLeft ? 0 : line.x) + free / 2
                case .opposite: text.isRightToLeft ? 0 : line.x + free
                case .even, .ragged: free
                }
            }
            line.x += text.isRightToLeft ? insets.end : insets.start
            return line
        }
    }

    /// No first line stands alone at the foot of a page, and no last line at the head of one.
    /// - Parameter places: which part of the paragraph these lines are.
    private mutating func append(
        _ lines: [SetLine], height: Double, noteNumbers: [(place: Int, note: Int)] = [], _ places: Range<Int> = 0..<(.max)
    ) {
        if lines.isEmpty { return }
        for (index, line) in lines.enumerated() {
            let isTorn = index == 1 || index > 0 && index == lines.count - 1
            let start = index == 0 ? places.lowerBound : line.range.lowerBound
            let end = index + 1 < lines.count ? lines[index + 1].range.lowerBound : places.upperBound
            let own = noteNumbers.filter { $0.place >= start && $0.place < end }.map(\.note)
            rows.append(.init(line: line, height: height, mayStartPage: !isTorn && !(index == 0 && isHeld), notes: own))
        }
        isHeld = false
    }

    // MARK: Titles and signs

    /// - Parameter section: whose title it is. Nil for words that are the app's.
    mutating func add(plain words: String, _ look: PageDesign.Look, _ language: LanguageTag, _ section: SectionID?, smallCapitals: Bool = false) {
        if words.isEmpty { return }
        var text = SetText(), own = letters(look, language)
        own.isSmallCapitals = smallCapitals
        if smallCapitals { own.tracking = own.size * 0.1 }
        text.section = section
        text.language = language
        text.isRightToLeft = Direction.startsRightToLeft(words.unicodeScalars)
        add(words, own, from: section == nil ? nil : 0, to: &text)
        append(set(text, look), height: height(look))
        space(look.after)
    }

    mutating func add(name: String, _ language: LanguageTag) {
        drop(design.openingDrop)
        isHeld = true
        add(plain: name, design.openingName, language, nil, smallCapitals: design.isNameInSmallCapitals)
        isHeld = true
    }

    mutating func add(title: String, _ language: LanguageTag) {
        if title.isEmpty { return }
        if rows.isEmpty { drop(design.openingDrop) }
        isHeld = true
        add(plain: title, design.openingTitle, language, section)
        isHeld = true
    }

    mutating func endOpening() {
        guard !rows.isEmpty else { return }
        drop(design.openingGap)
        isHeld = true
    }

    mutating func addSceneBreak() {
        func sign(_ words: String) -> SetLine? {
            var text = SetText(), look = PageDesign.Look()
            look.edge = .centred
            text.add(words, letters(look, language), from: nil)
            return set(text, look).first
        }
        rows.append(
            design.sceneSign.map { .init(line: sign($0), height: design.leading) }
                ?? .init(height: design.leading, signAtEdge: sign(design.sceneSignAtEdge))
        )
        (startsPiece, previous, previousKind) = (true, nil, nil)
    }

    // MARK: Paragraphs

    mutating func add(_ blocks: [TextBlock], _ outer: LanguageTag) throws {
        for (index, (block, quotation)) in zip(blocks, QuotationMarks.around(blocks, in: outer)).enumerated() {
            if index.isMultiple(of: 100) { try Task.checkCancellation() }
            add(block, outer, quotation)
        }
    }

    private mutating func add(_ block: TextBlock, _ outer: LanguageTag, _ quotation: QuotationMarks?) {
        let kind = block.kind, own = design.look(kind, level: block.header.level), look = kind == .paragraph ? usual ?? own : own, language = block.header.language ?? outer
        if kind != .paragraph, design.looks[kind] == nil { report.add(.unknownKinds, kind.name.string) }
        var found: [Found] = [], numbers: [(place: Int, note: Int)] = []
        let text = compose(block, language, look, quotation, pictures: &found, numbers: &numbers) { $0.notesBefore += 1; return "\($0.notesBefore)" }

        let isSame = previousKind == kind
        var indent = 0.0
        switch design.paragraphs {
        case .indented(let width, let always):
            // Books don't set in what begins a chapter, a scene, a quote or what follows a heading.
            let begins = startsPiece || previous?.staysWithNext == true || !isSame && kind != .paragraph
            if !look.isPlain, !isCentred, always || !begins { indent = width }
        case .gap(let lines):
            if isSame, !look.isPlain { space(lines) }
        }
        if !isSame { space(previous?.after ?? 0) }
        if !startsPiece, !isSame || look.staysWithNext && previous?.staysWithNext == true { space(look.before) }
        let isOnlyPictures = !found.isEmpty && !block.inlines.contains(where: \.hasLetters)
        var lines = (isOnlyPictures ? [] : set(text, look, indent: indent))[...], start = 0
        for one in found where one.partsWords {
            let above = lines.prefix { $0.range.lowerBound < one.place }
            append(Array(above), height: height(look), noteNumbers: numbers, start..<one.place)
            (lines, start) = (lines.dropFirst(above.count), one.place)
            add(one, language)
        }
        append(Array(lines), height: height(look), noteNumbers: numbers, start..<(.max))
        for one in found where one.isPlate { add(one, language) }
        if isOnlyPictures {
            // Text below a picture under the title still begins the chapter.
            if !startsPiece { (previous, previousKind) = (PageDesign.Look(), nil) }
            return
        }
        isHeld = look.staysWithNext
        (previous, previousKind, startsPiece) = (look, kind, false)
    }

    // MARK: Pictures

    /// A picture in the text of a paragraph. Without a size there is nothing to show but its caption.
    private struct Found {
        var picture: Picture, size: CGSize?, place: Int
        /// It has a page to itself, which comes after the one with these words, so it doesn't part them.
        var isPlate: Bool { size != nil && [.fullPage, .spread].contains(picture.placement) }
        /// The words before it end above, and those after it go on below. Not where there is nothing to see.
        var partsWords: Bool { !isPlate && (size != nil || !picture.caption.isEmpty) }
    }

    private mutating func add(_ found: Found, _ language: LanguageTag) {
        // Words first, because a page of its own has to leave room for them.
        var look = PageDesign.Look(), captions = found.picture.caption, words: [(lines: [SetLine], numbers: [(place: Int, note: Int)])] = [], inner: [Found] = []
        (look.edge, look.scale) = (.centred, design.noteScale)
        while !captions.isEmpty {
            var numbers: [(place: Int, note: Int)] = [], pictures: [Found] = []
            // The writing page counts only what stands in the text itself.
            let caption = captions.removeFirst(), text = compose(caption, language, look, nil, pictures: &pictures, numbers: &numbers) { _ in "*" }
            inner += pictures
            if caption.inlines.contains(where: \.hasLetters) { words.append((set(text, look), numbers)) }
        }
        if let size = found.size, found.isPlate {
            addPlate(found.picture, size, words)
        } else {
            if found.size != nil || !words.isEmpty { space(0.5) }
            if let size = found.size {
                let picture = fitted(found.picture, size)
                // Whole lines, so that the text beside and behind the page stays on the same ones.
                rows.append(.init(height: (picture.height / design.leading + 0.6).rounded(.up) * design.leading, mayStartPage: !isHeld, picture: picture))
                isHeld = true
            }
            for (lines, numbers) in words { append(lines, height: design.leading, noteNumbers: numbers) }
            isHeld = false
            if found.size != nil || !words.isEmpty { space(0.5) }
        }
        for one in inner { add(one, language) }
    }

    /// As large as it is, within what the page has room for.
    private func fitted(_ picture: Picture, _ size: CGSize) -> SetPicture {
        var width = design.textWidth, height = design.textHeight * design.tallestPicture
        if picture.placement == .ornament { (width, height) = (width / 2, design.leading * design.tallestOrnament) }
        // The first thing under a title stays with it, if that doesn't make it tiny.
        if startsPiece, isHeld {
            let left = design.textHeight - rows.reduce(0) { $0 + $1.height } - 4 * design.leading
            if left > design.textHeight * 0.4 { height = min(height, left) }
        }
        return set(picture, size, min(1, width / size.width, height / size.height))
    }

    private func set(_ picture: Picture, _ size: CGSize, _ scale: Double) -> SetPicture {
        let width = size.width * scale, words = picture.alternativeText.string
        return SetPicture(asset: picture.asset, words: words, x: (design.textWidth - width) / 2, width: width, height: size.height * scale)
    }

    /// As large as the page allows, also if that is larger than the picture is by itself. The author gave it a page.
    private mutating func addPlate(_ picture: Picture, _ size: CGSize, _ words: [(lines: [SetLine], numbers: [(place: Int, note: Int)])]) {
        let count = words.reduce(0) { $0 + $1.lines.count }, below = count == 0 ? 0 : (Double(count) + 0.5) * design.leading
        let height = max(design.textHeight / 3, design.textHeight - below)
        var plate = Paginator.Plate(picture: set(picture, size, min(design.textWidth / size.width, height / size.height)))
        plate.picture.y = max(0, (design.textHeight - plate.picture.height - below) / 2)
        let top = plate.picture.y + plate.picture.height + design.leading * 0.5
        plate.lines = words.flatMap(\.lines).enumerated().map { index, line in
            var line = line
            line.y = top + (Double(index + 1) - Paginator.foot) * design.leading
            return line
        }
        rows.append(.init(height: 0, mayStartPage: !isHeld, notes: words.flatMap(\.numbers).map(\.note), plate: plate))
    }

    /// The words of a paragraph, with the lines of its footnotes put aside.
    /// - Parameter mark: what stands in the text for a footnote.
    private mutating func compose(
        _ block: TextBlock, _ outer: LanguageTag, _ look: PageDesign.Look, _ quotation: QuotationMarks?, pictures: inout [Found],
        numbers: inout [(place: Int, note: Int)], mark: (inout Composer) -> String
    ) -> SetText {
        var found: [(footnote: Footnote, mark: String, place: Int)] = []
        let text = compose(block, outer, look, quotation, pictures: &pictures) { composer, footnote, place in
            found.append((footnote, mark(&composer), place))
            return found[found.count - 1].mark
        }
        for one in found {
            numbers.append((one.place, notes.count))
            add(one.footnote, one.mark, block.header.language ?? outer)
        }
        return text
    }

    private mutating func add(_ footnote: Footnote, _ mark: String, _ outer: LanguageTag) {
        var start = mark + "\u{2002}", lines: [SetLine] = []
        // One inside another follows it, as in Word files.
        var waiting = [footnote.content]
        while !waiting.isEmpty {
            let blocks = waiting.removeFirst()
            for (block, quotation) in zip(blocks, QuotationMarks.around(blocks, in: outer)) {
                var look = design.look(block.kind, level: 1), pictures: [Found] = [], inner: [Footnote] = []
                look.scale = min(look.scale, 1) * design.noteScale
                let text = compose(block, outer, look, quotation, starting: start, pictures: &pictures) { _, nested, _ in
                    inner.append(nested)
                    return "*"
                }
                start = ""
                report.add(.nestedNotes, count: inner.count)
                report.add(.picturesInNotes, count: pictures.count { $0.size != nil })
                waiting += inner.map(\.content) + pictures.map(\.picture.caption).filter { !$0.isEmpty }
                lines += set(text, look)
            }
        }
        notes.append(lines)
    }

    // MARK: Letters

    private func letters(_ look: PageDesign.Look, _ language: LanguageTag) -> SetText.Look {
        SetText.Look(size: design.textSize * look.scale, isBold: look.isBold, isItalic: look.isItalic, language: language)
    }

    /// Adds words, with every letter where it was. A line break of any kind is one, and a tab is a wide space.
    private mutating func add(_ words: String, _ look: SetText.Look, from source: Int?, to text: inout SetText) {
        var piece = String.UnicodeScalarView(), start = source, position = source ?? 0
        func flush() {
            text.add(String(piece), look, from: start)
            piece = String.UnicodeScalarView()
        }
        for scalar in words.unicodeScalars {
            position += UTF16.width(scalar)
            switch scalar {
            case "\n", "\r", "\u{B}", "\u{C}", "\u{85}", "\u{2028}", "\u{2029}": piece.append("\u{2028}")
            case "\t": piece.append("\u{2003}")
            case "\u{FFFC}", "\u{0}"..."\u{1F}", "\u{7F}"..."\u{9F}":
                flush()
                report.add(.invisibleCharacters)
                if source != nil { start = position }
            default: piece.append(scalar)
            }
        }
        flush()
    }

    /// - Parameter mark: what stands in the text for a footnote, told where it is.
    private mutating func compose(
        _ block: TextBlock, _ outer: LanguageTag, _ look: PageDesign.Look, _ quotation: QuotationMarks?, starting start: String = "",
        pictures: inout [Found], mark: (inout Composer, Footnote, Int) -> String
    ) -> SetText {
        let language = block.header.language ?? outer, base = letters(look, language)
        var text = SetText(), position = 0, link: ExactString?, closing = quotation?.after, hasWords = false, needsBreak = false
        text.block = block.id
        text.section = section
        text.language = language
        text.isRightToLeft = Direction.startsRightToLeft(block.plainText.unicodeScalars)
        text.add(start, base, from: nil)
        text.add(quotation?.before ?? "", base, from: nil)
        let end = quotation?.end ?? 0
        for inline in block.inlines {
            // Text goes on below a picture. Where there is none, nothing is added that would leave an empty line.
            if inline.hasLetters {
                if needsBreak, hasWords { text.add("\u{2028}", base, from: nil) }
                (hasWords, needsBreak) = (true, false)
            }
            if let mark = closing, position >= end {
                text.add(mark, base, from: nil)
                closing = nil
            }
            switch inline {
            case .text(let words, let marks):
                let own = self.look(base, marks), words = words.string
                if let address = marks.link, address != link { report.add(.links, address.string) }
                link = marks.link
                if let mark = closing, end < position + words.utf16.count {
                    let cut = String.Index(utf16Offset: end - position, in: words)
                    add(String(words[..<cut]), own, from: position, to: &text)
                    text.add(mark, base, from: nil)
                    closing = nil
                    add(String(words[cut...]), own, from: end, to: &text)
                } else {
                    add(words, own, from: position, to: &text)
                }
            case .footnote(let footnote):
                var small = base
                small.shift = 1
                text.add(mark(&self, footnote, text.length), small, from: nil)
            case .picture(let picture):
                var size: CGSize?
                switch sizes.find(picture.asset) {
                case .size(let found): size = found
                case .removed: report.add(.removedPictures, picture.alternativeText.string)
                case .unreadable: report.add(.unreadablePictures, picture.alternativeText.string)
                }
                let found = Found(picture: picture, size: size, place: hasWords ? text.length : 0)
                pictures.append(found)
                if found.partsWords { needsBreak = true }
            case .unknown:
                report.add(.unknownElements)
            }
            position += inline.length
        }
        if let closing { text.add(closing, base, from: nil) }
        return text
    }

    private mutating func look(_ base: SetText.Look, _ marks: Marks) -> SetText.Look {
        var look = base, styles = marks.styles.filter(\.isLook)
        func take(_ style: InlineStyle) -> Bool { styles.remove(style) != nil }
        // Italics within italics stand upright, as in any book.
        if take(.strong) { look.isBold.toggle() }
        if take(.emphasis) { look.isItalic.toggle() }
        look.isUnderlined = take(.underline)
        look.isStruck = take(.strikethrough)
        look.isSmallCapitals = take(.smallCaps)
        if take(.subscript) { look.shift = -1 }
        if take(.superscript) { look.shift = 1 }
        look.language = marks.language ?? base.language
        report.add(.unknownStyles, count: styles.count)
        return look
    }
}

extension Inline {
    fileprivate var hasLetters: Bool {
        switch self {
        case .text(let words, _): !words.string.allSatisfy(\.isWhitespace)
        case .footnote: true
        case .picture, .unknown: false
        }
    }
}
