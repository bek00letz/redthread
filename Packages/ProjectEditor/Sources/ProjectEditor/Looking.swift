import AppKit
import ProjectModel
import ProjectSession

/// Looking at a place is never a selection.
///
/// A fact on a card, or "Where was I?" with the arrow keys, leads to words the author reads and may not want to touch. So
/// they are marked, the caret has no part in it, and `home` keeps where the author last wrote. When the keyboard comes to
/// the page, the caret is back there and so is the line it was in. Only a search selects what it found, as on every Mac.
extension SectionEditor {
    /// The author was led to words and hasn't touched the page since.
    public var isLooking: Bool { home != nil }

    /// Shows words, and moves the page only if it has to. They stay marked until the author is done looking.
    public func look(at place: Place) {
        look(around: place.section == section ? nil : lastVisit(to: place.section), in: place.section)
        guard section == place.section, place.range.upperBound <= storage.length else { return }
        mark(place.range)
        bringIntoView(place.range)
        // The Mac's own sign for "here it is", which is over in a moment.
        if !place.range.isEmpty, view.window?.isVisible == true { page.showFindIndicator(for: NSRange(place.range)) }
        // The scene is another one now.
        onMove()
    }

    /// Shows a place without words of its own, with the same line at the top.
    public func look(around place: WritingPlace) {
        guard let id = SectionID(place.section) else { return }
        look(around: place, in: id)
    }

    private func look(around place: WritingPlace?, in id: SectionID) {
        guard session.project.sections[id] != nil else { return }
        finishTyping()
        let from = self.place.caretAlone(in: session.project)
        // Before anything is marked, the page still says where the author was in the chapter it leaves.
        if place != nil || id != section { turn(to: id, at: place) }
        home = from
        mark(nil)
    }

    /// Shows words the author wants to change, with the caret at their end.
    public func write(after place: Place) {
        look(at: place)
        stay()
    }

    /// The author is done looking, and goes on where they wrote.
    public func comeBack() {
        guard let home else { return }
        guard let id = SectionID(home.section), session.project.sections[id] != nil else { return stay() }
        turn(to: id, at: home)
        endLook()
    }

    /// The author is done looking, and goes on here.
    func stay() {
        guard home != nil else { return }
        if let end = foundMarks.looked?.upperBound { select(end..<end) }
        endLook()
    }

    func endLook() {
        guard home != nil else { return }
        home = nil
        mark(nil)
        onMove()
    }

    private func mark(_ words: Range<Int>?) {
        let old = foundMarks
        guard words != old.looked else { return }
        foundMarks.looked = words
        page.redrawFound([old.looked, words].compactMap { $0 })
    }

    func keyboardComes(isClick: Bool) {
        endTrying()
        if isClick { stay() } else { comeBack() }
    }
}
