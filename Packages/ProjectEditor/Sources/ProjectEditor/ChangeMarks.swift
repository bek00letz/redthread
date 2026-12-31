import AppKit
import ProjectModel
import ProjectSession
import ProjectText

/// How what was cut and added since an older version looks. Cut words are crossed out and added words stand on a
/// highlight with a line under it, so nobody has to tell colours apart.
///
/// The marks are drawn, and the room between them is only room, so what is on the page stays what the project says.
extension SectionEditor {
    func showMarks() {
        let whole = NSRange(location: 0, length: storage.length)
        layout.removeTemporaryAttribute(.foregroundColor, forCharacterRange: whole)
        for stretch in shownMarks?.stretches ?? [] where stretch.mark == .cut {
            let range = NSRange(stretch.range).intersection(whole) ?? NSRange()
            layout.addTemporaryAttribute(.foregroundColor, value: ChangeLook.cut, forCharacterRange: range)
        }
        if !isDrawnLater { page.needsDisplay = true }
    }

    /// Goes to the next change, or the one before, and says whether there was one.
    @discardableResult
    public func showChange(after isForward: Bool) -> Bool {
        let starts = ((shownMarks?.stretches ?? []).map(\.range.lowerBound) + (shownMarks?.sceneBreaks ?? [:]).keys).sorted(), caret = page.selectedRange().location
        guard let next = isForward ? starts.first(where: { $0 > caret }) : starts.last(where: { $0 < caret }) else { return false }
        go(to: Place(section: section, range: next..<next))
        return true
    }
}

@MainActor
enum ChangeLook {
    static let cut = NSColor(name: "PageCut") { appearance in
        if appearance.isHighContrast { return .labelColor }
        return appearance.isDark ? NSColor(srgbRed: 0xF0 / 255, green: 0x9A / 255, blue: 0x93 / 255, alpha: 1)
            : NSColor(srgbRed: 0xA8 / 255, green: 0x36 / 255, blue: 0x30 / 255, alpha: 1)
    }
    static let added = NSColor(name: "PageAdded") { appearance in
        appearance.isDark ? NSColor(srgbRed: 0x2C / 255, green: 0x4A / 255, blue: 0x36 / 255, alpha: 1)
            : NSColor(srgbRed: 0xDC / 255, green: 0xF0 / 255, blue: 0xDF / 255, alpha: 1)
    }
    static let addedLine = NSColor(name: "PageAddedLine") { appearance in
        if appearance.isHighContrast { return .labelColor }
        return appearance.isDark ? NSColor(srgbRed: 0x86 / 255, green: 0xCB / 255, blue: 0x98 / 255, alpha: 1)
            : NSColor(srgbRed: 0x3B / 255, green: 0x82 / 255, blue: 0x4F / 255, alpha: 1)
    }

    /// Under the dots of a scene break, which can't be crossed out.
    static func note(_ mark: MarkedSection.Mark, _ look: PageLook) -> NSAttributedString {
        NSAttributedString(string: "Scene break \(mark.word)", attributes: [
            .font: NSFont.systemFont(ofSize: max(11, (look.size * 0.7).rounded()), weight: .medium),
            .foregroundColor: mark == .cut ? cut : addedLine,
        ])
    }

    /// The space between what was cut and what was added in its place. It is only room, so nothing that is copied has it.
    static func gap(_ look: PageLook) -> CGFloat { (look.size * 0.35).rounded() }

