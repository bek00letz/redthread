import CoreText
import Foundation
import ProjectModel

/// Breaks a paragraph into lines and puts each where it stands from left to right.
private struct Setter {
    let design: PageDesign, fonts: Fonts, breaker: LineBreaker

    init(_ design: PageDesign, _ fonts: Fonts) { (self.design, self.fonts, breaker) = (design, fonts, LineBreaker(fonts: fonts)) }

    /// - Parameter part: only these letters of it.
    func lines(_ text: SetText, number: Int, _ look: PageDesign.Look, _ edge: PageDesign.Edge, indent: Double, _ part: Range<Int>? = nil) -> [SetLine] {
        let insets = look.insets, measure = LineBreaker.Measure(
            width: max(design.textWidth - insets.start - insets.end, design.textWidth / 4), first: indent, others: look.turnover,
            isJustified: edge == .even, hyphenates: design.hyphenates && edge == .even
        )
        let attributed = fonts.attributed(text)
        return breaker.lines(text, attributed, number: number, measure, part).map { line in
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

    /// Where a sentence ends, without its spaces, and where the next one begins.
    static func sentences(_ text: SetText) -> [(end: Int, next: Int)] {
        let letters = text.letters as NSString, all = CFRange(location: 0, length: letters.length)
        let tokenizer = CFStringTokenizerCreate(nil, letters, all, kCFStringTokenizerUnitSentence, Locale(identifier: text.language.name.string) as CFLocale)
        var result: [(end: Int, next: Int)] = []
        while CFStringTokenizerAdvanceToNextToken(tokenizer) != [] {
            let token = CFStringTokenizerGetCurrentTokenRange(tokenizer), next = token.location + token.length
            var end = next
            while end > token.location, let last = Unicode.Scalar(letters.character(at: end - 1)), last.properties.isWhitespace { end -= 1 }
            if end > token.location, next < letters.length { result.append((end, next)) }
        }
        return result
    }
}

/// Turns one section into rows for the paginator: what each paragraph says, how it looks and where its lines end.
struct Composer {
    private let design: PageDesign, form: ProjectForm, language: LanguageTag, fonts: Fonts, setter: Setter
    private(set) var sizes: PictureSizes, texts: [SetText], report: PageReport
    private(set) var rows: [Paginator.Row] = [], notes: [[SetLine]] = []
    private(set) var speeches: [Paginator.Speech] = [], paragraphs: [Paginator.Paragraph] = []
    /// The name whose lines these are.
    private var speaker: (cue: TextBlock, speech: Int, hasSpoken: Bool)?
    var section: SectionID?
    /// How the paragraphs follow each other.
    var rules: ParagraphRules
    /// How many footnotes the book has so far.
    var notesBefore = 0
    /// The next row stays on the page of the one above.
    private var isHeld = false

    init(
        _ design: PageDesign, _ form: ProjectForm, _ language: LanguageTag, _ fonts: Fonts, _ sizes: PictureSizes, _ texts: [SetText], _ report: PageReport
    ) {
        (self.design, self.form, self.language, self.fonts, self.sizes, self.texts, self.report) = (design, form, language, fonts, sizes, texts, report)
        setter = Setter(design, fonts)
        rules = ParagraphRules(design)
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

    private func edge(_ look: PageDesign.Look) -> PageDesign.Edge { look.edge ?? (rules.isCentred ? .centred : design.isJustified ? .even : .ragged) }

    /// Large letters need more than one line of the text.
    private func height(_ look: PageDesign.Look) -> Double { design.leading * max(1, (look.scale - 0.25).rounded(.up)) }

    private mutating func set(_ text: SetText, _ look: PageDesign.Look, indent: Double = 0) -> [SetLine] {
        texts.append(text)
        return setter.lines(text, number: texts.count - 1, look, edge(look), indent: indent)
    }

    /// No first line stands alone at the foot of a page, and no last line at the head of one.
    /// - Parameter places: which part of the paragraph these lines are.
    private static func rows(
        _ lines: [SetLine], height: Double, noteNumbers: [(place: Int, note: Int)], _ places: Range<Int>, isHeld: Bool
    ) -> [Paginator.Row] {
        lines.enumerated().map { index, line in
            let isTorn = index == 1 || index > 0 && index == lines.count - 1
            let start = index == 0 ? places.lowerBound : line.range.lowerBound
            let end = index + 1 < lines.count ? lines[index + 1].range.lowerBound : places.upperBound
            let own = noteNumbers.filter { $0.place >= start && $0.place < end }.map(\.note)
            return .init(line: line, height: height, mayStartPage: !isTorn && !(index == 0 && isHeld), notes: own)
        }
    }

    private mutating func append(
        _ lines: [SetLine], height: Double, noteNumbers: [(place: Int, note: Int)] = [], _ places: Range<Int> = 0..<(.max)
    ) {
        if lines.isEmpty { return }
        rows += Self.rows(lines, height: height, noteNumbers: noteNumbers, places, isHeld: isHeld)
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

    /// What stands above a scene, such as "Scene 2".
    mutating func add(sceneName: String, _ language: LanguageTag) {
        var look = PageDesign.Look(), text = SetText()
        look.edge = .centred
        text.language = language
        text.add(sceneName, letters(look, language), from: nil)
        append(set(text, look), height: design.leading)
        isHeld = true
        space(1)
    }

    mutating func addSceneBreak() {
        speaker = nil
        defer { rules.beginPiece() }
        guard let atEdge = design.sceneSign ?? design.sceneSignAtEdge else { return space(1) }
        func sign(_ words: String) -> SetLine? {
            var text = SetText(), look = PageDesign.Look()
            look.edge = .centred
            text.add(words, letters(look, language), from: nil)
            return set(text, look).first
        }
        rows.append(
            design.sceneSign.map { .init(line: sign($0), height: design.leading) }
                ?? .init(height: design.leading, signAtEdge: sign(atEdge))
        )
    }

    // MARK: Paragraphs

    mutating func add(_ blocks: [TextBlock], _ outer: LanguageTag) throws {
        for (index, (block, quotation)) in zip(blocks, form.marks(around: blocks, in: outer)).enumerated() {
            if index.isMultiple(of: 100) { try Task.checkCancellation() }
            add(block, outer, quotation)
        }
    }

    private mutating func add(_ block: TextBlock, _ outer: LanguageTag, _ quotation: QuotationMarks?) {
        let kind = block.kind, place = rules.place(block), look = place.look, language = block.header.language ?? outer
        if kind != .paragraph, design.looks[kind] == nil { report.add(.unknownKinds, kind.name.string) }
        var found: [Found] = [], numbers: [(place: Int, note: Int)] = []
        let text = compose(block, language, look, quotation, pictures: &found, numbers: &numbers) { $0.notesBefore += 1; return "\($0.notesBefore)" }

        if look.staysWithLast, !rules.startsPiece { isHeld = true }
        space(place.above)
        let before = rows.count, wasHeld = isHeld
        let isOnlyPictures = !found.isEmpty && !block.pieces(nil).contains(where: \.hasLetters)
        var lines = (isOnlyPictures ? [] : set(text, look, indent: place.indent))[...], start = 0
        for one in found where one.partsWords {
            let above = lines.prefix { $0.range.lowerBound < one.place }
            append(Array(above), height: height(look), noteNumbers: numbers, start..<one.place)
            (lines, start) = (lines.dropFirst(above.count), one.place)
            add(one)
        }
        append(Array(lines), height: height(look), noteNumbers: numbers, start..<(.max))
        for one in found where one.isPlate { add(one) }
        if design.keepsSpeeches { keepSpeech(block, text, look, indent: place.indent, numbers, isWhole: found.isEmpty, from: before, wasHeld) }
        if isOnlyPictures {
            return rules.passedPictures()
        }
        isHeld = look.staysWithNext
        rules.passed(block, place)
    }

    // MARK: Speeches

    /// A name and everything that is said below it stay together. See `Paginator.part`.
    /// - Parameters:
    ///   - text: the words of the paragraph, which is the last of `texts` if they stand on the page as one piece.
    ///   - isWhole: there is no picture in it.
    ///   - from: its first row.
    private mutating func keepSpeech(
        _ block: TextBlock, _ text: SetText, _ look: PageDesign.Look, indent: Double, _ numbers: [(place: Int, note: Int)],
        isWhole: Bool, from: Int, _ wasHeld: Bool
    ) {
        if block.kind == .cue {
            speaker = (block, speeches.count, false)
            speeches.append(.init())
        } else if ![.dialogue, .parenthetical].contains(block.kind) { speaker = nil }
        guard let speaker else { return }
        for index in from..<rows.count {
            rows[index].speech = speaker.speech
            // Where a page ends in it is for the speech to say.
            rows[index].mayStartPage = index == from && block.kind == .cue && !wasHeld
        }
        guard block.kind != .cue else { return }
        let count = rows.count - from
        if (block.kind == .dialogue && count >= 2 || speaker.hasSpoken), speeches[speaker.speech].again.isEmpty { goOn(speaker.cue, speaker.speech) }
        guard block.kind == .dialogue else { return }
        self.speaker?.hasSpoken = true
        guard isWhole, count > 0, let number = rows[from].line?.text else { return }
        let setter = setter, edge = edge(look), height = height(look)
        for index in from..<rows.count { rows[index].paragraph = paragraphs.count }
        paragraphs.append(.init(sentences: { Setter.sentences(text) }) { [paragraph = paragraphs.count, speech = speaker.speech] part in
            Self.rows(setter.lines(text, number: number, look, edge, indent: indent, part), height: height, noteNumbers: numbers, part, isHeld: true).map {
                var row = $0
                (row.speech, row.paragraph, row.mayStartPage) = (speech, paragraph, false)
                return row
            }
        })
    }

    /// What a page says below a speech that isn't over, and the next one above the rest of it. The app has such words only in
    /// English. Elsewhere the name alone says who goes on.
    private mutating func goOn(_ cue: TextBlock, _ speech: Int) {
        let look = design.look(.cue, level: nil), own = cue.header.language ?? language, isEnglish = language.isEnglish
        var name = cue.pieces(nil, in: form, own).map { if case .words(let words, _, _) = $0 { words } else { "" } }.joined()
        name = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        // Somebody may have typed it, because the name went on after a direction.
        let isSaid = name.uppercased().replacingOccurrences(of: "\u{2019}", with: "'").contains("(CONT'D)")
        if isEnglish, !isSaid { name += name.isEmpty ? "(CONT\u{2019}D)" : " (CONT\u{2019}D)" }
        let again = name.isEmpty ? [] : signs(name, own, look, of: speech, mayStartPage: true)
        let more = isEnglish ? signs("(MORE)", language, look, of: speech, mayStartPage: false) : []
        speeches[speech] = .init(more: more, again: again)
    }

    /// Words of the app's about a speech.
    private mutating func signs(_ words: String, _ language: LanguageTag, _ look: PageDesign.Look, of speech: Int, mayStartPage: Bool) -> [Paginator.Row] {
        var text = SetText()
        text.language = language
        text.isRightToLeft = Direction.startsRightToLeft(words.unicodeScalars)
        text.add(words, letters(look, language), from: nil)
        return set(text, look).enumerated().map { index, line in
            .init(line: line, height: design.leading, mayStartPage: mayStartPage && index == 0, speech: speech)
        }
    }

    // MARK: Pictures

    /// A picture in the text of a paragraph. Without a size there is nothing to show but its caption. That takes the
    /// language of the paragraph.
    private struct Found {
        var picture: Picture, size: CGSize?, place: Int, language: LanguageTag
        var isPlate: Bool { picture.isPlate(isShown: size != nil) }
        var partsWords: Bool { picture.partsWords(isShown: size != nil) }
    }

    private mutating func add(_ found: Found) {
        // Words first, because a page of its own has to leave room for them.
        var look = PageDesign.Look(), captions = found.picture.caption, words: [(lines: [SetLine], numbers: [(place: Int, note: Int)])] = [], inner: [Found] = []
        (look.edge, look.scale) = (.centred, design.noteScale)
        while !captions.isEmpty {
            var numbers: [(place: Int, note: Int)] = [], pictures: [Found] = []
            // The writing page counts only what stands in the text itself.
            let caption = captions.removeFirst(), text = compose(caption, found.language, look, nil, pictures: &pictures, numbers: &numbers) { _ in "*" }
            inner += pictures
            if caption.pieces(nil).contains(where: \.hasLetters) { words.append((set(text, look), numbers)) }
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
        for one in inner { add(one) }
    }

    /// As large as it is, within what the page has room for.
    private func fitted(_ picture: Picture, _ size: CGSize) -> SetPicture {
        let room = design.room(for: picture)
        var height = room.height
        // The first thing under a title stays with it, if that doesn't make it tiny.
        if rules.startsPiece, isHeld {
            let left = design.textHeight - rows.reduce(0) { $0 + $1.height } - 4 * design.leading
            if left > design.textHeight * 0.4 { height = min(height, left) }
        }
        return set(picture, size, min(1, room.width / size.width, height / size.height))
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
        // One inside another follows it, as in Word files, in the language of what it was in.
        var waiting = [(blocks: footnote.content, language: outer)]
        while !waiting.isEmpty {
            let (blocks, outer) = waiting.removeFirst()
            for (block, quotation) in zip(blocks, form.marks(around: blocks, in: outer)) {
                var look = design.look(block.kind, level: 1), pictures: [Found] = [], inner: [Footnote] = []
                look.scale = min(look.scale, 1) * design.noteScale
                let text = compose(block, outer, look, quotation, starting: start, pictures: &pictures) { _, nested, _ in
                    inner.append(nested)
                    return "*"
                }
                start = ""
                report.add(.nestedNotes, count: inner.count)
                report.add(.picturesInNotes, count: pictures.count { $0.size != nil })
                waiting += inner.map { ($0.content, block.header.language ?? outer) } + pictures.filter { !$0.picture.caption.isEmpty }.map { ($0.picture.caption, $0.language) }
                lines += set(text, look)
            }
        }
        notes.append(lines)
    }

    // MARK: Letters

    private func letters(_ look: PageDesign.Look, _ language: LanguageTag) -> SetText.Look {
        SetText.Look(size: design.textSize * look.scale, isBold: look.isBold, isItalic: look.isItalic, language: language)
    }

    /// Adds words, with every letter where it was.
    private mutating func add(_ words: String, _ look: SetText.Look, from source: Int?, to text: inout SetText) {
        var piece = String.UnicodeScalarView(), start = source, position = source ?? 0
        func flush() {
            text.add(String(piece), look, from: start)
            piece = String.UnicodeScalarView()
        }
        for scalar in words.unicodeScalars {
            position += UTF16.width(scalar)
            switch Letter(scalar) {
            case .lineBreak: piece.append("\u{2028}")
            case .wideSpace: piece.append("\u{2003}")
            case .nothing:
                flush()
                report.add(.invisibleCharacters)
                if source != nil { start = position }
            case .itself: piece.append(scalar)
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
        var text = SetText(), link: ExactString?, hasWords = false, needsBreak = false
        text.block = block.id
        text.section = section
        text.language = language
        text.isRightToLeft = Direction.startsRightToLeft(block.plainText.unicodeScalars)
        text.add(start, base, from: nil)
        for piece in block.pieces(quotation, in: form, language) {
            // Text goes on below a picture. Where there is none, nothing is added that would leave an empty line.
            if piece.hasLetters {
                if needsBreak, hasWords { text.add("\u{2028}", base, from: nil) }
                (hasWords, needsBreak) = (true, false)
            }
            switch piece {
            case .sign(let sign): text.add(sign, base, from: nil)
            case .words(let words, let marks, let position):
                if let address = marks.link, address != link { report.add(.links, address.string) }
                link = marks.link
                add(words, self.look(base, marks), from: position, to: &text)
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
                let found = Found(picture: picture, size: size, place: hasWords ? text.length : 0, language: language)
                pictures.append(found)
                if found.partsWords { needsBreak = true }
            case .unknown:
                report.add(.unknownElements)
            }
        }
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
