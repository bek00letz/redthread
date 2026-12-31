import AppKit
import ProjectModel
import ProjectSession
import ProjectText

/// What the text view currently holds, paragraph by paragraph.
///
/// The model is the truth and the view only shows it. After any change, typed or not, `update` compares the
/// section with what is shown and corrects exactly the paragraphs that differ. There is no other way text
/// gets onto the page, so the page cannot drift away from what is saved.
@MainActor
struct ShownText {
    private struct Paragraph: Equatable {
        var block: TextBlock
        var scene: SceneHeader?
        var startsScene: Bool
        /// The last line of a poem, which has a gap below it.
        var endsVerse = false
        var quotation: QuotationMarks?
        /// The numbers of its footnotes.
        var noteNumbers: [Int] = []
        /// What was cut and added in it, while an older version is looked at.
        var changes: Changes?

        var isRightToLeft: Bool { Direction.startsRightToLeft(block.plainText.unicodeScalars) }

        /// Whether a footnote or a picture stands between the last word and the end of the paragraph.
        var hasNotesAfterQuotation: Bool {
            guard let quotation, quotation.end < block.length else { return false }
            return block.plainText.reversed().prefix { $0 == "\u{FFFC}" || $0.isWhitespace }.contains("\u{FFFC}")
        }
    }

    private struct Changes: Equatable {
        /// For every footnote, picture and unknown element, in order.
        var elements: [MarkedSection.Mark?] = []
        /// Where a cut and an added stretch meet, counted from the start of the paragraph.
        var joints: [Int] = []
    }

    /// A mark the app puts at a quote. It is drawn beside the words and never among them, so it cannot be
    /// selected, searched for, counted or saved.
    struct QuoteMark: Equatable {
        enum Place { case before, after, beforeNotes }
        var words: String
        var place: Place
        /// The letter it stands at: the first of the paragraph, its line break, or the last one before the notes.
        var position: Int
        var isRightToLeft: Bool
        /// What they stand around: a quote, or an aside in a script.
        var kind = BlockKind.quote
    }

    /// What is drawn on the page beside the letters.
    struct Drawn: Equatable {
        /// Where each scene after the first begins.
        var sceneStarts: [Int] = []
        /// Neighbouring paragraphs of one letter are one range.
        var letters: [Range<Int>] = []
        var quoteMarks: [QuoteMark] = []
        /// What the author left open, with its brackets.
        var holes: [Range<Int>] = []
    }

    private var paragraphs: [Paragraph] = []
    /// Length of each paragraph with its line break.
    private var lengths: [Int] = []
    /// Paragraphs left alone because a character was being composed in them.
    private var unfinished: Set<BlockID> = []

    private(set) var drawn = Drawn()
    private(set) var length = 0

    /// What is drawn in a part of the page besides its words, counted from where that part begins.
    func drawn(in part: Range<Int>) -> Drawn {
        // One letter further on both sides, because an edge that begins or ends right there is drawn otherwise.
        let start = part.lowerBound, wide = (start - 1)..<(part.upperBound + 1)
        return Drawn(
            sceneStarts: drawn.sceneStarts.filter(wide.contains).map { $0 - start },
            letters: drawn.letters.filter(wide.overlaps).map { let shared = $0.clamped(to: wide); return (shared.lowerBound - start)..<(shared.upperBound - start) },
            quoteMarks: drawn.quoteMarks.filter { wide.contains($0.position) }.map { var mark = $0; mark.position -= start; return mark },
            holes: drawn.holes.filter(wide.overlaps).map { ($0.lowerBound - start)..<($0.upperBound - start) }
        )
    }

    /// What the paragraphs were made from.
    private struct Source: Equatable { var section: ProjectSection, language: LanguageTag, notesBefore: Int, changes: MarkedSection? }
    private var source: Source?

    /// Whether the page has exactly this already. Nearly every letter is typed in another chapter than the one on the second
    /// page, and comparing two copies of the same text takes no time.
    func shows(_ section: ProjectSection, _ language: LanguageTag, notesBefore: Int, changes: MarkedSection?, in storage: NSTextStorage) -> Bool {
        unfinished.isEmpty && storage.length == length
            && source == Source(section: section, language: language, notesBefore: notesBefore, changes: changes)
    }

