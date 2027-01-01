import AppKit
import ProjectEditor
import ProjectModel
import ProjectSession

/// The commands about writing: chapters, scenes and undo. The menus and the buttons end here.
extension ProjectSplitController {
    @objc func undo(_ sender: Any?) { if !session.undo() { NSSound.beep() } }
    @objc func redo(_ sender: Any?) { if !session.redo() { NSSound.beep() } }

    /// The project in the window in front, for the menus.
    static var inFront: ProjectSplitController? {
        (NSApp.mainWindow?.windowController as? ProjectWindowController)?.contentViewController as? ProjectSplitController
    }

    // MARK: Adding

    /// From a menu item that carries a `ProjectForm.Offer`.
    @objc func addSection(_ sender: Any?) {
        guard let offer = (sender as? NSMenuItem)?.representedObject as? ProjectForm.Offer else { return }
        guard let there = session.project.existing(offer) else { return add(offer) }
        showPage()
        rememberPlace()
        editor?.show(there)
        editor?.focus()
    }

    @objc func newChapter(_ sender: Any?) { add(ProjectForm.named(session.project.form).usualSection) }

    private func add(_ offer: ProjectForm.Offer) {
        // A title page makes itself from the title and the author, so there is nothing to write yet. Whatever stands in
        // the page's place stays there, and the author sees it come in the sidebar.
        let staysCovered = isPageCovered && offer.role == .titlePage
        // After the chapter they are in, also if they only read it.
        let from = reading.place?.section ?? editor?.section
        if !staysCovered { showPage() }
        editor?.finishTyping()
        rememberPlace()
        do {
            let new = try session.add(offer, from: from, at: editor?.selection)
            if editor == nil { makeEditor(new) }
            if staysCovered { return }
            editor?.show(new)
            // A part is mostly its name. Everything else is its text.
            if offer.place == .around { editor?.focusTitle() } else { editor?.focus() }
        } catch {
            NSSound.beep()
        }
    }

    @objc func newScene(_ sender: Any?) {
        editor?.addSceneBreak()
        editor?.focus()
    }

    /// The selected words wait under Not placed. The author stays on their page.
    @objc func setAsLooseScene(_ sender: Any?) {
        guard let editor, editor.canSetLoose else { return NSSound.beep() }
        showLoose(editor.setLoose())
        editor.focus()
    }

