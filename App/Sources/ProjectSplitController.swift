import AppKit
import ProjectEditor
import ProjectModel
import ProjectSession

/// Holds the sidebar and the page together. The commands are in `WritingCommands`, the bar above the page in
/// `ProjectMessages`.
final class ProjectSplitController: NSSplitViewController {
    let session: ProjectSession
    var contents: Contents
    /// Nil until the book was counted for the first time.
    var counts: WordCounts?
    let counter = WordCounter()
    var counting: Task<Void, Never>?
    let words: WordsPanel
    let sidebar: SidebarController
    private let host = PageHost()
    var editor: SectionEditor?
    let bar = MessageBarController()
    /// Find and replace, in the bar above the page and in the sidebar's place.
    private(set) lazy var find = FindController(self)
    private var sidebarItem: NSSplitViewItem?
    var pageItem: NSSplitViewItem?
    private var fit = SidebarFit(
        width: UserDefaults.standard.object(forKey: Remembered.width) as? Double ?? SidebarFit.usual,
        isHidden: UserDefaults.standard.bool(forKey: Remembered.isHidden)
    )
    /// The window's width when the sidebar was last fitted to it.
    private var fittedWidth: CGFloat?
    var isSidebarShown = true
    private var isSidebarMoving = false
    private var updating: DispatchWorkItem?
    private var remembering: DispatchWorkItem?

    var onMessage: (Message) -> Void = { _ in }
    var onPutAway: (Message) -> Void = { _ in }

    init(_ session: ProjectSession) {
        self.session = session
        contents = Contents(session.project)
        words = WordsPanel(session)
        sidebar = SidebarController(folding: session.memory.folding)
        super.init(nibName: nil, bundle: nil)
        // The sidebar comes and goes by one rule, `SidebarFit`, in full screen too.
        minimumThicknessForInlineSidebars = 0

        let sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebar)
        sidebarItem.minimumThickness = SidebarFit.least
        sidebarItem.maximumThickness = SidebarFit.most
        sidebarItem.canCollapseFromWindowResize = false
        // By itself AppKit makes a narrow window wider by the whole sidebar, and leaves it so.
        sidebarItem.collapseBehavior = .useConstraints
        addSplitViewItem(sidebarItem)
        self.sidebarItem = sidebarItem
        let page = NSSplitViewItem(viewController: host)
        // Less than half of the smallest window, because the sidebar has a margin besides its width. So asking for it
        // there never makes the window grow.
        page.minimumThickness = SidebarFit.least - 20
        addSplitViewItem(page)
        pageItem = page

        sidebar.onOpen = { [weak self] item, isClick in self?.open(item, isClick: isClick) }
        sidebar.onFold = { [weak self] folding in self?.session.memory.folding = folding }
        sidebar.onName = { [weak self] item, title in self?.rename(item, to: title) }
        sidebar.onDelete = { [weak self] item in self?.delete(item) }
        sidebar.moves = { [weak self] id in self?.moves(id) }
        sidebar.onMove = { [weak self] moves, slot in self?.move(moves, to: slot) }
        sidebar.spokenMoves = { [weak self] id in self?.spokenMoves(id) ?? [] }
        sidebar.onLeave = { [weak self] in self?.editor?.focus() }
        sidebar.labels = { [weak self] in self?.session.project.labels ?? [] }
        sidebar.footer.filters = { WritingMenu.filters(session.project.labels) }
        sidebar.footer.onShowAll = { [weak self] in self?.show(only: nil) }
        words.name = { [weak self] id in self.map { $0.contents.fullName(of: id, in: $0.session.project) } ?? "" }
        words.onOpen = { [weak self] in self?.open(.section($0), isClick: true) }
        words.onNewDay = { [weak self] in self?.showWords() }
        sidebar.footer.onCount = { [weak self] in self?.showWordCount(nil) }
        bar.onAct = { [weak self] message in self?.onMessage(message) }
        bar.onPutAway = { [weak self] message in self?.onPutAway(message) }
        host.onAdd = { [weak self] in self?.newChapter(nil) }
        host.canAdd = session.isEditable
        // Before the page hears of a change, because the page asks what its chapter is called.
        session.observe(self) { [weak self] change in self?.projectDidChange(change) }
        UndoDesk.shared.follow(session) { [weak self] in self?.viewIfLoaded?.window }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    // MARK: The sidebar's width

    private enum Remembered {
        static let width = "SidebarWidth", isHidden = "SidebarIsHidden"
    }