    private static func paragraphs(of section: ProjectSection, _ language: LanguageTag, _ form: ProjectForm, _ notesBefore: Int, _ changes: MarkedSection?) -> [Paragraph] {
        var result: [Paragraph] = [], notes = notesBefore
        func add(_ blocks: [TextBlock], _ scene: SceneHeader?) {
            let marks = QuotationMarks.around(blocks, in: language)
            for (index, block) in blocks.enumerated() {
                let startsScene = scene != nil && index == 0 && !result.isEmpty
                // The brackets of an aside are the page's as well. They close behind everything that is in it.
                let brackets = block.kind != .parenthetical ? nil : form.brackets(around: block).map { QuotationMarks(before: $0.opening, after: $0.closing, end: block.length) }
                let count = block.inlines.count { if case .footnote = $0 { true } else { false } }
                result.append(Paragraph(
                    block: block, scene: scene, startsScene: startsScene, quotation: marks[index] ?? brackets,
                    noteNumbers: Array((notes + 1)..<(notes + 1 + count))
                ))
                notes += count
            }
        }
        add(section.opening, nil)
        for scene in section.scenes { add(scene.blocks, scene.header) }
        if let changes { mark(&result, changes) }
        for index in result.indices where result[index].block.kind == .verse {
            result[index].endsVerse = index + 1 == result.count || result[index + 1].block.kind != .verse
        }
        return result
    }

    private static func mark(_ paragraphs: inout [Paragraph], _ changes: MarkedSection) {
        var position = 0, numbers = changes.noteNumbers[...], joints = changes.joints[...]
        for index in paragraphs.indices {
            let block = paragraphs[index].block, end = position + block.length, count = paragraphs[index].noteNumbers.count
            paragraphs[index].noteNumbers = Array(numbers.prefix(count))
            numbers = numbers.dropFirst(count)
            var own = Changes(), place = position
            for inline in block.inlines {
                if inline.isElement { own.elements.append(changes.mark(at: place)) }
                place += inline.length
            }
            while let joint = joints.first, joint <= end {
                // Between two paragraphs there is a new line already.
                if joint > position { own.joints.append(joint - position) }
                joints = joints.dropFirst()
            }
            if !own.joints.isEmpty || own.elements.contains(where: { $0 != nil }) { paragraphs[index].changes = own }
            position = end + 1
        }
    }

    private static func render(_ paragraphs: some Sequence<Paragraph>, _ language: LanguageTag, _ look: PageLook) -> NSMutableAttributedString {
        let text = NSMutableAttributedString()
        for paragraph in paragraphs {
            let start = text.length, isRightToLeft = paragraph.isRightToLeft, isInCapitals = look.form.shown(paragraph.block.kind) == .inCapitals
            text.append(SectionText.render(paragraph.block, in: paragraph.scene) { header, marks in
                var looks = look.attributes(header, marks, startsScene: paragraph.startsScene, endsVerse: paragraph.endsVerse, isRightToLeft: isRightToLeft)
                // The words stay as they were typed. Only the shapes drawn for them are others.
                if isInCapitals { looks[.shownInCapitals] = (marks.language ?? header.language ?? language).name.string }
                return looks
            })
            showElements(of: paragraph.block, in: text, at: start, numbers: paragraph.noteNumbers, marks: paragraph.changes?.elements ?? [], look)
            HoleLook.pale(paragraph.block, in: text, at: start)
            if let marks = paragraph.quotation, let after = marks.after, paragraph.hasNotesAfterQuotation {
                // The numbers of the notes follow the closing mark, so there has to be room for it before them.
                // AppKit adds it on the right of a letter, whichever way the text runs.
                let last = (text.string as NSString).rangeOfComposedCharacterSequence(at: start + marks.end - (isRightToLeft ? 0 : 1))
                text.addAttribute(.kern, value: look.width(ofQuoteMark: after), range: last)
            }
            for joint in paragraph.changes?.joints ?? [] { ChangeLook.part(text, at: start + joint, look) }
        }
        return text
    }

    /// Footnotes, pictures and what a newer version made get something to be seen by.
    static func showElements(of block: TextBlock, in text: NSMutableAttributedString, at start: Int, numbers: [Int] = [], marks: [MarkedSection.Mark?] = [], _ look: PageLook) {
        var position = start, numbers = numbers[...], marks = marks[...]
        for inline in block.inlines {
            if inline.isElement {
                var number = 0
                if case .footnote = inline { number = numbers.popFirst() ?? 0 }
                text.addAttributes(
                    look.element(inline, number: number, mark: marks.popFirst() ?? nil, in: block.header), range: NSRange(location: position, length: 1)
                )
            }
            position += inline.length
        }
    }