    func showLoose(_ holders: [SectionID]) {
        guard let last = holders.last else { return }
        sidebar.reveal(.section(last))
        // The rows show where the words went. Someone who can't see them is told.
        NSAccessibility.post(element: NSApp.mainWindow ?? NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: "Moved to \(SectionNames.name(of: .unplaced))", .priority: NSAccessibilityPriorityLevel.medium.rawValue,
        ])
    }

    // MARK: Rows of the sidebar

    /// The rows a command is about. Every menu, key, drag and action for VoiceOver asks this, so a selection means the same for each.
    /// - Parameters:
    ///   - pointed: the row that was clicked, dragged or read out. Nil for a command that comes from elsewhere.
    ///   - marked: what it is about if nothing is selected.
    func rows(at pointed: ContentsItem.ID? = nil, or marked: ContentsItem.ID? = nil) -> Rows {
        Rows(Rows.meant(pointedAt: pointed, selected: sidebar.selected, orAt: marked), in: session.project, contents)
    }

    /// The same for a command from a menu, opened on a row or in the menu bar.
    func rows(for sender: Any?) -> Rows {
        let carried = (sender as? NSMenuItem)?.representedObject
        // A list of only some rows may leave out the one the author is at.
        return rows(at: carried as? ContentsItem.ID ?? (carried as? RowLabel)?.row, or: sidebar.marked.map { .section($0.section) })
    }

    @objc func renameRow(_ sender: Any?) {
        guard let item = rows(for: sender).single, session.canChange(item.id) else { return NSSound.beep() }
        uncoverSidebar()
        if !isSidebarShown { toggleSidebar(sender) }
        if !sidebar.isListed(item.id) { show(only: nil) }
        sidebar.beginNaming(item.id)
    }

    @objc func deleteRow(_ sender: Any?) { delete(rows(for: sender)) }

    /// Whether the menu bar can say who tells what is selected.
    var canSayTeller: Bool { rows(for: nil).sections.map(inspector.people.canSayTeller) ?? false }

    /// Who tells these, for a menu. Empty where that can't be said.
    func tellerItems(_ rows: Rows) -> [NSMenuItem] {
        guard let sections = rows.sections, let first = rows.outermost.first?.id else { return [] }
        return inspector.people.tellerItems(sections) { [weak self] in self?.onceListed(first, $0) }
    }

    /// For something that opens beside a row, once the row is there to be seen.
    private func onceListed(_ id: ContentsItem.ID, _ work: @escaping (NSView, NSRect) -> Void) {
        uncoverSidebar()
        if !isSidebarShown { toggleSidebar(nil) }
        if !sidebar.isListed(id) { show(only: nil) }
        onceSidesAreThere { [weak self] in
            guard let self, let place = sidebar.frame(of: id) else { return NSSound.beep() }
            work(sidebar.outline, place)
        }
    }

    /// Moves the selected rows one step. It works in the list and while writing, so the list has to be seen.
    func stepRow(_ step: RowStep) {
        if sidebar.naming != nil || sidebar.filter != nil { return NSSound.beep() }
        uncoverSidebar()
        if !isSidebarShown { toggleSidebar(nil) }
        // Letters just typed can still be waiting to be listed.
        editor?.finishTyping()
        let rows = rows()
        guard session.isEditable, let slot = rows.moves?.step(step.change) else { return NSSound.beep() }
        move(rows, to: slot, isStep: true)
    }

    /// The moves of a row, and of those selected with it, for someone who can't drag them, in words.
    func spokenMoves(_ id: ContentsItem.ID) -> [NSAccessibilityCustomAction] {
        guard sidebar.filter == nil, session.isEditable, let moves = rows(at: id).moves else { return [] }
        func action(_ name: String, _ slot: Slot?, isStep: Bool) -> NSAccessibilityCustomAction? {
            guard let slot else { return nil }
            return NSAccessibilityCustomAction(name: name) { [weak self] in
                MainActor.assumeIsolated {
                    // The list may have changed since the actions were read out.
                    guard let self, case let now = self.rows(at: id), now.moves?.slots.contains(slot) == true else { return false }
                    self.move(now, to: slot, isStep: isStep)
                    return true
                }
            }
        }
        return [
            action("Move up", moves.step(-1), isStep: true), action("Move down", moves.step(1), isStep: true),
            action("Move to Not placed", moves.aside, isStep: false),
        ].compactMap { $0 }
    }

    func rename(_ item: ContentsItem, to title: String) {
        do { try session.rename(item, to: title, at: editor?.selection) } catch { NSSound.beep() }
    }

    func delete(_ rows: Rows) {
        guard session.canChange(rows) else { return NSSound.beep() }
        keepingPlace { place in
            // Letters just typed are in the book by now.
            try session.delete(Rows(rows.all.map(\.id), in: session.project, contents), at: place)
        }
    }

    func move(_ rows: Rows, to slot: Slot, isStep: Bool = false) {
        guard let moves = rows.moves else { return NSSound.beep() }
        // The rows show where it went. Someone who can't see them is told.
        NSAccessibility.post(element: NSApp.mainWindow ?? NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: moves.landing(at: slot), .priority: NSAccessibilityPriorityLevel.medium.rawValue,
        ])
        let wereSelected = Set(sidebar.selected) == Set(rows.all.map(\.id))
        keepingPlace { try session.move(moves, to: slot, isStep: isStep, at: $0) }
        // Moved step by step, they stay the ones the next step is about, and the list goes along with them.
        if wereSelected { sidebar.select(rows.now(in: session.project, contents)) }
    }

    /// Runs a change of the order. The author stays with the words they were at, and those stay where they are on screen.
    private func keepingPlace(_ change: (ProjectSession.Place?) throws -> ProjectSession.Place?) {
        editor?.finishTyping()
        let before = editor?.placeByCaret, own = editor?.section
        do {
            guard let after = try change(editor?.selection), let editor, let section = session.project.sections[after.section]
            else { return }
            let isGone = own.map { session.project.sections[$0] == nil } ?? false
            if var before, section.position(of: before.caret) != nil {
                before.section = after.section.description
                editor.show(after.section, at: before)
            } else if !isGone {
                editor.go(to: after)
            }
        } catch {
            NSSound.beep()
        }
    }

    // MARK: Going somewhere

    @objc func goToSidebar(_ sender: Any?) {
        if !isSidebarShown { toggleSidebar(sender) }
        if find.isListShown { find.focus() } else if renaming.isShown { renaming.focus() } else { sidebar.focus() }
    }

    @objc func showPreviousChapter(_ sender: Any?) { step(-1) }
    @objc func showNextChapter(_ sender: Any?) { step(1) }

    private func neighbour(_ change: Int) -> SectionID? {
        let all = session.project.outline.all.filter { session.project.sections[$0] != nil }
        guard let editor, let index = all.firstIndex(of: editor.section), all.indices.contains(index + change) else { return nil }
        return all[index + change]
    }

    private func step(_ change: Int) {
        if reading.isOpen { return reading.neighbour(change).map { open(.section($0), isClick: true) } ?? NSSound.beep() }
        guard let next = neighbour(change) else { return }
        showPage()
        editor?.show(next)
        editor?.focus()
    }

    /// Whether a command can be used now, or nil if it is not one of these.
    func isAvailable(_ item: any NSValidatedUserInterfaceItem) -> Bool? {
        let menuItem = item as? NSMenuItem
        func title(_ verb: String, _ name: String?) -> Bool {
            menuItem?.title = UndoWords.title(verb, name)
            return name != nil && session.isEditable
        }
        /// In the menu bar the item names what it is about. A menu opened on a row is already about that row, unless it is about several.
        func about(_ verb: String, _ name: (Rows) -> String?) -> Bool {
            let rows = rows(for: item), name = name(rows), isSaid = menuItem?.representedObject == nil || rows.all.count > 1
            menuItem?.title = [verb, isSaid ? name ?? "" : ""].filter { !$0.isEmpty }.joined(separator: " ")
            return name != nil && session.canChange(rows)
        }
        switch item.action {
        case #selector(undo(_:)): return title("Undo", session.undoName)
        case #selector(redo(_:)): return title("Redo", session.redoName)
        case #selector(newChapter(_:)): return session.isEditable
        case #selector(newScene(_:)): return session.isEditable && editor != nil
        case #selector(setAsLooseScene(_:)): return editor?.canSetLoose == true
        case #selector(addSection(_:)):
            let offer = menuItem?.representedObject as? ProjectForm.Offer
            return session.isEditable || offer.flatMap(session.project.existing) != nil
        case #selector(renameRow(_:)): return about("Rename") { $0.single?.shortName }
        case #selector(deleteRow(_:)): return about("Delete") { $0.nameOfLeaving }
        case #selector(setRowLabel(_:)), #selector(showOnly(_:)), #selector(showEveryRow(_:)):
            return menuItem.map(isLabelAvailable)
        case #selector(editLabels(_:)): return session.isEditable
        case #selector(showWordCount(_:)), #selector(showWritingHistory(_:)), #selector(showLastPlaces(_:)), #selector(showHoles(_:)): return true
        case #selector(showPeople(_:)):
            menuItem?.title = nameAtCaret.flatMap(inspector.people.cardTitle) ?? MainMenu.peopleTitle
            return true
        case #selector(showOrHideSidebar(_:)):
            menuItem?.title = isSidebarShown ? "Hide sidebar" : "Show sidebar"
            return true
        case #selector(toggleInspector(_:)):
            menuItem?.title = isInspectorShown ? "Hide inspector" : "Show inspector"
            return true
        case #selector(writeInMyHead(_:)): return editor != nil
        case #selector(showPreviousChapter(_:)): return (reading.isOpen ? reading.neighbour(-1) : neighbour(-1)) != nil
        case #selector(showNextChapter(_:)): return (reading.isOpen ? reading.neighbour(1) : neighbour(1)) != nil
        default: return nil
        }
    }
}