    private var pageRoom: Double {
        let page = PageLook(size: AppDelegate.shared?.textSize ?? PageLook.usualSize).comfortableWidth
        // Scroll bars that are always there take room from the page.
        let bar = NSScroller.preferredScrollerStyle == .legacy ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0
        return page + bar
    }

    /// Gives the sidebar the room there is for it. Called whenever that may have changed.
    func fitSidebar() {
        guard let sidebarItem, view.bounds.width > 0 else { return }
        // It is on its way. Where it ends is looked at again when it gets there.
        if isSidebarMoving { return }
        let width = fit.fitted(in: view.bounds.width, page: pageRoom)
        fittedWidth = view.bounds.width
        if (width != nil) != isSidebarShown { return moveSidebar(sidebarItem, isShown: width != nil) }
        guard let width else { return }
        view.layoutSubtreeIfNeeded()
        if abs(sidebar.view.frame.width - width) > 0.5 { splitView.setPosition(width, ofDividerAt: 0) }
    }

    private func moveSidebar(_ item: NSSplitViewItem, isShown: Bool) {
        isSidebarShown = isShown
        if !isShown, let focused = view.window?.firstResponder as? NSView, focused.isDescendant(of: sidebar.view) {
            editor?.focus()
        }
        guard view.window?.isVisible == true, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            item.isCollapsed = !isShown
            return fitSidebar()
        }
        isSidebarMoving = true
        NSAnimationContext.runAnimationGroup { _ in
            item.animator().isCollapsed = !isShown
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                self?.isSidebarMoving = false
                self?.fitSidebar()
            }
        }
    }

    private func rememberSidebar() {
        UserDefaults.standard.set(fit.width, forKey: Remembered.width)
        UserDefaults.standard.set(fit.isHidden, forKey: Remembered.isHidden)
    }

    override func splitViewDidResizeSubviews(_ notification: Notification) {
        super.splitViewDidResizeSubviews(notification)
        // Only a drag is a choice. Everything else is the window finding room.
        guard let sidebarItem, NSApp.currentEvent?.type == .leftMouseDragged, view.window?.inLiveResize == false,
              !isSidebarMoving, view.bounds.width == fittedWidth else { return }
        if sidebarItem.isCollapsed {
            if isSidebarShown { fit.hide(in: view.bounds.width, page: pageRoom) }
        } else {
            if !isSidebarShown { fit.show(in: view.bounds.width, page: pageRoom) }
            fit.width = sidebar.view.frame.width
        }
        isSidebarShown = !sidebarItem.isCollapsed
        rememberSidebar()
    }

    override func toggleSidebar(_ sender: Any?) {
        if isSidebarShown {
            fit.hide(in: view.bounds.width, page: pageRoom)
        } else {
            fit.show(in: view.bounds.width, page: pageRoom)
        }
        rememberSidebar()
        fitSidebar()
    }

    /// Shows the project where the author left it. Called once the window has its size.
    func start() {
        fitSidebar()
        let place = session.memory.place
        let known = place.flatMap { SectionID($0.section) }.flatMap { session.project.sections[$0] == nil ? nil : $0 }
        let section = known ?? firstToWrite
        sidebar.show(contents, workingIn: section)
        countWords()
        guard let section else { return host.show(nil) }
        makeEditor(section)
        if known != nil, let place { editor?.show(section, at: place) } else { editor?.show(section, at: nil) }
        followCaret()
    }

    /// The first chapter of the body, or whatever there is.
    private var firstToWrite: SectionID? {
        let project = session.project
        func first(_ nodes: [OutlineNode]) -> SectionID? {
            for node in nodes {
                if let section = project.sections[node.section], section.header.role != .part { return section.id }
                if let inside = first(node.children) { return inside }
            }
            return nil
        }
        return first(project.outline[.body]) ?? project.outline.all.first { project.sections[$0] != nil }
    }

    func makeEditor(_ section: SectionID) {
        let editor = SectionEditor(
            session: session, section: section, clipboard: Clipboard(type: Product.clipboardType),
            textSize: AppDelegate.shared?.textSize ?? PageLook.usualSize
        )
        editor.nameOfSection = { [weak self] in self?.contents.name(of: $0) ?? "" }
        editor.onMove = { [weak self] in self?.authorMoved() }
        editor.pageMenuItems = { WritingMenu.pageItems() }
        self.editor = editor
        host.show(editor)
        view.layoutSubtreeIfNeeded()
    }

    func focusText() { editor?.focus() }
    func applyTextSize() {
        if let size = AppDelegate.shared?.textSize { editor?.textSize = size }
        fitSidebar()
    }

    // MARK: Following the project

    private func projectDidChange(_ change: ProjectSession.Change) {
        let project = session.project, previous = change.previous
        func shape(_ project: Project) -> [ExactString]? {
            guard let id = editor?.section, let section = project.sections[id] else { return nil }
            return [section.title] + section.scenes.map(\.title)
        }
        updating?.cancel()
        if project.sections.isEmpty { find.close() }
        if change.cause != .edit || project.outline != previous.outline || shape(project) != shape(previous) {
            updateSidebar()
        } else {
            // Letters only change the first words of a scene. The list can wait until the hands rest.
            let work = DispatchWorkItem { [weak self] in self?.updateSidebar() }
            updating = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
        }
        if project.sections.isEmpty {
            editor = nil
            host.show(nil)
        } else if editor == nil, let first = firstToWrite {
            makeEditor(first)
        }
    }

    private func updateSidebar() {
        contents.update(session.project)
        // A label that was deleted can't be shown, and one with a new name says so.
        if let filter = sidebar.filter {
            sidebar.show(contents, only: session.project.labels.first { $0.id == filter.id })
        } else {
            sidebar.show(contents)
        }
        followCaret()
        countWords()
    }

    private func authorMoved() {
        followCaret()
        find.pageMoved()
        guard remembering == nil else { return }
        let work = DispatchWorkItem { [weak self] in self?.rememberPlace() }
        remembering = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    /// Where the words the author was at are now, after a change that moved them.
    func go(to place: ProjectSession.Place) {
        guard let editor, let section = session.project.sections[place.section] else { return }
        let caret = section.spot(at: min(place.range.lowerBound, section.length))
        editor.show(place.section, at: WritingPlace(section: place.section, caret: caret, selected: place.range.count))
        editor.focus()
    }

    /// Something else takes the writing's place in the window. A search stays behind with nobody to close it, so it ends.
    func putAway() {
        editor?.finishTyping()
        find.close()
        rememberPlace()
    }

    func rememberPlace() {
        remembering?.cancel()
        remembering = nil
        if let editor { session.memory.place = editor.place }
    }

    func followCaret() {
        guard let editor else { return }
        let isElsewhere = sidebar.marked?.section != editor.section || sidebar.marked?.scene != editor.scene
        sidebar.mark(editor.section, scene: editor.scene)
        if isElsewhere { showWords() }
    }

    func open(_ item: ContentsItem.ID, isClick: Bool) {
        guard let editor, let section = item.section, session.project.sections[section] != nil else { return }
        switch item {
        case .zone: return
        case .section: editor.show(section)
        case .scene(let scene, _):
            editor.show(section)
            editor.reveal(scene)
        }
        // After a click the author wants to write. With the arrow keys they are still looking.
        // The list takes the keyboard for itself while it handles the click, so this comes after that.
        if isClick { DispatchQueue.main.async { [weak self] in self?.focusText() } }
    }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        isAvailable(item) ?? isFindAvailable(item) ?? super.validateUserInterfaceItem(item)
    }
}

