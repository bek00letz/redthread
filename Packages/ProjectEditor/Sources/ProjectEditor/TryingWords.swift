import AppKit
import ProjectModel
import ProjectSession

/// Other words stand on the page as if they were written there, so that the author can read them with what is before and after.
///
/// The project knows nothing of it. Its own words are back before anything is done with the page: a click, a letter, a command, an
/// undo. The author can go back and forth between both in the same place as often as they like, and nothing around them moves.
struct Trial {
    var words: TriedWords
    /// Their own words are shown, to compare them.
    var isAsItWas: Bool
    /// What was selected, which everybody else goes on seeing.
    let selection: NSRange
    /// How long the page was. While shorter words are tried it stays as long, or it would be scrolled at its end.
    let height: CGFloat
    /// Where the author had scrolled to, and where the page went to show all of the words.
    var origin: CGFloat, shownAt: CGFloat

    func ownPosition(of position: Int) -> Int { isAsItWas ? position : words.ownPosition(of: position) }
    var shown: ProjectSection { isAsItWas ? words.own : words.section }
    var range: Range<Int> { isAsItWas ? words.ownRange : words.range }
}

extension SectionEditor {
    /// What is on the page: the section of the project, or the one that is tried in its place.
    var shownSection: ProjectSection? { trial?.shown ?? session.project.sections[section] }
    /// Whether the page shows other words, or the author's own beside them.
    public var isTrying: Bool { trial != nil }

    /// Where the words that are tried stand on the page now.
    public var triedRange: Range<Int>? { trial?.range }

    /// Shows words in their place, clean, with a quiet tint on what is new.
    /// - Parameter isAsItWas: the author's own instead, with the tint on what would go.
    /// - Returns: false if the author's text reads otherwise by now. Then the page has what the project has.
    @discardableResult
    public func tryOut(_ words: TriedWords, isAsItWas: Bool = false) -> Bool {
        loadViewIfNeeded()
        if trial == nil {
            finishTyping()
            comeBack()
            if words.own.id != section { show(words.own.id) }
        }
        guard words.own.id == section, session.project.sections[section] == words.own else {
            endTrying()
            return false
        }
        forgetOffer()
        let y = scrollView.contentView.bounds.minY
        var trial = trial ?? Trial(
            words: words, isAsItWas: isAsItWas, selection: page.selectedRange(), height: page.frame.height, origin: y, shownAt: y
        )
        (trial.words, trial.isAsItWas) = (words, isAsItWas)
        // The author scrolled, and that is where they want to be.
        if abs(y - trial.shownAt) > 0.5 { trial.origin = y }
        self.trial = trial
        exchange(for: trial.shown, selecting: trial.range.lowerBound..<trial.range.lowerBound) { [self] _ in scrolled(from: trial.origin, toShow: trial.range) }
        self.trial?.shownAt = scrollView.contentView.bounds.minY
        return true
    }

    /// The author's own words again, with what was selected and where the page was.
    public func endTrying() {
        guard let trial else { return }
        self.trial = nil
        exchange(for: trial.words.own, selecting: trial.selection.location..<trial.selection.upperBound) { abs($0 - trial.shownAt) > 0.5 ? $0 : trial.origin }
        onTryingEnded()
    }

    /// Moves the page only if words and the line on each side of them are not in view, and then no further than that.
    public func showWithNeighbours(_ range: Range<Int>) {
        guard isViewLoaded, range.upperBound <= storage.length else { return }
        let clip = scrollView.contentView
        layout.ensureLayout(forCharacterRange: NSRange(location: 0, length: storage.length))
        let target = clip.constrainBoundsRect(NSRect(origin: NSPoint(x: 0, y: scrolled(from: clip.bounds.minY, toShow: range)), size: clip.bounds.size)).origin
        if abs(target.y - clip.bounds.minY) < 0.5 { return }
        if Motion.isReduced || view.window?.isVisible != true {
            clip.scroll(to: target)
        } else {
            NSAnimationContext.runAnimationGroup { context in
                Motion.settle(context)
                clip.animator().setBoundsOrigin(target)
            }
        }
        scrollView.reflectScrolledClipView(clip)
    }

    /// Where the page has to be scrolled to for words and a line on each side. Where there isn't room for all of it, they begin at the top.
    private func scrolled(from y: CGFloat, toShow range: Range<Int>) -> CGFloat {
        guard !range.isEmpty else { return y }
        let clip = scrollView.contentView, top = clip.contentInsets.top, height = clip.bounds.height - top - clip.contentInsets.bottom
        let first = page.frame(of: range.lowerBound), last = page.frame(of: range.upperBound - 1), air = min(first.height * 1.5, height / 4)
        let low = first.minY - air - top, high = last.maxY + air - top - height
        return y > low || high > low ? low : max(y, high)
    }

    var tintedWords: [Range<Int>] { trial.map { $0.isAsItWas ? $0.words.going : $0.words.new } ?? [] }
    var tintedName: String { trial?.isAsItWas == true ? "would change" : "new words" }
}

extension WritingView {
    /// Behind the words, and so quiet that the sentence reads as one. Whoever needs more than a tint gets a line under them.
    func drawTinted(_ owner: any WritingViewOwner, _ visible: NSRange) {
        let needsLine = effectiveAppearance.isHighContrast || NSWorkspace.shared.accessibilityDisplayShouldDifferentiateWithoutColor
        let look = owner.look, radius = max(3, (look.size / 5).rounded())
        for range in owner.tintedWords {
            for piece in pieces(of: NSRange(range), look, withNotes: false, in: visible) {
                let frame = piece.frame.insetBy(dx: -2, dy: 0)
                (NSColor.textBackgroundColor.blended(withFraction: 0.16, of: PageColor.line) ?? PageColor.line.withAlphaComponent(0.16)).setFill()
                NSBezierPath(roundedRect: frame, xRadius: radius, yRadius: radius).fill()
                guard needsLine else { continue }
                PageColor.line.setFill()
                NSRect(x: piece.frame.minX, y: frame.maxY - 1, width: piece.frame.width, height: 1).fill()
            }
        }
    }
}