/// Control, Command and an arrow move the selected rows, wherever the keyboard is. No menu lists it, because rows are
/// usually dragged, so the window looks for it itself.
enum RowStep {
    case up, down

    var change: Int { self == .up ? -1 : 1 }

    init?(_ event: NSEvent) {
        guard event.type == .keyDown,
              event.modifierFlags.intersection([.command, .control, .option, .shift]) == [.command, .control] else { return nil }
        switch event.specialKey {
        case .upArrow: self = .up
        case .downArrow: self = .down
        default: return nil
        }
    }
}

/// The window of a project.
final class ProjectWindow: KeyOrderWindow {
    var onStep: (RowStep) -> Void = { _ in }
    var keyboard: KeyboardDesk?
    var isAskedByKeyboardAccess = false
    var onKeyboardAccess: () -> Void = {}

    override func accessibilityChildren() -> [Any]? {
        noteWhoAsks()
        return super.accessibilityChildren()
    }

    nonisolated override var accessibilityFocusedUIElement: Any? {
        MainActor.assumeIsolated { noteWhoAsks() }
        return super.accessibilityFocusedUIElement
    }

    override func sendEvent(_ event: NSEvent) {
        // No letter is lost or written out of sight, whatever closed a moment ago.
        if event.type == .keyDown { keyboard?.neverNobodys() }
        super.sendEvent(event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // Paste and Cut come here first.
        keyboard?.neverNobodys()
        if super.performKeyEquivalent(with: event) { return true }
        guard let step = RowStep(event) else { return false }
        onStep(step)
        return true
    }
}