    /// Makes room where a cut and an added stretch meet. AppKit adds it on the right of a letter, so where the words run
    /// from right to left it is the second stretch that gets it.
    static func part(_ text: NSMutableAttributedString, at joint: Int, _ look: PageLook) {
        guard joint > 0, joint < text.length else { return }
        let string = text.string as NSString
        let before = string.rangeOfComposedCharacterSequence(at: joint - 1), after = string.rangeOfComposedCharacterSequence(at: joint)
        let line = string.paragraphRange(for: before)
        func runsLeft(_ letter: NSRange) -> Bool? {
            string.substring(with: letter).unicodeScalars.lazy.compactMap(Direction.isRightToLeft).first
        }
        let isLeft = runsLeft(before) ?? runsLeft(after) ?? Direction.startsRightToLeft(string.substring(with: line).unicodeScalars)
        let letter = isLeft ? after : before, gap = gap(look)
        text.addAttribute(.changeGap, value: gap, range: letter)
        if let element = text.attribute(.attachment, at: letter.location, effectiveRange: nil) as? PageElement {
            text.addAttribute(.attachment, value: element.with(gap: gap), range: letter)
        } else {
            let own = text.attribute(.kern, at: letter.location, effectiveRange: nil) as? CGFloat ?? 0
            text.addAttribute(.kern, value: own + gap, range: letter)
        }
    }

    /// A footnote that was cut gets a line through its number, a picture a line above and below and the word, and
    /// something from a newer version an outline. An added footnote stands on the highlight, like words.
    static func draw(_ mark: MarkedSection.Mark, on content: PageElement.Content, in frame: NSRect, _ size: CGFloat) {
        let color = mark == .cut ? cut : addedLine, line = thickness(size)
        color.set()
        switch content {
        case .note:
            if mark == .cut { NSRect(x: frame.minX - 1, y: frame.midY - line / 2, width: frame.width + 1, height: line).fill() }
        case .unknown:
            let edge = NSBezierPath(roundedRect: frame.insetBy(dx: line / 2, dy: line / 2), xRadius: 6, yRadius: 6)
            edge.lineWidth = line
            if mark == .cut { edge.setLineDash([4, 3], count: 2, phase: 0) }
            edge.stroke()
        case .picture:
            // Outside the picture, so that they are seen whatever is in it, and clear of its caption.
            for y in [frame.minY - 4 - line * 2, frame.maxY + 4] { NSRect(x: frame.minX, y: y, width: frame.width, height: line * 2).fill() }
            let word = NSAttributedString(string: mark.word.capitalized, attributes: [
                .font: NSFont.systemFont(ofSize: max(11, (size * 0.7).rounded()), weight: .semibold), .foregroundColor: NSColor.textBackgroundColor,
            ])
            let room = word.size()
            let tag = NSRect(x: frame.minX + 8, y: frame.minY + 8, width: room.width + 14, height: room.height + 6)
            NSBezierPath(roundedRect: tag, xRadius: tag.height / 2, yRadius: tag.height / 2).fill()
            word.draw(at: NSPoint(x: tag.minX + 7, y: tag.minY + 3))
        }
    }

    private static func thickness(_ size: CGFloat) -> CGFloat { max(1, (size / 14).rounded()) }

    /// A piece of a stretch on one line of the page.
    struct Piece: Equatable {
        /// As high as the letters of its paragraph, so it is the same on every line.
        var frame: NSRect
        var baseline: CGFloat
        var middle: CGFloat
    }

    /// Behind the words.
    static func drawAdded(_ piece: Piece, _ look: PageLook) {
        let frame = piece.frame.insetBy(dx: -1.5, dy: 0), radius = (look.size / 5).rounded(), line = thickness(look.size)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: frame, xRadius: radius, yRadius: radius).addClip()
        added.setFill()
        frame.fill()
        addedLine.setFill()
        NSRect(x: frame.minX, y: frame.maxY - line, width: frame.width, height: line).fill()
        NSGraphicsContext.restoreGraphicsState()
    }

    /// Over the words.
    static func drawCut(_ piece: Piece, _ look: PageLook) {
        let line = thickness(look.size)
        cut.setFill()
        NSRect(x: piece.frame.minX, y: (piece.middle - line / 2).rounded(), width: piece.frame.width, height: line).fill()
    }
}

extension NSAttributedString.Key {
    /// On the letter that has room on its right because a cut and an added stretch meet there. Only looks.
    static let changeGap = NSAttributedString.Key("page.changeGap")
}

