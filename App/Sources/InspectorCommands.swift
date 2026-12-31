import AppKit
import ProjectModel
import ProjectSession

/// The panel on the right: opening it, following the caret, and finding back into the story.
extension ProjectSplitController {
    func prepareInspector() {
        inspector.jotting.place = { [weak self] in self?.editor?.selection }
        // Letters just typed on the page can have begun a new scene.
        inspector.jotting.onLeftBehind = { [weak self] in self?.sayLeftBehind($0) }
        inspector.jotting.onFocus = { [weak self] in self?.followInInspector() }
        // The panel stays. Going to the page is what the author wants.
        inspector.jotting.onLeave = { [weak self] in self?.focusText() }
        inspector.lastPlaces.onBack = { [weak self] in self?.leaveLastPlaces() }
        inspector.lastPlaces.onGo = { [weak self] place, isDone in self?.go(to: place, isDone: isDone) }
    }

    /// Shows what belongs to the scene the caret is in.
    func followInInspector() {
        guard isInspectorShown else { return }
        let owner = editor.flatMap { editor in session.project.sections[editor.section]?.noteOwner(at: editor.scene) }
        inspector.follow(owner, owner.map { contents.placeName(of: $0, in: session.project) })
        if inspector.isShowingLastPlaces { inspector.lastPlaces.keep { session.project.section(of: $0.id) != nil } }
    }

    // MARK: Commands

    /// Shows the panel, with the keyboard staying where it is.
    override func toggleInspector(_ sender: Any?) {
        if isInspectorShown { inspector.showLastPlaces(false) }
        toggle(.inspector)
    }

    /// Puts the caret into the note, wherever the keyboard was.
    @objc func writeInMyHead(_ sender: Any?) {
        editor?.finishTyping()
        inspector.showLastPlaces(false)
        if !isInspectorShown { toggle(.inspector) }
        inspector.jotting.focus()
    }

    @objc func showLastPlaces(_ sender: Any?) {
        editor?.finishTyping()
        inspector.lastPlaces.show(session.lastPlaces())
        inspector.showLastPlaces(true)
        if !isInspectorShown { toggle(.inspector) }
        inspector.lastPlaces.focus()
    }

    private func leaveLastPlaces() {
        inspector.showLastPlaces(false)
        giveKeyboardBack(from: inspector.lastPlaces.view)
    }

    private func go(to last: LastPlace, isDone: Bool) {
        // The words may have moved since the list was made.
        guard let now = session.project.section(of: last.id) else { return NSSound.beep() }
        let place = session.lastPlaces(.max).first { $0.id == last.id }?.place ?? last.place
        guard now == place.section else { return NSSound.beep() }
        rememberPlace()
        show(place, isInTheMiddle: true)
        if isDone { focusTextFromList() }
    }
}
