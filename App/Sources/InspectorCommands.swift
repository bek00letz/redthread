import AppKit
import ProjectEditor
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
        inspector.onTurn = { [weak self] in
            self?.rememberSides()
            self?.followInInspector()
            self?.keyboard?.neverNobodys()
        }
        prepareHoles()
        let people = inspector.people
        people.chapter = { [weak self] id in self.map { $0.contents.fullName(of: id, in: $0.session.project) } ?? "" }
        people.beforeKeeping = { [weak self] in self?.editor?.finishTyping() }
        people.place = { [weak self] in self?.editor?.section }
        people.onLeave = { [weak self] in self?.focusText() }
        people.onLook = { [weak self] in self?.look(at: $0) }
        people.onFind = { [weak self] name in self?.find.open(name: name) { [weak self] in self?.inspector.people.focus() } }
        people.onRename = { [weak self] in self?.renaming.open($0) }
        people.onAdded = { [weak self] in self?.say(.added($0, to: $1, $2)) }
        people.onWrite = { [weak self] in self?.write(after: $0) }
        people.cardPage.selectedWords = { [weak self] in self?.selectedWords }
    }

    /// Shows what belongs to the scene the caret is in.
    func followInInspector() {
        inspector.people.isShown = isShowing(.people)
        inspector.people.authorMoved()
        guard isInspectorShown else { return }
        let owner = editor.flatMap { editor in session.project.sections[editor.section]?.noteOwner(at: editor.scene) }
        let chapter = editor.map { Subject.section($0.section) }
        inspector.follow(owner, owner.map { contents.placeName(of: $0, in: session.project) }, [owner.map { pinboard.subject(of: $0) }, chapter].compactMap(\.self))
        if inspector.isShowingLastPlaces { inspector.lastPlaces.keep { session.project.section(of: $0.id) != nil } }
    }

    // MARK: Commands

    /// Shows the panel, with the keyboard staying where it is.
    override func toggleInspector(_ sender: Any?) {
        // What has its place goes first. If the panel only came for that, it is gone with it.
        if wording.isOpen {
            let wasBorrowed = wording.hasBorrowed
            wording.close()
            if wasBorrowed { return }
        }
        if isInspectorShown, inspector.isShowingLastPlaces { inspector.show(.scene) }
        toggle(.inspector)
    }

    /// Whether this page of the panel can be seen.
    func isShowing(_ page: InspectorController.Page) -> Bool { isInspectorShown && inspector.guest == nil && inspector.page == page }

    /// The author wants this page of the panel, so whatever has its place for a while makes way.
    func openInspector(at page: InspectorController.Page) {
        wording.makeWay()
        inspector.show(page)
        if !isInspectorShown { toggle(.inspector) }
    }

    /// Puts the caret into the note, wherever the keyboard was.
    @objc func writeInMyHead(_ sender: Any?) {
        editor?.finishTyping()
        openInspector(at: .scene)
        inspector.jotting.focus()
    }

    /// The card of whoever the caret is in the name of. Otherwise the list of people and places, or the card that was open. The
    /// keyboard goes there.
    @objc func showPeople(_ sender: Any?) {
        editor?.finishTyping()
        if let name = nameAtCaret { return goToCard(of: name) }
        showPeoplePage()
        inspector.people.focus()
    }

    /// With the keyboard, from a name on the page.
    func goToCard(of name: ItemID) {
        editor?.finishTyping()
        showPeoplePage()
        inspector.people.openCard(named: name)
        inspector.people.focus()
    }

    private func showPeoplePage() { openInspector(at: .people) }

    /// Whose name the caret is in or right behind, or is selected, while the author is on the page. Before its first letter they
    /// are not in it yet, and a chapter often begins with a name.
    var nameAtCaret: ItemID? {
        guard var place = editor?.selection, isOnPage(view.window?.firstResponder as? NSView) else { return nil }
        if place.range.isEmpty {
            guard place.range.lowerBound > 0 else { return nil }
            place.range = (place.range.lowerBound - 1)..<place.range.lowerBound
        }
        return inspector.people.name(at: place)
    }

    @objc func showLastPlaces(_ sender: Any?) {
        editor?.finishTyping()
        inspector.lastPlaces.show(session.lastPlaces())
        openInspector(at: .lastPlaces)
        inspector.lastPlaces.focus()
    }

    private func leaveLastPlaces() {
        // Before the note comes, which is the one of the scene the author is in.
        editor?.comeBack()
        inspector.show(.scene)
        giveKeyboardBack(from: inspector.lastPlaces.view)
    }

    private func go(to last: LastPlace, isDone: Bool) {
        // The words may have moved since the list was made.
        guard let now = session.project.section(of: last.id) else { return NSSound.beep() }
        let place = session.lastPlaces(.max).first { $0.id == last.id }?.place ?? last.place
        guard now == place.section else { return NSSound.beep() }
        rememberPlace()
        // The arrow keys only look, and Escape leads back to where the author wrote.
        show(place, isInTheMiddle: true, isOnlyLooking: !isDone)
        if isDone { focusTextFromList() }
    }

    // MARK: People and places

    /// Shows the words something on a card comes from. The keyboard stays in the card, because the author often looks at
    /// one after the other. After a click on a button it can still be on the page, whose caret is somewhere else.
    /// - Parameter list: the list that led there, if it isn't the card.
    func look(at place: ProjectSession.Place, from list: NSView? = nil) {
        rememberPlace()
        showPage()
        if isOnPage(view.window?.firstResponder as? NSView) { if let list { view.window?.makeFirstResponder(list) } else { inspector.people.focus() } }
        editor?.look(at: place)
    }

    /// The author wants to change these words.
    func write(after place: ProjectSession.Place) {
        rememberPlace()
        showPage()
        editor?.write(after: place)
        focusTextFromList()
    }

    /// For a right click on words of the page: whose card they go on, and as what.
    func addingItem(_ page: SectionEditor) -> NSMenuItem? {
        words(at: page.selection).flatMap { inspector.people.addingItem($0, in: page.section) }
    }

    /// Words of one paragraph that are selected on the page.
    private var selectedWords: Passage? { editor.flatMap { words(at: $0.selection) } }

    private func words(at selection: ProjectSession.Place) -> Passage? {
        guard let section = session.project.sections[selection.section] else { return nil }
        let range = selection.range, start = section.location(at: range.lowerBound)
        guard !range.isEmpty, let words = session.project.passage(in: start.block, start.offset..<(start.offset + range.count)),
              words.range.count == range.count else { return nil }
        return words.trimmed
    }
}
