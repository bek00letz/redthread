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
    /// Set while the author looks over the chapters and scenes of a book that came from a Word file.
    var lookOver: LookOverController?
    var lookOverToolbar: LookOverToolbar?
    /// What is remembered of that file, if there was one.
    let arrival: Arrival?
    private(set) var writingToolbar: NSToolbar?
    /// Said once, for a moment.
    private var passing: Message?
    /// What the + button opens.
    private let adding = WritingMenu(.adding, title: "Add")
    private lazy var styles = StylesController(session)
    private(set) var titleRoom: TitleRoom?
    private var saveProblem: MessageError?
    private var putAway: [Message] = []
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
        super.init(window: window)
        window.contentViewController = split
        window.onStep = { [weak self] step in
            guard let self else { return }
            if let lookOver { return lookOver.step(step) }
            // While looking back the rows are out of sight, so nothing may move them.
            if versions == nil { split.stepRow(step) } else { NSSound.beep() }
        }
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
        split.onPutAway = { [weak self] message in
            self?.putAway.append(message)
            if message.action == .lookOver { Arrival.putAway(session.project.id, in: session.folders) }
            self?.refreshMessages()
        }
        window.layoutIfNeeded()
        titleRoom = TitleRoom(window, sidebar: split.splitViewItems[0], of: split.splitView)
        titleRoom?.update()
        session.observe(self) { [weak self] _ in self?.updateButtons() }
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
        if error == nil, !session.isUnnamed { if let note { putAway.append(.note(note)) } }
        refreshMessages()
    }

    /// Something that went well. It goes away by itself.
    func say(_ message: Message) {
        passing = message
        putAway.removeAll { $0 == message }
        refreshMessages()
        Task {
            try? await Task.sleep(for: .seconds(6))
            if passing == message { passing = nil }
            refreshMessages()
        }
    }

    /// One message at a time, the most important first.
    func refreshMessages() {
        var messages: [Message] = []
        if let saveProblem { messages.append(.saveFailed(saveProblem)) }
        if session.trouble.contains(.journalStopped) { messages.append(.journalStopped) }
        if case .readOnly(let reason) = session.package.access { messages.append(.readOnly(reason)) }
        if let passing { messages.append(passing) }
        if let note { messages.append(.note(note)) }
        if case .broughtBack = session.recovery { messages.append(.broughtBack) }
        if let notice = Message.notices(session.package.notices) { messages.append(notice) }
        if let arrival, !arrival.isPutAway { messages.append(.arrived(arrival.words)) }
        split.show(messages.first { !putAway.contains($0) })
    }

    private func act(_ message: Message) {
        guard let document = document as? NSDocument else { return }
        switch message.action {
        case .goBack:
            // Going back is an undo, so Redo brings the writing here again.
            split.undoRecovery()
            putAway.append(message)
            refreshMessages()
        case .saveCopy: document.saveAs(nil)
        case .tryAgain, .saveNow: document.save(nil)
        case .lookOver: lookOverChapters(nil)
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
    func windowDidResignKey(_ notification: Notification) { rememberPlace() }
    func windowWillClose(_ notification: Notification) { rememberPlace() }
}

extension ProjectWindowController: NSToolbarDelegate, NSUserInterfaceValidations {
    private static let styles = NSToolbarItem.Identifier("Styles"), scene = NSToolbarItem.Identifier("Scene")
    private static let add = NSToolbarItem.Identifier("Add")

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.toggleSidebar, .sidebarTrackingSeparator, .flexibleSpace, Self.styles, Self.scene, .space, Self.add]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(
        _ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar isInserted: Bool
    ) -> NSToolbarItem? {
        switch identifier {
        case Self.styles:
            return button(identifier, "Text styles", "textformat", MainMenu.tip(WritingMenu.showStyles(), "Text styles"), #selector(showStyles(_:)))
        case Self.scene:
            let command = WritingMenu.newScene()
            let item = button(identifier, command.title, WritingMenu.sceneSymbol, MainMenu.tip(command), command.action)
            item.isHidden = !usesScenes
            return item
        case Self.add: break
        default: return nil
        }
        let item = NSMenuToolbarItem(itemIdentifier: identifier)
        item.label = "Add"
        item.toolTip = "Add a section"
        item.image = NSImage(systemSymbolName: "plus", accessibilityDescription: "Add a section")
        item.menu = adding.menu
        item.showsIndicator = false
        // In a narrow window the title gives way, not the buttons.
        item.visibilityPriority = .high
        return item
    }

    private func button(
        _ identifier: NSToolbarItem.Identifier, _ label: String, _ symbol: String, _ tip: String, _ action: Selector?
    ) -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: identifier)
        item.label = label
        item.toolTip = tip
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        item.action = action
        item.isBordered = true
        item.visibilityPriority = .high
        return item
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
        case #selector(showStyles(_:)), #selector(showStylesAtCursor(_:)): isWriting && split.editor != nil && session.isEditable
        default: true
        }
    }
}
