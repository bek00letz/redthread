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
        rememberPlace()
        editor?.show(there)
        editor?.focus()
    }

    @objc func newChapter(_ sender: Any?) { add(ProjectForm.named(session.project.form).usualSection) }

    private func add(_ offer: ProjectForm.Offer) {
        editor?.finishTyping()
        rememberPlace()
        do {
            let new = try session.add(offer, from: editor?.section, at: editor?.selection)
            if editor == nil { makeEditor(new) }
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

    // MARK: Rows of the sidebar

    /// What a command is about: the row its menu was opened on, or the one the author is at.
    private func target(_ sender: Any?) -> ContentsItem? {
        guard let id = (sender as? NSMenuItem)?.representedObject as? ContentsItem.ID else { return sidebar.chosen }
        return contents.item(id)
    }

    func moves(_ id: ContentsItem.ID) -> Moves? { session.isEditable ? Moves(id, in: session.project, contents) : nil }

    @objc func renameRow(_ sender: Any?) {
        guard let item = target(sender), session.canChange(item.id) else { return NSSound.beep() }
        if !isSidebarShown { toggleSidebar(sender) }
        sidebar.beginNaming(item.id)
    }

    @objc func deleteRow(_ sender: Any?) { if let item = target(sender) { delete(item) } }
    @objc func moveRowUp(_ sender: Any?) { step(target(sender), -1) }
    @objc func moveRowDown(_ sender: Any?) { step(target(sender), 1) }

    @objc func setRowAside(_ sender: Any?) {
        guard let moves = target(sender).flatMap({ moves($0.id) }), let slot = moves.aside else { return NSSound.beep() }
        move(moves, to: slot)
    }

    private func step(_ item: ContentsItem?, _ change: Int) {
        guard let moves = item.flatMap({ moves($0.id) }), let slot = moves.step(change) else { return NSSound.beep() }
        move(moves, to: slot)
    }

    func rename(_ item: ContentsItem, to title: String) {
        do { try session.rename(item, to: title, at: editor?.selection) } catch { NSSound.beep() }
    }

    func delete(_ item: ContentsItem) {
        guard session.canChange(item.id) else { return NSSound.beep() }
        keepingPlace { try session.delete(item, at: $0) }
    }

    func move(_ moves: Moves, to slot: Slot) {
        // The rows show where it went. Someone who can't see them is told.
        NSAccessibility.post(element: NSApp.mainWindow ?? NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: moves.landing(at: slot), .priority: NSAccessibilityPriorityLevel.medium.rawValue,
        ])
        let wasChosen = sidebar.chosen?.id == moves.id
        keepingPlace { try session.move(moves, to: slot, at: $0) }
        // Moved step by step, a scene stays the one the next step is about.
        if wasChosen, let editor, case .scene = slot { sidebar.mark(editor.section, scene: editor.scene, isChoice: true) }
    }

    /// Runs a change of the order. The author stays with the words they were at, and the line at the top stays too.
    private func keepingPlace(_ change: (ProjectSession.Place?) throws -> ProjectSession.Place?) {
        editor?.finishTyping()
        let before = editor?.place, own = editor?.section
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
        sidebar.focus()
    }

    @objc func showPreviousChapter(_ sender: Any?) { step(-1) }
    @objc func showNextChapter(_ sender: Any?) { step(1) }

    private func neighbour(_ change: Int) -> SectionID? {
        let all = session.project.outline.all.filter { session.project.sections[$0] != nil }
        guard let editor, let index = all.firstIndex(of: editor.section), all.indices.contains(index + change) else { return nil }
        return all[index + change]
    }

    private func step(_ change: Int) {
        guard let next = neighbour(change) else { return }
        editor?.show(next)
        editor?.focus()
    }

    /// Whether a command can be used now, or nil if it is not one of these.
    func isAvailable(_ item: any NSValidatedUserInterfaceItem) -> Bool? {
        let menuItem = item as? NSMenuItem
        func title(_ verb: String, _ name: String?) -> Bool {
            menuItem?.title = name.map { "\(verb) \($0.prefix(1).lowercased() + $0.dropFirst())" } ?? verb
            return name != nil && session.isEditable
        }
        /// In the menu bar the item names what it is about. A menu opened on a row is already about that row.
        func about(_ verb: String, _ rest: String, _ isPossible: (ContentsItem.ID) -> Bool) -> Bool {
            let row = target(item)
            let name = menuItem?.representedObject == nil ? row.map(ProjectSession.shortName(of:)) ?? "" : ""
            menuItem?.title = [verb, name, rest].filter { !$0.isEmpty }.joined(separator: " ")
            return row.map { isPossible($0.id) } ?? false
        }
        switch item.action {
        case #selector(undo(_:)): return title("Undo", session.undoName)
        case #selector(redo(_:)): return title("Redo", session.redoName)
        case #selector(newChapter(_:)): return session.isEditable
        case #selector(newScene(_:)): return session.isEditable && editor != nil
        case #selector(addSection(_:)):
            let offer = menuItem?.representedObject as? ProjectForm.Offer
            return session.isEditable || offer.flatMap(session.project.existing) != nil
        case #selector(renameRow(_:)): return about("Rename", "") { session.canChange($0) }
        case #selector(deleteRow(_:)): return about("Delete", "") { session.canChange($0) }
        case #selector(moveRowUp(_:)): return about("Move", "up") { moves($0)?.step(-1) != nil }
        case #selector(moveRowDown(_:)): return about("Move", "down") { moves($0)?.step(1) != nil }
        case #selector(setRowAside(_:)): return about("Move", "to Not placed") { moves($0)?.aside != nil }
        case #selector(showPreviousChapter(_:)): return neighbour(-1) != nil
        case #selector(showNextChapter(_:)): return neighbour(1) != nil
        default: return nil
        }
    }
}
