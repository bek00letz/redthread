import AppKit
import ProjectModel
import ProjectSession
import StoryCards
import StoryReading

/// Another name for somebody or somewhere, everywhere: opens the list in the sidebar's place, keeps it up to date, and makes the change.
///
/// Working out the list takes a moment in a long book, so it is done beside the writing, one at a time and always for the latest
/// name. While somebody writes, the list stays as it is, and catches up once they rest.
final class RenameController {
    unowned let split: ProjectSplitController
    let list = RenameListController()
    private var draft: RenameDraft?
    /// What the list shows, and the project it was worked out for.
    private var shown: (list: RenameList, draft: RenameDraft, project: Project)?
    private var isWorking = false, isWanted = false
    /// The change that is being made. Whoever closes the list or opens it for somebody else before that takes it back.
    private var changing: Task<Void, Never>?
    private var isChanging: Bool { changing != nil }
    /// They pressed the button, and it waits for the list to catch up.
    private var isPressed = false
    private var waiting: DispatchWorkItem?

    init(_ split: ProjectSplitController) {
        self.split = split
        list.onChange = { [weak self] in self?.change(to: $0) }
        list.onGo = { [weak self] in self?.go(to: $0) }
        list.onRename = { [weak self] in self?.press() }
        list.onClose = { [weak self] in self?.close() }
        split.session.observe(self) { [weak self] _ in self?.workSoon() }
        split.session.attention.observe(self) { [weak self] in if $0 == .rested || $0 == .turned { self?.workSoon() } }
        reader?.observe(self) { [weak self] in if $0 == .reading { self?.workSoon() } }
    }

    private var people: PeopleController { split.inspector.people }
    private var reader: BookReader? { people.reader }
    private var session: ProjectSession { split.session }
    var isShown: Bool { list.parent != nil }

    // MARK: Opening and closing

    func open(_ id: ItemID) {
        guard let reading = reader?.reading, let entity = reading.entity(id), entity.isNamed else { return NSSound.beep() }
        split.editor?.finishTyping()
        session.attention.turned()
        split.find.close()
        if draft?.item == entity.id, isShown { return focus() }
        takeBack()
        let new = RenameDraft(entity.id)
        (draft, shown, isPressed) = (new, nil, false)
        split.lendSidebar()
        if !isShown { split.sidebar.cover(with: list) }
        people.isAsking = false
        list.show(RenameList(new, after: nil, in: reading, project: session.project) { _ in "" }, new, isAnother: true)
        focus()
    }

    func focus() { list.focus() }

    /// Nothing they said here is kept, and they are back where they wrote.
    func close() {
        guard isShown else { return }
        waiting?.cancel()
        takeBack()
        (draft, shown, isPressed) = (nil, nil, false)
        // Before it goes, so that the next letter is already where they wrote.
        if split.keyboard?.isIn(list.view) == true { split.editor?.comeBack() }
        split.keyboard?.leave(list.view)
        split.sidebar.cover(with: nil)
        split.giveSidebarBack()
        people.isAsking = true
    }

    private func takeBack() {
        guard let changing else { return }
        changing.cancel()
        self.changing = nil
        if let item = shown?.draft.item { people.follow(item, names: []) }
    }

    /// The rows of the sidebar are needed.
    func uncoverSidebar() {
        guard isShown else { return }
        split.keepSidebar()
        close()
    }

    // MARK: Keeping up

    private func change(to new: RenameDraft) {
        guard let old = draft, !isChanging else { return }
        draft = new
        isPressed = false
        // An answer shows at once. While they type a name, it waits for the end of the word.
        let isName = old.name != new.name || old.forms != new.forms
        workSoon(after: isName ? 0.3 : 0)
    }