extension WritingView {
    /// Where a stretch is on the page, line by line, without what is no letter and has a mark of its own.
    func pieces(of stretch: MarkedSection.Stretch, _ look: PageLook, in visible: NSRange? = nil) -> [ChangeLook.Piece] {
        pieces(of: NSRange(stretch.range), look, withNotes: stretch.mark == .added, in: visible)
    }

    /// - Parameter withNotes: whether the number of a footnote is marked like words.
    func pieces(of range: NSRange, _ look: PageLook, withNotes: Bool, in visible: NSRange? = nil) -> [ChangeLook.Piece] {
        guard let layoutManager, let textContainer, let textStorage else { return [] }
        let whole = NSRange(location: 0, length: textStorage.length)
        guard let range = range.intersection(visible ?? whole), range.length > 0 else { return [] }
        var words: [NSRange] = []
        textStorage.enumerateAttribute(.attachment, in: range) { value, part, _ in
            if let element = value as? PageElement {
                guard case .note = element.content, withNotes else { return }
            }
            if let last = words.last, last.upperBound == part.location { words[words.count - 1].length += part.length } else { words.append(part) }
        }
        return words.flatMap { pieces(of: $0, look, layoutManager, textContainer, textStorage) }
    }

    private func pieces(
        of range: NSRange, _ look: PageLook, _ layoutManager: NSLayoutManager, _ container: NSTextContainer, _ text: NSTextStorage
    ) -> [ChangeLook.Piece] {
        var pieces: [ChangeLook.Piece] = []
        let glyphs = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil), origin = textContainerOrigin
        let string = text.string as NSString
        layoutManager.enumerateLineFragments(forGlyphRange: glyphs) { line, _, _, all, _ in
            guard let shared = all.intersection(glyphs) else { return }
            var part = layoutManager.characterRange(forGlyphRange: shared, actualGlyphRange: nil)
            let ends = layoutManager.characterRange(forGlyphRange: all, actualGlyphRange: nil).upperBound
            // The space at the end of a full line reaches to the edge of the column.
            if part.upperBound == ends {
                while part.length > 0, CharacterSet.whitespacesAndNewlines.contains(Unicode.Scalar(string.character(at: part.upperBound - 1)) ?? "x") { part.length -= 1 }
            }
            guard part.length > 0 else { return }
            let header = (text.attribute(.paragraphTag, at: part.location, effectiveRange: nil) as? AttributeBox<ParagraphTag>)?.value.block
            let font = header.flatMap { look.attributes($0, .none, startsScene: false)[.font] as? NSFont } ?? PageLook.font(look.size)
            let baseline = origin.y + line.maxY - layoutManager.typesetter.baselineOffset(in: layoutManager, glyphIndex: shared.location)
            text.enumerateAttribute(.changeGap, in: part) { gap, run, _ in
                let own = layoutManager.glyphRange(forCharacterRange: run, actualCharacterRange: nil)
                layoutManager.enumerateEnclosingRects(
                    forGlyphRange: own, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0), in: container
                ) { rect, _ in
                    let x = origin.x + rect.minX, width = max(0, rect.width - (gap as? CGFloat ?? 0))
                    let frame = NSRect(x: x, y: (baseline - font.ascender).rounded(), width: width, height: (font.ascender - font.descender).rounded())
                    // Letters side by side are one piece, whichever way they run.
                    if let last = pieces.last, last.baseline == baseline, frame.minX - last.frame.maxX < 0.5, last.frame.minX - frame.maxX < 0.5 {
                        pieces[pieces.count - 1].frame = last.frame.union(frame)
                    } else {
                        pieces.append(ChangeLook.Piece(frame: frame, baseline: baseline, middle: baseline - font.xHeight / 2))
                    }
                }
            }
        }
        return pieces
    }

    func drawChanges(_ mark: MarkedSection.Mark, _ owner: any WritingViewOwner, _ visible: NSRange) {
        for stretch in owner.shownMarks?.stretches ?? [] where stretch.mark == mark {
            for piece in pieces(of: stretch, owner.look, in: visible) {
                if mark == .added { ChangeLook.drawAdded(piece, owner.look) } else { ChangeLook.drawCut(piece, owner.look) }
            }
        }
    }
}
