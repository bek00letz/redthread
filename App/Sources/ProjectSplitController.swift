import AppKit
import ProjectEditor
import ProjectModel
import ProjectSession

/// Holds the sidebar and the page together, and is where the commands about chapters, scenes and undo arrive.
final class ProjectSplitController: NSSplitViewController {
    private let session: ProjectSession
    private var contents: Contents
    private let sidebar: SidebarController
    private let host = PageHost()
    private var editor: SectionEditor?
    private let bar = MessageBarController()
    private var sidebarItem: NSSplitViewItem?
    private var pageItem: NSSplitViewItem?
    private var fit = SidebarFit(
        width: UserDefaults.standard.object(forKey: Remembered.width) as? Double ?? SidebarFit.usual,
        isHidden: UserDefaults.standard.bool(forKey: Remembered.isHidden)
    )
    /// The window's width when the sidebar was last fitted to it.
    private var fittedWidth: CGFloat?
    private var isSidebarShown = true
    private var isSidebarMoving = false
    private var updating: DispatchWorkItem?
    private var remembering: DispatchWorkItem?

    var onMessage: (Message) -> Void = { _ in }
    var onPutAway: (Message) -> Void = { _ in }

    init(_ session: ProjectSession) {
        self.session = session
        contents = Contents(session.project)
        sidebar = SidebarController(folding: session.memory.folding)
        super.init(nibName: nil, bundle: nil)
        // The sidebar comes and goes by one rule, `SidebarFit`, in full screen too.
        minimumThicknessForInlineSidebars = 0

        let sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebar)
        sidebarItem.minimumThickness = SidebarFit.least
        sidebarItem.maximumThickness = SidebarFit.most
        sidebarItem.canCollapseFromWindowResize = false
        addSplitViewItem(sidebarItem)
        self.sidebarItem = sidebarItem
        let page = NSSplitViewItem(viewController: host)
        // Half of the smallest window, so asking for the sidebar there never makes the window grow.
        page.minimumThickness = SidebarFit.least
        addSplitViewItem(page)
        pageItem = page

        sidebar.onOpen = { [weak self] item, isClick in self?.open(item, isClick: isClick) }
        sidebar.onFold = { [weak self] folding in self?.session.memory.folding = folding }
        sidebar.onLeave = { [weak self] in self?.editor?.focus() }
        bar.onAct = { [weak self] message in self?.onMessage(message) }
        bar.onPutAway = { [weak self] message in self?.onPutAway(message) }
        host.onAdd = { [weak self] in self?.newChapter(nil) }
        host.canAdd = session.isEditable
        // Before the page hears of a change, because the page asks what its chapter is called.
        session.observe(self) { [weak self] change in self?.projectDidChange(change) }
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

    private func makeEditor(_ section: SectionID) {
        let editor = SectionEditor(
            session: session, section: section, clipboard: Clipboard(type: Product.clipboardType),
            textSize: AppDelegate.shared?.textSize ?? PageLook.usualSize
        )
        editor.nameOfSection = { [weak self] in self?.contents.name(of: $0) ?? "" }
        editor.onMove = { [weak self] in self?.authorMoved() }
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
        sidebar.show(contents)
        followCaret()
    }

    private func authorMoved() {
        followCaret()
        guard remembering == nil else { return }
        let work = DispatchWorkItem { [weak self] in self?.rememberPlace() }
        remembering = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    func rememberPlace() {
        remembering?.cancel()
        remembering = nil
        if let editor { session.memory.place = editor.place }
    }

    private func followCaret() {
        guard let editor else { return }
        sidebar.mark(editor.section, scene: editor.scene)
    }

    private func open(_ item: ContentsItem.ID, isClick: Bool) {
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

    // MARK: Messages

    func show(_ message: Message?) {
        guard let pageItem else { return }
        let isShown = pageItem.topAlignedAccessoryViewControllers.contains { $0 === bar }
        if let message {
            bar.show(message)
            if !isShown { pageItem.addTopAlignedAccessoryViewController(bar) }
        } else if isShown {
            pageItem.topAlignedAccessoryViewControllers.removeAll { $0 === bar }
        }
    }

    func undoRecovery() {
        // Everything typed since is part of what is left behind, and Redo has all of it.
        while session.history.past.count > 1 { guard session.undo() else { return } }
        session.undo()
    }

    // MARK: Commands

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

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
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
        default: return super.validateUserInterfaceItem(item)
        }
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
