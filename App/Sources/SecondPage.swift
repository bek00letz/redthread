import AppKit
import ProjectEditor
import ProjectModel
import ProjectSession

/// A second page beside the first: opening and closing it, and going from one to the other. How the two stand and slide is
/// in `PagesController`, and whether there is room for both in `WindowFit`.
///
/// Everything else in the window speaks of `editor`, the page with the keyboard, and needs to know nothing of this.
extension ProjectSplitController {
    // MARK: The pages

    func newPage(_ section: SectionID) -> SectionEditor {
        let page = SectionEditor(
            session: session, section: section, clipboard: Clipboard(type: Product.clipboardType),
            textSize: AppDelegate.shared?.textSize ?? PageLook.usualSize
        )
        page.nameOfSection = { [weak self] in self?.contents.name(of: $0) ?? "" }
        page.onMove = { [weak self, weak page] in
            guard let self else { return }
            // The other page moves when it is scrolled, or when the words on it change. The author is not there.
            if page === self.editor { self.authorMoved() } else { self.rememberSoon() }
        }
        page.onLeftBehind = { [weak self] in self?.sayLeftBehind($0) }
        page.pageMenuItems = { [weak self, weak page] in
            let name = page.flatMap { self?.inspector.people.name(at: $0.selection) }
            return WritingMenu.pageItems(canSetLoose: page?.canSetLoose ?? false, wording: page.flatMap(WordingBeside.item), name: name, adding: name == nil ? page.flatMap { self?.addingItem($0) } : nil)
        }
        page.firstMenuItems = { [weak self, weak page] in
            guard let self, let name = page.flatMap({ self.inspector.people.name(at: $0.selection) }), let title = inspector.people.cardTitle(name) else { return [] }
            return [.doing(title) { [weak self] in self?.goToCard(of: name) }]
        }
        page.pictureMenuItems = { WritingMenu.pictureItems($0) }
        return page
    }

    /// Something that was pasted could not come along whole.
    func sayLeftBehind(_ words: String) { say(.leftBehind(words)) }
    func say(_ message: Message) { (view.window?.windowController as? ProjectWindowController)?.say(message) }

    func prepare(_ pages: PagesController) {
        pages.leastWidth = { [weak self] in self.map { CGFloat($0.pageRoom) } ?? 0 }
        pages.setShare(CGFloat(session.memory.leftShare))
        pages.onTurn = { [weak self] in self?.authorTurned() }
        pages.onClose = { [weak self] in self?.close($0) }
        pages.onShare = { [weak self, weak pages] in if let pages { self?.session.memory.leftShare = Double(pages.share) } }
        pages.acceptDrops([.sidebarRow]) { [weak self] _ in
            self?.sidebar.dragged?.single != nil
        } open: { [weak self] _, page in
            guard let self, let row = self.sidebar.dragged?.single?.id else { return false }
            self.openBeside(row, on: page)
            // The list took the keyboard when the row was picked up.
            if self.keyboard?.isIn(self.sidebar.view) == true { self.focusTextFromList() }
            return true
        }
    }

    /// The author is on the other page now. All that speaks of their page follows.
    private func authorTurned() {
        // The strips say which page has the keyboard now.
        session.attention.turned()
        if let left = pages?.other { keyboard?.setAside(left.view) }
        authorMoved()
    }

    // MARK: Opening

    /// Opens a chapter or a scene on the second page. The author stays where they are writing.
    /// - Parameter page: the one it was dropped on.
    func openBeside(_ row: ContentsItem.ID, on page: SectionEditor? = nil) {
        guard let pages, let editor, let section = row.section, session.project.sections[section] != nil else { return NSSound.beep() }
        showPage()
        let target = page ?? pages.other ?? addSecondPage(section)
        if target.section != section || target.view.window == nil {
            target.show(section, at: target.lastPlace(in: section) ?? editor.lastPlace(in: section))
        }
        if case .scene(let scene, _) = row { target.reveal(scene) }
        showSecondPage()
    }

    private func addSecondPage(_ section: SectionID) -> SectionEditor {
        let page = newPage(section)
        pages?.add(page)
        return page
    }

    /// Makes room for the second page, or says that there is none.
    private func showSecondPage() {
        session.attention.turned()
        fit.showSecondPage()
        rememberPlace()
        endHiddenSearch()
        fitSidebar()
        guard !hasRoomForSecondPage else { return }
        (view.window?.windowController as? ProjectWindowController)?.say(.noRoomBeside)
    }