    private func workSoon(after delay: TimeInterval = 0.1) {
        guard draft != nil, !isChanging else { return }
        waiting?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.work() }
        waiting = work
        if delay == 0 { work.perform() } else { DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work) }
    }

    /// Whether the list says what would change right now.
    private var isCurrent: Bool { shown.map { $0.draft == draft && $0.project == session.project } ?? false }

    private func work() {
        guard var draft, !isChanging, session.attention.allows(.pause), !isCurrent else { return }
        // The reading follows the text, and tells when it is done.
        guard !isWorking, let reader, let reading = reader.reading, reader.isCurrent else { return isWanted = true }
        let project = session.project
        if let shown { draft.follow(from: shown.project, to: project) }
        self.draft = draft
        let titles = Dictionary(uniqueKeysWithValues: project.outline.all.map { ($0, split.contents.fullName(of: $0, in: project)) })
        (isWorking, isWanted) = (true, false)
        Task { [weak self, draft, earlier = shown?.list] in
            let new = await Task.detached(priority: .userInitiated) {
                RenameList(draft, after: earlier, in: reading, project: project) { titles[$0] ?? "" }
            }.value
            guard let self else { return }
            isWorking = false
            // Closed, or another name by now.
            guard let now = self.draft, now.item == draft.item else { return workSoon(after: 0) }
            if now == draft { show(new, draft, project) }
            if isWanted || !isCurrent { workSoon(after: 0) }
        }
    }

    private func show(_ new: RenameList, _ draft: RenameDraft, _ project: Project) {
        guard session.attention.allows(.pause) else { return }
        let old = shown
        shown = (new, draft, project)
        let isNews = isPressed && old.map { new.hasNews(since: $0.list) } ?? false
        list.show(new, draft, isAnother: false, remark: isNews ? "You wrote on, and something here is new. Nothing has changed yet." : nil)
        if isPressed, isCurrent {
            isPressed = false
            if !isNews { rename() }
        }
    }

    // MARK: What the author does

    private func go(to place: RenameList.Place) {
        let pin: PinID? = switch place.id.place {
        case .pinnedNote(let pin): pin
        case .pinnedThread(let thread): session.project.board?.threads.first { $0.id == thread }?.from
        default: nil
        }
        if let pin {
            split.pinboard.open(showing: pin)
            // As with a place on the page: they often look at one after the other.
            list.view.window?.makeFirstResponder(list.list.table)
            return
        }
        guard let section = place.section else { return }
        var range = 0..<0
        if case .block(let block) = place.id.place, let found = session.project.sections[section], let words = session.project.passage(in: block, place.id.from..<place.id.from + place.length) {
            range = PagePlaces(found).range(of: words) ?? range
        }
        split.look(at: .init(section: section, range: range), from: list.list.table)
    }

    private func press() {
        split.editor?.finishTyping()
        session.attention.turned()
        // What they wrote last may still be missing from the list.
        if isCurrent { return rename() }
        isPressed = true
        workSoon(after: 0)
    }

    private func rename() {
        guard let shown, shown.list.canChange, !isChanging else { return }
        // Their place on the page goes along with the words around it.
        split.editor?.comeBack()
        let new = shown.list, item = shown.draft.item
        // Before the change: the next reading may be there before the file is saved, and the card has to know the new name by then.
        people.follow(item, names: new.names)
        // And until then everything that is known of them stands under the new name.
        if let names = new.newNames { reader?.expect(names) }
        changing = Task {
            var problem: VersionFailure?
            do { try await session.rename(new, undoName: "Rename everywhere", keeping: "Before renaming \(Quoted.name(new.oldName))") } catch { problem = VersionFailure(error) }
            // Otherwise the list is closed, or somebody else's by now.
            let isOurs = !Task.isCancelled
            if isOurs { changing = nil }
            if isOurs || problem == nil { people.follow(item, names: problem == nil ? new.names : []) }
            switch problem {
            case nil:
                split.asking.renamed(item, to: new.newName, new.wordChanges)
                if isOurs { close() }
                UndoDesk.shared.offer(session)
                (split.view.window?.windowController as? ProjectWindowController)?.say(.renamed(new.oldName, new.newName, new.count))
            case _? where !isOurs: break
            case _? where !isCurrent:
                // They wrote on while the version was being saved. The list shows what is new, if anything is.
                isPressed = true
                workSoon(after: 0)
            case let failure?:
                if let window = split.view.window { failure.words(.renaming, app: Product.name).show(on: window) }
            }
        }
    }
}

extension ProjectSplitController {
    /// Whose name the author chose: the words selected on the page or the caret in them, or else the card that is open.
    var nameToChange: ItemID? {
        guard session.isEditable, let reader = inspector.people.reader else { return nil }
        if let selection = editor?.selection, isOnPage(view.window?.firstResponder as? NSView), let found = reader.name(at: selection) { return found }
        return isInspectorShown && inspector.page == .people ? inspector.people.openName : nil
    }

    @objc func renameEverywhere(_ sender: Any?) {
        guard let id = (sender as? NSMenuItem)?.representedObject as? ItemID ?? nameToChange else { return NSSound.beep() }
        renaming.open(id)
    }

    static func renameEverywhereItem(_ id: ItemID? = nil) -> NSMenuItem {
        let item = MainMenu.item("Rename everywhere…", #selector(renameEverywhere(_:)))
        item.representedObject = id
        return item
    }

    /// Neither a search nor a new name can go on where its list can't be seen.
    func closeLists() {
        find.close()
        renaming.close()
    }

    func uncoverSidebar() {
        find.uncoverSidebar()
        renaming.uncoverSidebar()
    }
}
