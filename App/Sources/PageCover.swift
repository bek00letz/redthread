import AppKit
import ProjectEditor

/// What stands in the page's place for a while: the pinboard, a question the author asked for, or the book as pages. One at a
/// time, and only because the author wants it there. The page is only hidden, so going back finds everything as it was.
///
/// This is the one way in and the one way out, so the keyboard is always where the author looks.
extension ProjectSplitController {
    var isPageCovered: Bool { host.cover != nil }

    /// Puts something in the page's place, or, if it is there already, the keyboard into it.
    func cover(with page: any InPlaceOfPage) {
        guard host.cover !== page else { return page.focus() }
        // From one to the other, the place on the page is known already, and the keyboard is no longer there.
        let isFirst = !isPageCovered
        putAway(isPageOnly: true)
        if isFirst, let pages { keyboard?.setAside(pages.view) }
        host.cover(with: page)
        coverChanged()
    }

    /// Whoever leads the author to somewhere on the page calls this first. There is no other way back. If the keyboard was in
    /// what goes, it is where the author wrote from now on, and whoever wants it elsewhere can see that. In a list it stays.
    func showPage() { uncover(isToWrite: false) }

    /// Back to where the author wrote.
    func leaveCover() { uncover(isToWrite: true) }

    private func uncover(isToWrite: Bool) {
        guard let cover = host.cover else { return }
        let hadKeyboard = keyboard?.isIn(cover.view) == true
        host.cover(with: nil)
        coverChanged()
        // Whatever was open in it gives the keyboard back only when it goes.
        guard isToWrite || hadKeyboard || keyboard?.isIn(cover.view) == true else { return }
        if let pages, keyboard?.takeUp(pages.view) == true { return }
        focusText()
    }

    private func coverChanged() {
        pinboard.coverChanged()
        asking.coverChanged()
        let isOther = reading.coverChanged()
        // Whoever reads is in a chapter, and the sidebar says in which.
        sidebar.isElsewhere = isPageCovered && !reading.isOpen
        if isOther { followCaret() }
        session.attention.turned()
    }

    /// Where the keyboard goes if the author wrote nowhere else, or that place is gone.
    var placeForKeyboard: NSView? { host.cover?.placeForKeyboard ?? editor?.placeToType }

    /// Commands that are about a page nobody sees meanwhile. Nil for every other.
    func isCoveredCommandAvailable(_ item: any NSValidatedUserInterfaceItem) -> Bool? {
        guard isPageCovered else { return nil }
        switch item.action {
        case #selector(newScene(_:)), #selector(setAsLooseScene(_:)), #selector(jumpToSelection(_:)): return false
        case #selector(toggleSecondPage(_:)):
            (item as? NSMenuItem)?.title = "Open second page"
            return editor != nil
        default: return nil
        }
    }
}