    /// A section exactly as it looks when it is opened.
    static func render(_ section: ProjectSection, _ language: LanguageTag, _ look: PageLook, notesBefore: Int, changes: MarkedSection? = nil) -> NSAttributedString {
        render(paragraphs(of: section, language, look.form, notesBefore, changes), language, look)
    }

    /// Shows a section from nothing.
    /// - Parameters:
    ///   - notesBefore: how many footnotes the book has before this section.
    ///   - changes: what was cut and added in it, while an older version is looked at.
    mutating func fill(
        _ storage: NSTextStorage, with section: ProjectSection, _ language: LanguageTag, _ look: PageLook, notesBefore: Int,
        changes: MarkedSection? = nil
    ) {
        paragraphs = Self.paragraphs(of: section, language, look.form, notesBefore, changes)
        source = Source(section: section, language: language, notesBefore: notesBefore, changes: changes)
        lengths = paragraphs.map { $0.block.length + 1 }
        unfinished = []
        storage.setAttributedString(Self.render(paragraphs, language, look))
        measure()
    }

    private mutating func measure() {
        var position = 0
        drawn = Drawn()
        for (paragraph, length) in zip(paragraphs, lengths) {
            if paragraph.startsScene { drawn.sceneStarts.append(position) }
            if paragraph.block.kind == .letter {
                if !paragraph.startsScene, let last = drawn.letters.last, last.upperBound == position {
                    drawn.letters[drawn.letters.count - 1] = last.lowerBound..<(position + length)
                } else {
                    drawn.letters.append(position..<(position + length))
                }
            }
            if let marks = paragraph.quotation {
                let isRightToLeft = paragraph.isRightToLeft
                func add(_ words: String, _ place: QuoteMark.Place, _ position: Int) {
                    drawn.quoteMarks.append(QuoteMark(words: words, place: place, position: position, isRightToLeft: isRightToLeft, kind: paragraph.block.kind))
                }
                if let before = marks.before { add(before, .before, position) }
                if let after = marks.after {
                    if paragraph.hasNotesAfterQuotation { add(after, .beforeNotes, position + marks.end - 1) } else { add(after, .after, position + length - 1) }
                }
            }
            position += length
        }
        drawn.holes = paragraphs.lazy.map(\.block).onPage(\.holes)
        length = position
    }

    /// Makes the page show the section.
    /// - Parameters:
    ///   - touched: what the view changed by itself since the last update, as a range of the text before. Those
    ///     paragraphs are always compared with the page, even if the project says they did not change. When a line
    ///     break is deleted, for example, the page keeps one paragraph's break and the project may keep the other's.
    ///   - composing: a character that is still being composed. Its looks belong to the input method.
    mutating func update(
        _ storage: NSTextStorage, to section: ProjectSection, _ language: LanguageTag, _ look: PageLook, notesBefore: Int,
        changes: MarkedSection? = nil, touched: Range<Int>?, composing: NSRange?
    ) {
        let new = Self.paragraphs(of: section, language, look.form, notesBefore, changes)
        source = Source(section: section, language: language, notesBefore: notesBefore, changes: changes)
        let settled = composing == nil ? unfinished : []
        func isSame(_ old: Paragraph, _ new: Paragraph) -> Bool { old == new && !settled.contains(new.block.id) }
        let (firstTouched, lastTouched) = paragraphs(touching: touched)

        let shared = min(paragraphs.count, new.count)
        var start = 0
        while start < min(shared, firstTouched), isSame(paragraphs[start], new[start]) { start += 1 }
        if touched == nil, start == new.count, start == paragraphs.count, storage.length == length {
            if composing == nil { unfinished = [] }
            return
        }
        var end = 0
        while end < min(shared - start, paragraphs.count - 1 - lastTouched), isSame(paragraphs[paragraphs.count - 1 - end], new[new.count - 1 - end]) { end += 1 }

        let before = lengths[..<start].reduce(0, +)
        let after = lengths[(lengths.count - end)...].reduce(0, +)
        let changed = new[start..<(new.count - end)]
        let low = min(before, storage.length)
        let range = NSRange(location: low, length: max(0, storage.length - after - low))
        let fresh = Self.render(changed, language, look)

        storage.beginEditing()
        // The words are mostly there already, usually because they were just typed. Only what differs is exchanged, so that a
        // caret and the line being read stay where they are, whoever made the change.
        if let (old, part) = Self.difference(storage.string as NSString, range, fresh.string as NSString) {
            storage.replaceCharacters(in: old, with: fresh.attributedSubstring(from: part))
        }
        Self.dress(storage, NSRange(location: low, length: fresh.length), as: fresh, sparing: composing)
        storage.endEditing()

        if composing != nil { unfinished.formUnion(changed.map(\.block.id)) } else { unfinished = [] }
        lengths.replaceSubrange(start..<(paragraphs.count - end), with: changed.map { $0.block.length + 1 })
        paragraphs = new
        measure()
    }

