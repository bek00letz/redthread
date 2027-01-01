import AppKit
import ProjectEditor
import ProjectModel
import ProjectSession
import WordOpening

/// One window for one project: what is in it on the left, the page on the right.
final class ProjectWindowController: NSWindowController {
    let session: ProjectSession
    let split: ProjectSplitController
    /// Set while the author looks back at older versions.
    var versions: VersionsController?
    let versionsToolbar = VersionsToolbar()
    /// While pictures are being taken out of the file.
    var isRemovingPictures = false
    /// Set while the author looks over the chapters and scenes of a book that came from a file.
    var lookOver: LookOverController?
    var lookOverToolbar: LookOverToolbar?
    /// What is remembered of that file, if there was one.
    let arrival: Arrival?
    private(set) var writingToolbar: NSToolbar?
    /// Pages that are being printed or saved.
    var pageWork: PageWork?
    /// What there is to say about them.
    var pageMessage: Message?
    /// Said once, for a moment.
    private var passing: Message?
    /// What the + button opens.
    private let adding = WritingMenu(.adding, title: "Add")
    private lazy var styles = StylesController(session)
    private(set) var titleRoom: TitleRoom?
    private var saveProblem: MessageError?
    private let queue: MessageQueue<Message>
    private let watch: WritingWatch
    private(set) var alone: PageAlone?
    /// The author has been away for a while and hasn't written since.
    private var isAbsenceKnown = false
    private let note: Message.Note?

