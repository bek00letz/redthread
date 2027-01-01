import AppKit
import ProjectModel
import ProjectSession

/// Where the words that were found are on the page, and those the author only looks at.
///
/// Every one stands in a thin frame, and the current one in a strong frame, so nobody has to tell colours apart: a
/// selection has no frame, words of an older version have a line, and spelling has dots.
struct FoundMarks {
    struct Place: Equatable {
        /// Characters of the page, or of the title.
        var range: Range<Int>
        var isCurrent: Bool
    }

    private var matches: [FindMatch] = []
    private var current: FindMatch.ID?
    /// In the order of the page.
    private(set) var words: [Place] = []
    private(set) var title: [Place] = []
    /// What a card led to. It is marked like the current one of a search, and is no selection (`Looking.swift`).
    var looked: Range<Int>?

    var isEmpty: Bool { words.isEmpty && title.isEmpty && looked == nil }

    mutating func show(_ matches: [FindMatch], _ current: FindMatch.ID?) {
        self.matches = matches
        self.current = current
    }

    /// Finds the places anew. Whatever is about a text that reads otherwise is left out.
    mutating func place(in section: ProjectSection) {
        words = []
        title = []
        if matches.isEmpty { return }
        for (match, range) in PagePlaces(section).all(matches) {
            let place = Place(range: range, isCurrent: match.id == current)
            // A footnote is one number, however much was found in it.
            if let same = words.last, same.range == range { words[words.count - 1].isCurrent = same.isCurrent || place.isCurrent } else { words.append(place) }
        }
        for match in matches where match.text.section == section.id && match.text.kind == .title && match.text.text == section.title {
            title.append(Place(range: match.range, isCurrent: match.id == current))
        }
    }

    /// Where a frame has to come, go or look different.
    func changes(since old: FoundMarks) -> [Range<Int>] {
        var changed: [Range<Int>] = [], mine = words[...], others = old.words[...]
        while let one = mine.first, let other = others.first {
            if one == other {
                mine.removeFirst()
                others.removeFirst()
            } else if (one.range.lowerBound, one.range.upperBound) <= (other.range.lowerBound, other.range.upperBound) {
                changed.append(one.range)
                mine.removeFirst()
            } else {
                changed.append(other.range)
                others.removeFirst()
            }
        }
        return changed + mine.map(\.range) + others.map(\.range)
    }

    /// Goes along with an edit until the words are looked for again, so that nothing flickers under the hands.
    /// - Returns: whether one is gone.
    mutating func follow(_ old: Range<Int>, _ growth: Int) -> Bool {
        let hadLooked = looked != nil
        looked = looked?.moved(byReplacing: old, growth: growth)
        let isLookedGone = hadLooked && looked == nil
        guard let first = words.firstIndex(where: { $0.range.upperBound > old.lowerBound }) else { return isLookedGone }
        let count = words.count
        var kept = Array(words[..<first])
        for var place in words[first...] {
            guard let range = place.range.moved(byReplacing: old, growth: growth) else { continue }
            place.range = range
            kept.append(place)
        }
        words = kept
        return kept.count != count || isLookedGone
    }
}

extension SectionEditor {
    /// Marks what was found. Matches in other sections may be among them.
    public func showFound(_ matches: [FindMatch], current: FindMatch.ID?) {
        if matches.isEmpty, foundMarks.isEmpty { return foundMarks.show([], nil) }
        foundMarks.show(matches, current)
        placeFound()
    }

    func placeFound() {
        guard let current = shownSection else { return }
        let old = foundMarks
        foundMarks.place(in: current)
        if old.title != foundMarks.title { page.setNeedsDisplay(titleView.frame.insetBy(dx: -4, dy: -4)) }
        // While the author writes, nearly all of them are where they were, and the page needn't be drawn again.
        page.redrawFound(foundMarks.changes(since: old))
    }

    /// Shows a place that was found, without taking the keyboard from where it is.
    public func go(to match: FindMatch) {
        finishTyping()
        show(match.text.section)
        guard let current = session.project.sections[section] else { return }
        if case .sceneTitle(let scene) = match.text.kind { return reveal(scene) }
        if match.text.kind == .title { return bringIntoView(titleView.frame) }
        if let range = PagePlaces(current).range(of: match) { select(inView: range) }
    }

    /// As everywhere on the Mac, what was found is selected.
    private func select(inView range: Range<Int>) {
        page.setSelectedRange(NSRange(range))
        foundSelection = page.selectedRange()
        bringIntoView(range)
    }