    /// The one stretch in which a range of a text differs from another text, in both of them. Nil if they are the same.
    private static func difference(_ text: NSString, _ range: NSRange, _ fresh: NSString) -> (old: NSRange, new: NSRange)? {
        func units(_ text: NSString, _ range: NSRange) -> [unichar] {
            var units = [unichar](repeating: 0, count: range.length)
            text.getCharacters(&units, range: range)
            return units
        }
        let old = units(text, range), new = units(fresh, NSRange(location: 0, length: fresh.length))
        if old == new { return nil }
        let shared = min(old.count, new.count)
        var head = 0, tail = 0
        while head < shared, old[head] == new[head] { head += 1 }
        if head > 0, UTF16.isLeadSurrogate(old[head - 1]) { head -= 1 }
        while tail < shared - head, old[old.count - 1 - tail] == new[new.count - 1 - tail] { tail += 1 }
        if tail > 0, UTF16.isTrailSurrogate(old[old.count - tail]) { tail -= 1 }
        return (
            NSRange(location: range.location + head, length: old.count - head - tail),
            NSRange(location: head, length: new.count - head - tail)
        )
    }

    /// The first and last paragraph a change reached. Without a change, nothing holds the comparison back.
    private func paragraphs(touching range: Range<Int>?) -> (first: Int, last: Int) {
        guard let range else { return (paragraphs.count, -1) }
        var first = paragraphs.count, last = -1, position = 0
        for (index, length) in lengths.enumerated() {
            if range.lowerBound < position + length, range.upperBound >= position {
                first = min(first, index)
                last = index
            }
            position += length
            if position > range.upperBound { break }
        }
        // At the very end of the text.
        return last < 0 ? (max(0, paragraphs.count - 1), paragraphs.count - 1) : (first, last)
    }

    private static func dress(
        _ storage: NSTextStorage, _ range: NSRange, as fresh: NSAttributedString, sparing spared: NSRange?
    ) {
        fresh.enumerateAttributes(in: NSRange(location: 0, length: fresh.length)) { attributes, run, _ in
            var pieces = [NSRange(location: range.location + run.location, length: run.length)]
            if let spared, let piece = pieces.first, let overlap = piece.intersection(spared), overlap.length > 0 {
                pieces = [
                    NSRange(location: piece.location, length: overlap.location - piece.location),
                    NSRange(location: overlap.upperBound, length: piece.upperBound - overlap.upperBound),
                ]
            }
            for piece in pieces where piece.length > 0 {
                // Setting what is already set would make the page lay itself out again for nothing.
                var isDressed = true
                storage.enumerateAttributes(in: piece) { current, _, stop in
                    if !(current as NSDictionary).isEqual(to: attributes) {
                        isDressed = false
                        stop.pointee = true
                    }
                }
                if !isDressed { storage.setAttributes(attributes, range: piece) }
            }
        }
    }

    /// The characters of the shown section in a range, as they were before the latest typing.
    func text(in range: Range<Int>) -> [unichar] {
        var units: [unichar] = []
        var position = 0
        for (paragraph, length) in zip(paragraphs, lengths) {
            let low = max(range.lowerBound, position), high = min(range.upperBound, position + length)
            if low < high {
                let all = Array((paragraph.block.plainText + "\n").utf16)
                units += all[(low - position)..<(high - position)]
            }
            position += length
            if position >= range.upperBound { break }
        }
        return units
    }
}