    init(_ session: ProjectSession, note: Message.Note?) {
        self.session = session
        self.note = note
        arrival = Arrival.of(session.project.id, in: session.folders)
        split = ProjectSplitController(session)
        let window = ProjectWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1080, height: 760),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: true
        )
        watch = WritingWatch(window, session.attention)
        queue = MessageQueue(session.attention) { $0.kind }
        super.init(window: window)
        window.contentViewController = split
        window.onStep = { [weak self] step in
            guard let self else { return }
            session.attention.turned()
            if let lookOver { return lookOver.step(step) }
            // While looking back the rows are out of sight, so nothing may move them.
            if versions == nil { split.stepRow(step) } else { NSSound.beep() }
        }
        window.keyboard = KeyboardDesk(window, writingIn: split.view) { [weak split] in split?.placeForKeyboard }
        window.keyboard?.onMove = { [weak split] in
            #if DEBUG
            Rehearsal.note("keyboard in \(type(of: $0)) \($0.accessibilityIdentifier())\($0.isHiddenOrHasHiddenAncestor ? ", out of sight" : "")")
            #endif
            split?.keyboardMoved(to: $0, from: $1)
        }
        alone = PageAlone(window, split) { [weak self] in self?.queue.shown.map { $0.kind != .news } ?? false }
        watch.isUnseen = { [weak alone] in alone?.isUnseen($0) ?? false }
        #if DEBUG
        watch.note = Rehearsal.note
        #endif
        window.minSize = NSSize(width: 380, height: 320)
        window.toolbarStyle = .unified
        window.tabbingMode = .disallowed
        // The app brings its windows back itself, with the text in them.
        window.isRestorable = false
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.delegate = self
        let toolbar = NSToolbar(identifier: "Project")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        window.toolbar = toolbar
        writingToolbar = toolbar
        placeWindow(window)
        split.onMessage = { [weak self] message in self?.act(message) }
        split.onPutAway = { [weak self] message in self?.dismiss(message) }
        queue.onShow = { [weak self] in self?.show($0) }
        queue.onWrittenOver = { [weak self] in self?.remember(putAway: $0) }
        window.layoutIfNeeded()
        titleRoom = TitleRoom(window, sides: [split.splitViewItems[0], split.splitViewItems[2]], of: split.splitView)
        titleRoom?.update()
        session.observe(self) { [weak self] _ in self?.projectDidChange() }
        #if DEBUG
        Rehearsal.tell(session.project, to: window)
        session.observe(self) { [weak self] _ in if let self { Rehearsal.tell(self.session.project, to: self.window) } }
        #endif
        split.start()
        refreshMessages()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func showWindow(_ sender: Any?) {
        super.showWindow(sender)
        split.focusText()
    }

    // MARK: Size and place

    /// Each project keeps its own window. A new one starts with the size of the last, a little further along.
    private func placeWindow(_ window: NSWindow) {
        shouldCascadeWindows = false
        #if DEBUG
        if let size = Rehearsal.windowSize {
            window.setContentSize(size)
            window.center()
            return
        }
        #endif
        let name = "Project \(session.project.id)"
        if !window.setFrameUsingName(name) {
            if window.setFrameUsingName("Project") {
                if !NSDocumentController.shared.documents.allSatisfy({ $0.windowControllers.isEmpty }) {
                    window.setFrameTopLeftPoint(window.cascadeTopLeft(from: NSPoint(x: window.frame.minX, y: window.frame.maxY)))
                }
            } else {
                window.setContentSize(NSSize(width: 1080, height: 760))
                window.center()
            }
        }
        window.setFrameAutosaveName(name)
    }

    func rememberPlace() { split.rememberPlace() }
    func applyTextSize() {
        split.applyTextSize()
        versions?.applyTextSize()
    }

    // MARK: Messages

    func saveEnded(_ error: (any Error)?) {
        // Cancelling the save panel is not a problem.
        if (error as? CocoaError)?.code == .userCancelled { return }
        saveProblem = error.map { $0 as? MessageError ?? MessageError(saving: $0, name: window?.title ?? "") }
        if error == nil, !session.isUnnamed { if let note { queue.putAway(.note(note)) } }
        refreshMessages()
    }

    /// Something that went well. It goes away by itself, once it was there to be read.
    func say(_ message: Message) {
        passing = message
        queue.renew(message)
        refreshMessages()
    }

    /// Something that stays until it is over or put away, and is news again each time.
    func renew(_ message: Message?) {
        if let message { queue.renew(message) }
        refreshMessages()
    }

    private func show(_ message: Message?) {
        // Words at risk are never faded, and bring everything back at once.
        if let message, message.kind != .news { alone?.comeBack() }
        split.show(message)
        // Once is enough. "Look over chapters and scenes" in the File menu is the way back.
        if message?.action == .lookOver { Arrival.putAway(session.project.id, in: session.folders) }
        guard let message, message == passing else { return }
        Task {
            try? await Task.sleep(for: .seconds(6))
            if passing == message { passing = nil }
            refreshMessages()
        }
    }

    /// Collects what there is to say, the most important first. What is shown of it, and when, is up to the queue.
    func refreshMessages() {
        var messages: [Message] = []
        let isStopped = session.trouble.contains(.journalStopped)
        if let saveProblem {
            let isHeldUp = !isStopped && saveProblem.isChanged && session.isHeldUp
            messages.append(isStopped ? .nothingWorks(saveProblem) : isHeldUp ? .heldUp(window?.title ?? "") : .saveFailed(saveProblem))
        }
        if isStopped { messages.append(.journalStopped) }
        if session.isInTrash { messages.append(.inTrash(session.package.location?.deletingPathExtension().lastPathComponent ?? "")) }
        if case .readOnly(let reason) = session.package.access { messages.append(.readOnly(reason)) }
        if let pageMessage { messages.append(pageMessage) }
        if let passing { messages.append(passing) }
        if let note { messages.append(.note(note)) }
        for waiting in session.waiting { messages.append(.waiting(waiting)) }
        // Going back undoes what came back. With anything written or changed since, it would undo that as well.
        if case .broughtBack = session.recovery, session.history.past.count == 1 { messages.append(.broughtBack) }
        if let came = session.cameAfterAll { messages.append(.cameAfterAll(came.count, isVersion: came.isVersion)) }
        messages += Message.notices(session.package.notices)
        let absence = session.absence
        isAbsenceKnown = absence != nil
        if let absence { messages.append(.absence(since: DayWords(today: session.clock.today).name(of: absence))) }
        if let arrival, !arrival.isPutAway { messages.append(.arrived(arrival.words)) }
        queue.messages = messages
    }

    private func projectDidChange() {
        updateButtons()
        // As soon as the author writes, they know where they are. And whatever they change, going back would undo it too.
        if isAbsenceKnown && session.absence == nil || queue.shown == .broughtBack { refreshMessages() }
    }

    private func dismiss(_ message: Message) {
        remember(putAway: message)
        queue.putAway(message)
    }

    private func remember(putAway message: Message) {
        if message.action == .whereWasI { session.putAwayAbsence() }
    }

    private func act(_ message: Message) {
        // Not one that is on its way out.
        guard message == queue.shown, let document = document as? ProjectDocument else { return }
        switch message.action {
        case .goBack:
            // Going back is an undo, so Redo brings the writing here again.
            split.undoRecovery()
            dismiss(message)
        case .saveCopy: document.saveCopy()
        case .keepWhatIsHere: document.keepWhatIsHere()
        case .tryAgain, .saveNow: document.save(nil)
        case .lookOver: lookOverChapters(nil)
        case .whereWasI:
            // The panel says the same from here on.
            dismiss(message)
            split.showLastPlaces(nil)
        case .openCopy(let writing):
            Task {
                do {
                    guard let app = AppDelegate.shared else { return }
                    try app.openUnnamed(try await app.library.copyUnsaved(writing), note: .copyOfUnsaved(writing.name))
                    dismiss(message)
                } catch {
                    guard let window, let failure = error as? LibraryFailure else { return AppDelegate.shared?.present(error) ?? () }
                    failure.words(about: writing.name, app: Product.name).show(on: window)
                }
            }
        case .stopPages: stopPages(nil)
        case .openCard(let id):
            dismiss(message)
            split.goToCard(of: id)
        case .showInFinder(let url): NSWorkspace.shared.activateFileViewerSelecting([url])
        case nil: break
        }
    }
}