    func bringIntoView(_ range: Range<Int>) {
        layout.ensureLayout(forCharacterRange: NSRange(location: 0, length: min(storage.length, range.upperBound)))
        bringIntoView(page.frame(of: range.lowerBound).union(page.frame(of: max(range.lowerBound, range.upperBound - 1))))
    }

    /// Puts the keyboard where the words are: on the page, in the title, or in the footnote.
    public func enter(_ match: FindMatch) {
        guard match.text.section == section, let current = session.project.sections[section] else { return focus() }
        switch match.text.kind {
        case .title where match.text.text == current.title:
            focusTitle()
            titleView.currentEditor()?.selectedRange = NSRange(match.range)
        case .footnote(let id, _):
            guard let (note, position) = current.footnote(id), openNote(at: position) else { return focus() }
            var start = 0
            for block in note.content {
                if .block(block.id) == match.text.place, ExactString(block.plainText) == match.text.text {
                    self.note?.page.setSelectedRange(NSRange(location: start + match.range.lowerBound, length: match.range.count))
                }
                start += block.length + 1
            }
        default: focus()
        }
    }

    /// Moves the page only if it has to, and then so that there is something to read above and below.
    private func bringIntoView(_ place: NSRect) {
        page.sizeToFit()
        let clip = scrollView.contentView, insets = clip.contentInsets
        let height = clip.bounds.height - insets.top - insets.bottom, top = clip.bounds.minY + insets.top
        let air = min(32, height / 8)
        if place.minY >= top + air, place.maxY <= top + height - air { return }
        let target = NSPoint(x: 0, y: place.minY - insets.top - (height / 3).rounded())
        clip.scroll(to: clip.constrainBoundsRect(NSRect(origin: target, size: clip.bounds.size)).origin)
        scrollView.reflectScrolledClipView(clip)
        onMove()
    }
}

/// The frames of one kind, drawn in one go: there can be hundreds in view.
@MainActor
enum FoundLook {
    /// How far a frame reaches past its words.
    static let reach = NSSize(width: 2.5, height: 1)

    private static func shapes(_ frames: [NSRect], _ look: PageLook, inset: CGFloat) -> NSBezierPath {
        let radius = max(3, (look.size / 5).rounded()) - inset, path = NSBezierPath()
        for frame in frames {
            path.appendRoundedRect(frame.insetBy(dx: inset - reach.width, dy: inset - reach.height), xRadius: radius, yRadius: radius)
        }
        return path
    }

    /// Behind the words. It covers the page instead of tinting it: measured, a see-through colour here nearly doubles
    /// what it takes to draw the page.
    static func fill(_ frames: [NSRect], _ look: PageLook, isCurrent: Bool) {
        let line = PageColor.line, page = NSColor.textBackgroundColor
        (page.blended(withFraction: isCurrent ? 0.28 : 0.1, of: line) ?? line.withAlphaComponent(isCurrent ? 0.28 : 0.1)).setFill()
        shapes(frames, look, inset: 0).fill()
    }

    /// Over them, because a selection may lie on what is behind.
    static func frame(_ frames: [NSRect], _ look: PageLook, isCurrent: Bool, in appearance: NSAppearance) {
        let width: CGFloat = isCurrent ? 2 : 1
        PageColor.line.withAlphaComponent(isCurrent || appearance.isHighContrast ? 1 : 0.65).setStroke()
        let edges = shapes(frames, look, inset: width / 2)
        edges.lineWidth = width
        edges.stroke()
    }
}

extension WritingView {
    enum FoundLayer { case behind, over }

    /// The frames to draw, those of the current place under true.
    /// - Parameter visible: the characters that are to be drawn.
    func findFrames(_ owner: any WritingViewOwner, _ visible: NSRange) -> [Bool: [NSRect]] {
        var kinds: [Bool: [NSRect]] = [:]
        for place in owner.foundMarks.words {
            if place.range.lowerBound >= visible.upperBound { break }
            if place.range.upperBound > visible.location { kinds[place.isCurrent, default: []] += frames(of: place.range, owner.look) }
        }
        if let looked = owner.foundMarks.looked, looked.lowerBound < visible.upperBound, looked.upperBound > visible.location {
            kinds[true, default: []] += frames(of: looked, owner.look)
        }
        for (frame, isCurrent) in owner.foundInTitle { kinds[isCurrent, default: []].append(frame) }
        return kinds
    }