    /// The one that was closed last, or else the same chapter once more, at the same words.
    private func openLastSecondPage() {
        showPage()
        guard let pages, let editor else { return NSSound.beep() }
        if pages.other == nil { restoreSecondPage(evenIfClosed: true) }
        if pages.other == nil { addSecondPage(editor.section).show(editor.section, at: editor.place) }
        showSecondPage()
    }

    /// Puts the remembered second page beside the first. It is seen once there is room.
    func restoreSecondPage(evenIfClosed: Bool = false) {
        guard let pages, pages.other == nil, let second = session.memory.second, evenIfClosed || !second.isClosed,
              let section = SectionID(second.place.section), session.project.sections[section] != nil else { return }
        let page = newPage(section)
        pages.add(page, onTheLeft: second.isOnTheLeft)
        page.show(section, at: second.place)
    }

    // MARK: Closing, and going from one to the other

    /// The button of a page closes that page. If the author was in it, they go on in the other one.
    private func close(_ page: SectionEditor) {
        guard let pages, let other = pages.other else { return }
        if page === pages.writing {
            let hadKeyboard = keyboard?.isIn(pages.view) == true
            pages.turn(to: other)
            if hadKeyboard { enter(other) }
        }
        closeSecondPage()
    }

    /// To where the author last was on this page, in its title or in its text.
    private func enter(_ page: SectionEditor) { if keyboard?.takeUp(page.view) != true { page.focus() } }

    /// Closes the page the author is not writing in, whichever side it is on. So they stay where they are.
    func closeSecondPage() {
        guard let pages, let other = pages.other else { return }
        session.attention.turned()
        keyboard?.leave(other.view)
        session.memory.second = SecondPage(place: other.place, isOnTheLeft: pages.isOtherOnTheLeft, isClosed: true)
        fit.hideSecondPage()
        pages.removeOther()
        rememberPlace()
        followCaret()
        fitSidebar()
    }

    @objc func openRowBeside(_ sender: Any?) {
        guard let row = rows(for: sender).single else { return NSSound.beep() }
        openBeside(row.id)
    }

    @objc func toggleSecondPage(_ sender: Any?) {
        // With the pages out of sight, the author wants to see them.
        if isPageCovered, pages?.isOtherShown == true { return leaveCover() }
        if pages?.isOtherShown == true { closeSecondPage() } else { openLastSecondPage() }
    }

    /// With room for only one page, the other takes its place.
    @objc func goToOtherPage(_ sender: Any?) {
        guard let pages, let other = pages.other else { return NSSound.beep() }
        showPage()
        pages.turn(to: other)
        enter(other)
    }

    /// The row the author is at in the list goes beside, and the page they came from is again as it was. Going through the
    /// list with the arrows has shown other chapters on it.
    func openChosenBeside() {
        guard let row = rows().single, let editor else { return NSSound.beep() }
        openBeside(row.id)
        if let place = placeBeforeList, let section = SectionID(place.section), session.project.sections[section] != nil {
            editor.show(section, at: place)
        }
        editor.focus()
    }

    /// Whether a command about the pages can be used now, or nil if it is not one of these.
    func isPageCommandAvailable(_ item: any NSValidatedUserInterfaceItem) -> Bool? {
        switch item.action {
        case #selector(openRowBeside(_:)):
            return editor != nil && rows(for: item).single != nil
        case #selector(toggleSecondPage(_:)):
            (item as? NSMenuItem)?.title = pages?.isOtherShown == true ? "Close second page" : "Open second page"
            return editor != nil
        case #selector(goToOtherPage(_:)): return pages?.other != nil
        default: return nil
        }
    }

    // MARK: What the sidebar offers someone who can't see or drag

    func spokenActions(_ id: ContentsItem.ID) -> [NSAccessibilityCustomAction] {
        guard id.section != nil else { return [] }
        let beside = NSAccessibilityCustomAction(name: WritingMenu.openBesideTitle) { [weak self] in
            MainActor.assumeIsolated {
                self?.openBeside(id)
                return self != nil
            }
        }
        let pin = NSAccessibilityCustomAction(name: Pinboard.showTitle) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return false }
                self.pinboard.show(self.rows(at: id))
                return true
            }
        }
        return (rows(at: id).single == nil ? [] : [beside]) + (session.isEditable ? [pin] : []) + spokenMoves(id)
    }
}