/// The place for the page. A project without any chapter says so, and offers the one thing to do.
final class PageHost: NSViewController {
    var onAdd: () -> Void = {}
    var canAdd = true

    override func loadView() {
        view = PaperView()
        view.frame = NSRect(x: 0, y: 0, width: 760, height: 700)
    }

    func show(_ page: NSViewController?) {
        loadViewIfNeeded()
        for child in children {
            child.view.removeFromSuperview()
            child.removeFromParent()
        }
        view.subviews.forEach { $0.removeFromSuperview() }
        guard let page else { return showEmpty() }
        addChild(page)
        page.view.frame = view.bounds
        page.view.autoresizingMask = [.width, .height]
        view.addSubview(page.view)
    }

    private func showEmpty() {
        let text = NSTextField(labelWithString: "No chapters yet")
        text.font = .preferredFont(forTextStyle: .title2)
        text.textColor = .secondaryLabelColor
        let stack = NSStackView(views: [text])
        stack.orientation = .vertical
        stack.spacing = 16
        if canAdd {
            let button = NSButton(title: "New chapter", target: self, action: #selector(add))
            button.controlSize = .large
            stack.addArrangedSubview(button)
        }
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor),
        ])
    }

    @objc private func add() { onAdd() }
}

/// The colour of the page, behind the toolbar as well.
private final class PaperView: NSView {
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = NSColor.textBackgroundColor.cgColor }
}