    func drawFound(_ layer: FoundLayer, _ owner: any WritingViewOwner) {
        for isCurrent in [false, true] {
            guard let frames = foundFrames?[isCurrent] else { continue }
            switch layer {
            case .behind: FoundLook.fill(frames, owner.look, isCurrent: isCurrent)
            case .over: FoundLook.frame(frames, owner.look, isCurrent: isCurrent, in: effectiveAppearance)
            }
        }
    }

    /// Draws the page again where frames changed, as far as it is in view.
    func redrawFound(_ changed: [Range<Int>]) {
        guard !changed.isEmpty, let owner, let layoutManager, let textContainer else { return }
        let visible = characters(in: visibleRect, layoutManager, textContainer), seen = changed.filter { NSRange($0).intersection(visible) != nil }
        // Asking where so many are costs more than drawing the page.
        if seen.count > 40 || visible.length == 0 { return needsDisplay = true }
        for range in seen where range.upperBound <= textStorage?.length ?? 0 {
            for frame in frames(of: range, owner.look) { setNeedsDisplay(frame.insetBy(dx: -4, dy: -3)) }
        }
    }

    /// Where characters are, line by line. A picture is framed as a whole, because its caption is part of it.
    func frames(of range: Range<Int>, _ look: PageLook) -> [NSRect] {
        if range.count == 1, let element = textStorage?.attribute(.attachment, at: range.lowerBound, effectiveRange: nil) as? PageElement,
           case .picture = element.content {
            return [frame(of: range.lowerBound).insetBy(dx: -3, dy: -4)]
        }
        return pieces(of: NSRange(range), look, withNotes: true).map(\.frame)
    }
}

/// The words that were found last are selected, so that the cursor is there afterwards. While the keyboard is in the
/// field, the frame alone says where they are. The grey of a resting selection behind it would only be in the way.
final class PageLayout: NSLayoutManager {
    override func fillBackgroundRectArray(_ rects: UnsafePointer<NSRect>, count: Int, forCharacterRange range: NSRange, color: NSColor) {
        // AppKit draws on the main thread, without saying so.
        let view = firstTextView
        let isFramed = MainActor.assumeIsolated {
            guard let page = view as? WritingView, page.window?.firstResponder !== page, page.selectedRange().length > 0 else { return false }
            let selection = page.selectedRange()
            return NSIntersectionRange(range, selection).length > 0
                && page.owner?.foundMarks.words.contains { $0.isCurrent && NSRange($0.range) == selection } == true
        }
        if !isFramed { super.fillBackgroundRectArray(rects, count: count, forCharacterRange: range, color: color) }
    }

    /// Here AppKit puts the selection right after a change of the text, whoever made it. It moves only what the change touches.
    override func processEditing(
        for textStorage: NSTextStorage, edited editMask: NSTextStorageEditActions, range newCharRange: NSRange, changeInLength delta: Int,
        invalidatedRange invalidatedCharRange: NSRange
    ) {
        super.processEditing(for: textStorage, edited: editMask, range: newCharRange, changeInLength: delta, invalidatedRange: invalidatedCharRange)
        guard delta < 0 else { return }
        let view = firstTextView
        MainActor.assumeIsolated { (view as? WritingView)?.keepSelectionInText() }
    }
}

extension WritingViewOwner {
    /// Only the page has any. A footnote is open while the author writes in it.
    var foundMarks: FoundMarks { FoundMarks() }
    var foundInTitle: [(frame: NSRect, isCurrent: Bool)] { [] }
    func keyboardComes(isClick: Bool) {}
    var tintedWords: [Range<Int>] { [] }
    var tintedName: String { "" }
    var isTrying: Bool { false }
    func endTrying() {}
}

extension SectionEditor {
    var foundInTitle: [(frame: NSRect, isCurrent: Bool)] {
        guard let title = titleView as? PageTitle else { return [] }
        return foundMarks.title.flatMap { place in
            title.frames(of: place.range).map { ($0.offsetBy(dx: title.frame.minX, dy: title.frame.minY), place.isCurrent) }
        }
    }
}

extension PageTitle {
    /// Where characters of the title are in it, line by line.
    func frames(of range: Range<Int>) -> [NSRect] {
        guard let cell else { return [] }
        let room = cell.titleRect(forBounds: bounds), (text, layout, container) = laidOut(in: room.width)
        guard range.upperBound <= text.length else { return [] }
        let glyphs = layout.glyphRange(forCharacterRange: NSRange(range), actualCharacterRange: nil)
        var frames: [NSRect] = []
        layout.enumerateEnclosingRects(
            forGlyphRange: glyphs, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0), in: container
        ) { rect, _ in
            frames.append(rect.offsetBy(dx: room.minX, dy: room.minY))
        }
        return frames
    }
}
