import AppKit
import ProjectModel
import ProjectSession

/// The commands about writing: chapters, scenes and undo. The menus and the buttons end here.
extension ProjectSplitController {
    @objc func undo(_ sender: Any?) { if !session.undo() { NSSound.beep() } }
    @objc func redo(_ sender: Any?) { if !session.redo() { NSSound.beep() } }

    @objc func newChapter(_ sender: Any?) {
        rememberPlace()
        do {
            let new = try session.addChapter(after: editor?.section)
            if editor == nil { makeEditor(new) }
            editor?.show(new)
            editor?.focus()
        } catch {
            NSSound.beep()
        }
    }

    @objc func newScene(_ sender: Any?) {
        editor?.addSceneBreak()
        editor?.focus()
    }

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
        switch item.action {
        case #selector(undo(_:)): return title("Undo", session.undoName)
        case #selector(redo(_:)): return title("Redo", session.redoName)
        case #selector(newChapter(_:)): return session.isEditable
        case #selector(newScene(_:)): return session.isEditable && editor != nil
        case #selector(showPreviousChapter(_:)): return neighbour(-1) != nil
        case #selector(showNextChapter(_:)): return neighbour(1) != nil
        default: return nil
        }
    }
}
