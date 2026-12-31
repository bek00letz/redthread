import AppKit
import ProjectModel
import ProjectSession

/// Where the words that were found are on the page.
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

    var isEmpty: Bool { words.isEmpty && title.isEmpty }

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

    /// Goes along with an edit until the words are looked for again, so that nothing flickers under the hands.
    /// - Returns: whether one is gone.
    mutating func follow(_ old: Range<Int>, _ growth: Int) -> Bool {
        guard let first = words.firstIndex(where: { $0.range.upperBound > old.lowerBound }) else { return false }
        let count = words.count
        var kept = Array(words[..<first])
        for var place in words[first...] {
            if place.range.lowerBound >= old.upperBound {
                place.range = (place.range.lowerBound + growth)..<(place.range.upperBound + growth)
            } else if place.range.upperBound > old.lowerBound {
                continue
            }
            kept.append(place)
        }
        words = kept
        return kept.count != count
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
        guard let current = session.project.sections[section] else { return }
        foundMarks.place(in: current)
        page.needsDisplay = true
    }

    /// Shows a place that was found, without taking the keyboard from where it is.
    public func go(to match: FindMatch) {
        finishTyping()
        show(match.text.section)
        guard let current = session.project.sections[section] else { return }
        if case .sceneTitle(let scene) = match.text.kind { return reveal(scene) }
        if match.text.kind == .title { return bringIntoView(titleView.frame) }
        guard let range = PagePlaces(current).range(of: match) else { return }
        page.setSelectedRange(NSRange(range))
        layout.ensureLayout(forCharacterRange: NSRange(location: 0, length: min(storage.length, range.upperBound)))
        bringIntoView(page.frame(of: range.lowerBound).union(page.frame(of: range.upperBound - 1)))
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

@MainActor
enum FoundLook {
    private static func shape(_ frame: NSRect, _ look: PageLook, inset: CGFloat) -> NSBezierPath {
        let radius = max(3, (look.size / 5).rounded()), frame = frame.insetBy(dx: -2.5 + inset, dy: -1 + inset)
        return NSBezierPath(roundedRect: frame, xRadius: radius - inset, yRadius: radius - inset)
    }

    /// Behind the words.
    static func fill(_ frame: NSRect, _ look: PageLook, isCurrent: Bool) {
        PageColor.line.withAlphaComponent(isCurrent ? 0.28 : 0.1).setFill()
        shape(frame, look, inset: 0).fill()
    }

    /// Over them, because a selection may lie on what is behind.
    static func frame(_ frame: NSRect, _ look: PageLook, isCurrent: Bool, in appearance: NSAppearance) {
        let width: CGFloat = isCurrent ? 2 : 1
        PageColor.line.withAlphaComponent(isCurrent || appearance.isHighContrast ? 1 : 0.65).setStroke()
        let edge = shape(frame, look, inset: width / 2)
        edge.lineWidth = width
        edge.stroke()
    }
}

extension WritingView {
    enum FoundLayer { case behind, over }

    /// - Parameter visible: the characters that are to be drawn.
    func drawFound(_ layer: FoundLayer, _ owner: any WritingViewOwner, _ visible: NSRange) {
        func draw(_ frame: NSRect, _ isCurrent: Bool) {
            switch layer {
            case .behind: FoundLook.fill(frame, owner.look, isCurrent: isCurrent)
            case .over: FoundLook.frame(frame, owner.look, isCurrent: isCurrent, in: effectiveAppearance)
            }
        }
        for place in owner.foundMarks.words {
            if place.range.lowerBound >= visible.upperBound { break }
            guard place.range.upperBound > visible.location else { continue }
            for frame in frames(of: place.range, owner.look) { draw(frame, place.isCurrent) }
        }
        for (frame, isCurrent) in owner.foundInTitle { draw(frame, isCurrent) }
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
        nonisolated(unsafe) let view = firstTextView
        let isFramed = MainActor.assumeIsolated {
            guard let page = view as? WritingView, page.window?.firstResponder !== page, page.selectedRange().length > 0 else { return false }
            let selection = page.selectedRange()
            return NSIntersectionRange(range, selection).length > 0
                && page.owner?.foundMarks.words.contains { $0.isCurrent && NSRange($0.range) == selection } == true
        }
        if !isFramed { super.fillBackgroundRectArray(rects, count: count, forCharacterRange: range, color: color) }
    }
}

extension WritingViewOwner {
    /// Only the page has any. A footnote is open while the author writes in it.
    var foundMarks: FoundMarks { FoundMarks() }
    var foundInTitle: [(frame: NSRect, isCurrent: Bool)] { [] }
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
    /// Where characters of the title are in it, line by line. The field doesn't say, so they are laid out the same way.
    func frames(of range: Range<Int>) -> [NSRect] {
        guard let font, let cell else { return [] }
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byWordWrapping
        style.baseWritingDirection = baseWritingDirection
        let text = NSTextStorage(string: stringValue, attributes: [.font: font, .paragraphStyle: style]), layout = NSLayoutManager()
        guard range.upperBound <= text.length else { return [] }
        let room = cell.titleRect(forBounds: bounds), container = NSTextContainer(size: NSSize(width: room.width, height: .greatestFiniteMagnitude))
        // The space a field leaves at both sides.
        container.lineFragmentPadding = 2
        layout.addTextContainer(container)
        text.addLayoutManager(layout)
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
