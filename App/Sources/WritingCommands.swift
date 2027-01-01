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

    /// What a command is about: the row its menu was opened on, or the one the author is at.
    func target(_ sender: Any?) -> ContentsItem? {
        let carried = (sender as? NSMenuItem)?.representedObject
        if let id = carried as? ContentsItem.ID ?? (carried as? RowLabel)?.row { return contents.item(id) }
        // A list of only some rows may leave out the one the author is at.
        if sidebar.hasSeveral { return nil }
        return sidebar.chosen ?? sidebar.marked.flatMap { contents.item(.section($0.section)) }
    }

    func moves(_ id: ContentsItem.ID) -> Moves? { session.isEditable ? Moves(id, in: session.project, contents) : nil }

    @objc func renameRow(_ sender: Any?) {
        guard let item = target(sender), session.canChange(item.id) else { return NSSound.beep() }
        uncoverSidebar()
        if !isSidebarShown { toggleSidebar(sender) }
        if !sidebar.isListed(item.id) { show(only: nil) }
        sidebar.beginNaming(item.id)
    }

    @objc func deleteRow(_ sender: Any?) { if let item = target(sender) { delete(item) } }

    /// Moves the marked row one step. It works in the list and while writing, so the list has to be seen.
    func stepRow(_ step: RowStep) {
        if sidebar.naming != nil || sidebar.filter != nil { return NSSound.beep() }
        uncoverSidebar()
        if !isSidebarShown { toggleSidebar(nil) }
        // Letters just typed can still be waiting to be listed.
        editor?.finishTyping()
        guard let moves = sidebar.chosen.flatMap({ moves($0.id) }), let slot = moves.step(step.change) else { return NSSound.beep() }
        move(moves, to: slot, isStep: true)
    }

    /// The moves of a row for someone who can't drag it, in words.
    func spokenMoves(_ id: ContentsItem.ID) -> [NSAccessibilityCustomAction] {
        guard sidebar.filter == nil, let moves = moves(id) else { return [] }
        func action(_ name: String, _ slot: Slot?, isStep: Bool) -> NSAccessibilityCustomAction? {
            guard let slot else { return nil }
            return NSAccessibilityCustomAction(name: name) { [weak self] in
                MainActor.assumeIsolated {
                    // The list may have changed since the actions were read out.
                    guard let self, let now = self.moves(id), now.slots.contains(slot) else { return false }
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

    func delete(_ item: ContentsItem) {
        guard session.canChange(item.id) else { return NSSound.beep() }
        keepingPlace { try session.delete(item, at: $0) }
    }

    func move(_ moves: Moves, to slot: Slot, isStep: Bool = false) {
        // The rows show where it went. Someone who can't see them is told.
        NSAccessibility.post(element: NSApp.mainWindow ?? NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: moves.landing(at: slot), .priority: NSAccessibilityPriorityLevel.medium.rawValue,
        ])
        let wasChosen = sidebar.chosen?.id == moves.id
        keepingPlace { try session.move(moves, to: slot, isStep: isStep, at: $0) }
        guard wasChosen, let editor else { return }
        // Moved step by step, a scene stays the one the next step is about, and the list goes along with it.
        if case .scene = slot { sidebar.mark(editor.section, scene: editor.scene, isChoice: true) }
        sidebar.showMarked()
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
        /// In the menu bar the item names what it is about. A menu opened on a row is already about that row.
        func about(_ verb: String) -> Bool {
            let row = target(item)
            let name = menuItem?.representedObject == nil ? row.map(\.shortName) ?? "" : ""
            menuItem?.title = [verb, name].filter { !$0.isEmpty }.joined(separator: " ")
            return row.map { session.canChange($0.id) } ?? false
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
        case #selector(renameRow(_:)): return about("Rename")
        case #selector(deleteRow(_:)): return about("Delete")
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

/// Control, Command and an arrow move the marked row, wherever the keyboard is. No menu lists it, because rows are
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