extension ProjectWindowController: NSWindowDelegate {
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        // What was arranged isn't in the book yet, so closing asks about that first.
        guard let lookOver, lookOver.isBusy || lookOver.arrangement.isChanged else { return true }
        lookOver.leave(sender)
        return false
    }

    func windowDidResize(_ notification: Notification) {
        window?.saveFrame(usingName: "Project")
        split.fitSidebar()
    }
    func windowDidMove(_ notification: Notification) { window?.saveFrame(usingName: "Project") }
    /// A Mac can stay awake with the project open for longer than the author stays away.
    func windowDidBecomeKey(_ notification: Notification) { if !isAbsenceKnown, session.absence != nil { refreshMessages() } }
    func windowDidResignKey(_ notification: Notification) { rememberPlace() }
    func windowWillClose(_ notification: Notification) { rememberPlace() }
}

extension ProjectWindowController: NSToolbarDelegate, NSUserInterfaceValidations {
    private static let styles = NSToolbarItem.Identifier("Styles"), scene = NSToolbarItem.Identifier("Scene")
    /// Not the system's, which can't be given another command and is switched off while a popover is open.
    private static let sidebar = NSToolbarItem.Identifier("Sidebar")
    private static let add = NSToolbarItem.Identifier("Add"), inspector = NSToolbarItem.Identifier("Inspector")

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [Self.sidebar, .sidebarTrackingSeparator, .flexibleSpace, Self.styles, Self.scene, .space, Self.add, .inspectorTrackingSeparator, .flexibleSpace, Self.inspector]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(
        _ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar isInserted: Bool
    ) -> NSToolbarItem? {
        switch identifier {
        case Self.sidebar:
            let command = MainMenu.sidebar()
            return button(identifier, "Sidebar", "sidebar.leading", MainMenu.tip(command, "Show or hide the sidebar"), command.action)
        case Self.styles:
            return button(identifier, "Text styles", "textformat", MainMenu.tip(WritingMenu.showStyles(), "Text styles"), #selector(showStyles(_:)))
        case Self.scene:
            let command = WritingMenu.newScene()
            let item = button(identifier, command.title, WritingMenu.sceneSymbol, MainMenu.tip(command), command.action)
            item.isHidden = !usesScenes
            return item
        case Self.inspector:
            let command = MainMenu.inspector()
            return button(identifier, "Inspector", "sidebar.trailing", MainMenu.tip(command, "Show or hide the inspector"), command.action)
        case Self.add: break
        default: return nil
        }
        return ToolbarButton.make(identifier, "Add", .symbol("plus", spoken: "Add a section"), tip: "Add a section", menu: adding.menu)
    }

    private func button(
        _ identifier: NSToolbarItem.Identifier, _ label: String, _ symbol: String, _ tip: String, _ action: Selector?
    ) -> NSToolbarItem {
        ToolbarButton.make(identifier, label, .symbol(symbol), tip: tip, action)
    }

    private var usesScenes: Bool { ProjectForm.named(session.project.form).usesScenes }

    private func updateButtons() {
        window?.toolbar?.items.first { $0.itemIdentifier == Self.scene }?.isHidden = !usesScenes
        titleRoom?.update()
    }

    @objc func showStyles(_ sender: Any?) {
        guard let editor = split.editor, let item = window?.toolbar?.items.first(where: { $0.itemIdentifier == Self.styles }) else { return }
        styles.toggle(.button(item), for: editor)
    }

    @objc func showStylesAtCursor(_ sender: Any?) {
        if let editor = split.editor { styles.toggle(.cursor, for: editor) }
    }

    func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        switch item.action {
        case #selector(showStyles(_:)), #selector(showStylesAtCursor(_:)): isWriting && split.editor != nil && !split.isPageCovered && session.isEditable
        default: true
        }
    }
}
