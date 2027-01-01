import AppKit
import ProjectEditor

/// What stands in the page's place for a while: the pinboard, the board, a question the author asked for, or the book as pages, and only
/// because the author wants it there. How one comes and goes, and the keyboard with it, is in `PageHost`.
extension ProjectSplitController {
    var isPageCovered: Bool { host.cover != nil }

    /// Puts something in the page's place, or, if it is there already, the keyboard into it.
    func cover(with page: any InPlaceOfPage) {
        if host.cover !== page { putAway(isPageOnly: true) }
        host.cover(with: page)
    }

    /// Whoever leads the author to somewhere on the page calls this first. There is no other way back. If the keyboard was in
    /// what goes, it is where the author wrote from now on, and whoever wants it elsewhere can see that. In a list it stays.
    func showPage() { host.uncover(isToWrite: false) }

    /// Back to where the author wrote.
    func leaveCover() { host.uncover(isToWrite: true) }

    func coverChanged() {
        if isPageCovered { wording.close() }
        pinboard.coverChanged()
        board.coverChanged()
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
        case #selector(newScene(_:)), #selector(setAsLooseScene(_:)), #selector(jumpToSelection(_:)), #selector(sayAnotherWay(_:)): return false
        case #selector(toggleSecondPage(_:)):
            (item as? NSMenuItem)?.title = "Open second page"
            return editor != nil
        default: return nil
        }
    }
}
