import AppKit
import ProjectModel
import ProjectSession

/// How a hole looks on the page: its words on a pale ground, its brackets paler than the words. All of its characters are
/// there and can be reached, because they are the author's own.
@MainActor
public enum HoleLook {
    /// The ground of a hole, wherever one is shown.
    public static let tint = NSColor(name: "PageHole") { appearance in
        var tint = PageColor.line
        appearance.performAsCurrentDrawingAppearance { tint = tint.withAlphaComponent(appearance.isDark ? 0.2 : 0.16) }
        return tint
    }
    static let bracket = NSColor(name: "PageBracket") { $0.isHighContrast ? .labelColor : .tertiaryLabelColor }

    /// Only the colour, so nothing on the line moves when the closing bracket makes a hole of it.
    static func pale(_ block: TextBlock, in text: NSMutableAttributedString, at start: Int) {
        for hole in block.holes {
            for position in [hole.lowerBound, hole.upperBound - 1] {
                text.addAttribute(.foregroundColor, value: bracket, range: NSRange(location: start + position, length: 1))
            }
        }
    }

    static func ground(_ frames: [NSRect], _ look: PageLook) {
        let radius = max(3, (look.size / 5).rounded()), path = NSBezierPath()
        for frame in frames { path.appendRoundedRect(frame.insetBy(dx: -1, dy: -1), xRadius: radius, yRadius: radius) }
        tint.setFill()
        path.fill()
    }
}

extension WritingView {
    /// What the menu item says about a bracket.
    private final class Answer: NSObject {
        let isHole: Bool, position: Int
        init(_ isHole: Bool, at position: Int) { (self.isHole, self.position) = (isHole, position) }
    }

    func drawHoles(_ owner: any WritingViewOwner, _ visible: NSRange) {
        let seen = owner.holes.filter { NSRange($0).intersection(visible) != nil }
        if !seen.isEmpty { HoleLook.ground(seen.flatMap { frames(of: $0, owner.look) }, owner.look) }
    }

    /// The hole a click means that offers it for replacing.
    ///
    /// The author made it to be filled, so the first click takes all of it, with its brackets, and what is typed stands in
    /// its place. Whoever wants its own words clicks once more, or twice at once, and is in them like in any others. From
    /// then on a click only moves the caret, until the author has been elsewhere. This is the one place where a click offers
    /// up words, and it is no exception to `Looking.swift`: nothing that only leads somewhere ever selects.
    func holeToFill(at point: NSPoint) -> NSRange? {
        guard isEditable, let owner else { return nil }
        let chosen = selectedRange()
        return owner.holes.first { hole in
            let isInside = chosen.length == 0 ? hole.lowerBound < chosen.location && chosen.location < hole.upperBound
                : hole.lowerBound <= chosen.location && chosen.upperBound <= hole.upperBound
            return !isInside && frames(of: hole, owner.look).contains { $0.insetBy(dx: -1, dy: -2).contains(point) }
        }.map { NSRange($0) }
    }

    /// The click is over. If it selected words instead, that is what the author wanted.
    func offer(_ hole: NSRange?) {
        let caret = selectedRange()
        if let hole, caret.length == 0, hole.location <= caret.location, caret.location <= hole.upperBound { setSelectedRange(hole) }
    }

    /// For a right click: whether what stands in brackets there is a hole.
    func holeItems(at position: Int) -> [NSMenuItem] {
        guard isEditable, let owner else { return [] }
        func item(_ title: String, _ answer: Answer) -> [NSMenuItem] {
            let item = NSMenuItem(title: title, action: #selector(answerAboutHole(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = answer
            return [item]
        }
        if let hole = owner.holes.first(where: { $0.contains(position) }) { return item("Not a hole", Answer(false, at: hole.lowerBound)) }
        if let words = owner.ordinaryBrackets.first(where: { $0.contains(position) }) { return item("This is a hole", Answer(true, at: words.lowerBound)) }
        return []
    }

    @objc func answerAboutHole(_ sender: Any?) {
        guard let answer = (sender as? NSMenuItem)?.representedObject as? Answer else { return }
        owner?.setHole(answer.isHole, at: answer.position)
        // Its words are the book's now, and nobody has checked them.
        if !answer.isHole, isContinuousSpellCheckingEnabled, let text = textStorage?.string as NSString?, answer.position < text.length {
            checkText(in: text.paragraphRange(for: NSRange(location: answer.position, length: 0)), types: NSTextCheckingResult.CheckingType.spelling.rawValue)
        }
    }

    /// What is typed after a bracket, or over one, is no bracket.
    func forgetBracket() {
        guard typingAttributes[.foregroundColor] as? NSColor == HoleLook.bracket else { return }
        typingAttributes[.foregroundColor] = PageColor.text
    }
}

extension Sequence<TextBlock> {
    /// Ranges in every paragraph, counted from the start of the first, as they stand on a page.
    func onPage(_ ranges: (TextBlock) -> [Range<Int>]) -> [Range<Int>] {
        var start = 0, found: [Range<Int>] = []
        for block in self {
            found += ranges(block).map { $0.lowerBound + start..<$0.upperBound + start }
            start += block.length + 1
        }
        return found
    }
}

// MARK: - From a list

extension SectionEditor {
    /// Shows a hole and touches nothing.
    public func look(at hole: OpenHole) {
        guard let range = range(of: hole) else { return }
        look(at: .init(section: hole.section, range: range))
    }

    /// Goes to a hole the author chose, and offers it like a click on it does.
    /// - Returns: false if it is in a footnote, which is open now and has the keyboard.
    @discardableResult
    public func offer(_ hole: OpenHole) -> Bool {
        guard let range = range(of: hole) else { return true }
        finishTyping()
        endLook()
        show(hole.section)
        guard let current = session.project.sections[section] else { return true }
        let isOnPage = current.block(hole.block) != nil
        // A footnote or a picture is not what is to be replaced.
        select(isOnPage ? range : range.upperBound..<range.upperBound)
        bringIntoView(range)
        if isOnPage { return true }
        guard openNote(at: range.lowerBound), let note else { return true }
        var start = 0
        for block in current.footnote(note.note)?.note.content ?? [] {
            if block.id == hole.block { note.page.setSelectedRange(NSRange(location: start + hole.range.lowerBound, length: hole.range.count)) }
            start += block.length + 1
        }
        return false
    }

    public func focusNote() { note?.takeKeyboard() }

    /// Where it is on the page. One in a footnote is at the number.
    private func range(of hole: OpenHole) -> Range<Int>? {
        guard let section = session.project.sections[hole.section], let words = session.project.passage(in: hole.block, hole.range) else { return nil }
        return PagePlaces(section).range(of: words)
    }
}
