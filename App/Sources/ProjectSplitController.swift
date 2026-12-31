import AppKit
import ProjectEditor
import ProjectModel
import ProjectSession

/// Holds the sidebar, the page and the inspector together. The commands are in `WritingCommands` and `InspectorCommands`,
/// the bar above the page in `ProjectMessages`.
final class ProjectSplitController: NSSplitViewController {
    let session: ProjectSession
    var contents: Contents
    /// Nil until the book was counted for the first time.
    var counts: WordCounts?
    let counter = WordCounter()
    var counting: Task<Void, Never>?
    let words: WordsPanel
    let sidebar: SidebarController
    let inspector: InspectorController
    /// Stands in the page's place for a while.
    let pinboard: Pinboard
    let asking: Asking
    let reading: Reading
    let host = PageHost()
    /// Nil in a project without any chapter.
    private(set) var pages: PagesController?
    /// The page with the keyboard, or the one that had it last. There can be a second one beside it (`SecondPage`).
    var editor: SectionEditor? { pages?.writing }
    /// Where the author was when the keyboard went to the list of chapters.
    private(set) var placeBeforeList: WritingPlace?
    let bar = MessageBarController()
    /// Find and replace, in the bar above the page and in the sidebar's place.
    private(set) lazy var find = FindController(self)
    /// Another name everywhere, in the same place.
    private(set) lazy var renaming = RenameController(self)
    private var sidebarItem: NSSplitViewItem?
    var pageItem: NSSplitViewItem?
    private var inspectorItem: NSSplitViewItem?
    var fit: WindowFit
    /// The window's width when the sides were last fitted to it.
    private var fittedWidth: CGFloat?
    private var shownSides: Set<WindowFit.Side> = [.sidebar]
    var isSidebarShown: Bool { shownSides.contains(.sidebar) }
    var isInspectorShown: Bool { shownSides.contains(.inspector) }
    private var areSidesMoving = false
    private var waitingForSides: [() -> Void] = []
    private var updating: DispatchWorkItem?
    /// The rows or the count are not yet what the project is.
    private var isBehind = false
    private var remembering: DispatchWorkItem?

    var onMessage: (Message) -> Void = { _ in }
    var onPutAway: (Message) -> Void = { _ in }

    init(_ session: ProjectSession) {
        self.session = session
        contents = Contents(session.project)
        words = WordsPanel(session)
        sidebar = SidebarController(folding: session.memory.folding)
        pinboard = Pinboard(session)
        asking = Asking(pinboard.desk)
        reading = Reading(session)
        inspector = InspectorController(session, model: Product.readingModel, desk: pinboard.desk)
        let known = UserDefaults.standard
        fit = WindowFit(
            sidebar: SidebarFit(
                width: known.object(forKey: Remembered.width) as? Double ?? SidebarFit.usual, isHidden: known.bool(forKey: Remembered.isHidden)
            ),
            inspector: SidebarFit(
                width: known.object(forKey: Remembered.inspectorWidth) as? Double ?? SidebarFit.usualInspector,
                isHidden: !session.memory.isInspectorOpen
            ),
            wantsSecondPage: session.memory.second?.isClosed == false
        )
        super.init(nibName: nil, bundle: nil)
        // Both sides come and go by one rule, `WindowFit`, in full screen too.
        minimumThicknessForInlineSidebars = 0

        let sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebar)
        sidebarItem.minimumThickness = SidebarFit.least
        sidebarItem.maximumThickness = SidebarFit.most
        sidebarItem.canCollapseFromWindowResize = false
        // By itself AppKit makes a narrow window wider by the whole panel, and leaves it so. The page makes room instead.
        sidebarItem.collapseBehavior = .useConstraints
        addSplitViewItem(sidebarItem)
        self.sidebarItem = sidebarItem
        let page = NSSplitViewItem(viewController: host)
        // Less than half of the smallest window, because a panel has a margin besides its width. So asking for one
        // there never makes the window grow.
        page.minimumThickness = SidebarFit.least - 20
        addSplitViewItem(page)
        pageItem = page
        let inspectorItem = NSSplitViewItem(inspectorWithViewController: inspector)
        inspectorItem.minimumThickness = SidebarFit.least
        inspectorItem.maximumThickness = SidebarFit.most
        inspectorItem.canCollapseFromWindowResize = false
        inspectorItem.collapseBehavior = .useConstraints
        inspectorItem.isCollapsed = true
        addSplitViewItem(inspectorItem)
        self.inspectorItem = inspectorItem
        prepareInspector()
        pinboard.prepare(self)
        asking.prepare(self)
        reading.prepare(self)

        sidebar.onOpen = { [weak self] item, isClick in self?.open(item, isClick: isClick) }
        sidebar.onFold = { [weak self] folding in self?.session.memory.folding = folding }
        sidebar.onName = { [weak self] item, title in self?.rename(item, to: title) }
        sidebar.onDelete = { [weak self] item in self?.delete(item) }
        sidebar.moves = { [weak self] id in self?.moves(id) }
        sidebar.takesWords = { [weak self] drag in self?.source(of: drag)?.canSetLoose ?? false }
        sidebar.onWords = { [weak self] drag in
            guard let self, let page = source(of: drag) else { return false }
            let holders = page.setDraggedLoose()
            showLoose(holders)
            return !holders.isEmpty
        }
        sidebar.onMove = { [weak self] moves, slot in self?.move(moves, to: slot) }
        sidebar.spokenMoves = { [weak self] id in self?.spokenActions(id) ?? [] }
        sidebar.onOpenBeside = { [weak self] item in self?.openBeside(item) }
        sidebar.outline.onLeaveBeside = { [weak self] in self?.openChosenBeside() }
        sidebar.onLeave = { [weak self] in self?.focusText() }
        sidebar.labels = { [weak self] in self?.session.project.labels ?? [] }
        sidebar.usesLabels = { [weak self] in self?.usesLabels ?? false }
        sidebar.footer.filters = { WritingMenu.filters(session.project.labels) }
        sidebar.footer.onShowAll = { [weak self] in self?.show(only: nil) }
        words.name = { [weak self] id in self.map { $0.contents.fullName(of: id, in: $0.session.project) } ?? "" }
        words.onOpen = { [weak self] in self?.open(.section($0), isClick: true) }
        words.onNewDay = { [weak self] in self?.showWords() }
        words.button = { [weak self] in self.flatMap { $0.isSidebarShown ? $0.sidebar.footer.count : nil } }
        words.onceButtonIsThere = { [weak self] in self?.onceSidesAreThere($0) }
        sidebar.footer.onCount = { [weak self] in self?.showWords(.counts, isButton: true) }
        bar.onAct = { [weak self] message in self?.onMessage(message) }
        bar.onPutAway = { [weak self] message in self?.onPutAway(message) }
        host.onAdd = { [weak self] in self?.newChapter(nil) }
        host.canAdd = session.isEditable
        // Before the page hears of a change, because the page asks what its chapter is called.
        session.observe(self) { [weak self] change in self?.projectDidChange(change) }
        session.attention.observe(self) { [weak self] in self?.attentionChanged($0) }
        UndoDesk.shared.follow(session) { [weak self] in self?.viewIfLoaded?.window }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    // MARK: The width of the sides

    private enum Remembered {
        static let width = "SidebarWidth", isHidden = "SidebarIsHidden", inspectorWidth = "InspectorWidth"
    }

    /// What one page needs.
    var pageRoom: Double {
        let page = PageLook(size: AppDelegate.shared?.textSize ?? PageLook.usualSize).comfortableWidth
        // Scroll bars that are always there take room from the page.
        let bar = NSScroller.preferredScrollerStyle == .legacy ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0
        return page + bar
    }

    private func item(_ side: WindowFit.Side) -> NSSplitViewItem? { side == .sidebar ? sidebarItem : inspectorItem }
    private func panel(_ side: WindowFit.Side) -> NSView { side == .sidebar ? sidebar.view : inspector.view }

    /// Gives the sidebar and the inspector the room there is for them. Called whenever that may have changed.
    func fitSidebar() {
        // They are on their way. Where that ends is looked at again when they get there.
        guard inspectorItem != nil, view.bounds.width > 0, !areSidesMoving else { return }
        let widths = fit.fitted(in: view.bounds.width, page: pageRoom)
        fittedWidth = view.bounds.width
        // The second page goes before the sides come, and comes when they are out of the way.
        if !fit.showsSecondPage { pages?.showOther(false) }
        if Set(widths.keys) != shownSides { return moveSides(to: widths) }
        view.layoutSubtreeIfNeeded()
        place(widths)
        if fit.showsSecondPage { pages?.showOther(true) }
    }

    /// What `fitSidebar` leads to, also while the sides are still on their way there.
    var hasRoomForSecondPage: Bool {
        var next = fit
        _ = next.fitted(in: view.bounds.width, page: pageRoom)
        return next.showsSecondPage
    }

    private func place(_ widths: [WindowFit.Side: Double]) {
        for (side, width) in widths where abs(panel(side).frame.width - width) > 0.5 {
            if side == .sidebar {
                splitView.setPosition(width, ofDividerAt: 0)
            } else {
                splitView.setPosition(splitView.bounds.width - width - splitView.dividerThickness, ofDividerAt: 1)
            }
        }
        limitSides()
    }

    /// Beside two pages, a side that is dragged stops where they would get too narrow.
    private func limitSides() {
        for side in shownSides {
            guard fit.showsSecondPage else {
                item(side)?.maximumThickness = SidebarFit.most
                continue
            }
            let others = shownSides.subtracting([side]).reduce(0) { $0 + panel($1).frame.width + splitView.dividerThickness }
            let room = view.bounds.width - WindowFit.twoPages(pageRoom) - others - splitView.dividerThickness
            item(side)?.maximumThickness = min(SidebarFit.most, max(SidebarFit.least, panel(side).frame.width, room.rounded(.down)))
        }
    }

    private func moveSides(to widths: [WindowFit.Side: Double]) {
        let new = Set(widths.keys), leaving = shownSides.subtracting(new), coming = new.subtracting(shownSides)
        session.attention.turned()
        shownSides = new
        // Whatever the author only looked at from there.
        if leaving.contains(.inspector) { editor?.comeBack() }
        for side in leaving { keyboard?.leave(panel(side)) }
        if leaving.contains(.sidebar) { words.close() }
        if leaving.contains(.inspector) { followInInspector() }
        if coming.contains(.inspector) { followInInspector() }
        guard view.window?.isVisible == true, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            // Those that leave go first, so that the window never has to hold all of them.
            for side in leaving { item(side)?.isCollapsed = true }
            hold(coming, at: widths)
            for side in coming { item(side)?.isCollapsed = false }
            view.layoutSubtreeIfNeeded()
            letGo(coming)
            return fitSidebar()
        }
        areSidesMoving = true
        hold(coming, at: widths)
        NSAnimationContext.runAnimationGroup { context in
            #if DEBUG
            if let slowness = Rehearsal.slowness { context.duration = slowness }
            #endif
            for side in leaving { item(side)?.animator().isCollapsed = true }
            for side in coming { item(side)?.animator().isCollapsed = false }
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                self?.letGo(coming)
                self?.areSidesMoving = false
                self?.fitSidebar()
                self?.sidesArrived()
            }
        }
    }

    /// For what needs a side to be where it belongs. A popover doesn't open at all from a button that is still outside the window.
    func onceSidesAreThere(_ work: @escaping () -> Void) {
        waitingForSides.append(work)
        sidesArrived()
    }

    private func sidesArrived() {
        guard !areSidesMoving else { return }
        let works = waitingForSides
        waitingForSides = []
        for work in works { work() }
    }

    /// AppKit brings a panel back as wide as it last was. There may be less room for it now.
    private func hold(_ sides: Set<WindowFit.Side>, at widths: [WindowFit.Side: Double]) {
        for side in sides { item(side)?.maximumThickness = widths[side] ?? SidebarFit.most }
    }

    private func letGo(_ sides: Set<WindowFit.Side>) {
        for side in sides { item(side)?.maximumThickness = SidebarFit.most }
    }

    func rememberSides() {
        let known = UserDefaults.standard
        known.set(fit.sidebar.width, forKey: Remembered.width)
        known.set(fit.isHidden(.sidebar), forKey: Remembered.isHidden)
        known.set(fit.inspector.width, forKey: Remembered.inspectorWidth)
        // The sidebar is the same in every window. The inspector belongs to the one it was opened in.
        // Only the author's own note comes back with the book. Everything else there is opened by hand.
        session.memory.isInspectorOpen = !fit.isHidden(.inspector) && inspector.page == .scene
    }

    override func splitViewDidResizeSubviews(_ notification: Notification) {
        super.splitViewDidResizeSubviews(notification)
        // Only a drag is a choice. Everything else is the window finding room.
        guard NSApp.currentEvent?.type == .leftMouseDragged, view.window?.inLiveResize == false,
              !areSidesMoving, view.bounds.width == fittedWidth else { return }
        for side in WindowFit.Side.allCases {
            guard let item = item(side) else { return }
            let wasShown = shownSides.contains(side)
            if item.isCollapsed {
                if wasShown { fit.hide(side, in: view.bounds.width, page: pageRoom) }
                shownSides.remove(side)
            } else {
                if !wasShown { fit.show(side, in: view.bounds.width, page: pageRoom) }
                shownSides.insert(side)
                fit[side].width = panel(side).frame.width
                if !wasShown, side == .inspector { followInInspector() }
            }
        }
        rememberSides()
        // One side's width is the other one's room. A side dragged open can also need that of the second page, but nothing
        // may move while it is being dragged. The default mode of the run loop is back when the author lets go.
        guard fit.wantsSecondPage else { return }
        limitSides()
        RunLoop.main.perform(inModes: [.default]) { [weak self] in MainActor.assumeIsolated { self?.fitSidebar() } }
    }

    func toggle(_ side: WindowFit.Side) {
        if shownSides.contains(side) {
            fit.hide(side, in: view.bounds.width, page: pageRoom)
        } else {
            fit.show(side, in: view.bounds.width, page: pageRoom)
        }
        rememberSides()
        endHiddenSearch()
        fitSidebar()
    }

    /// The list of a search or of a new name is in the sidebar's place. When that goes, nobody could see or close it any more.
    func endHiddenSearch() {
        var next = fit
        if find.list.parent != nil || renaming.isShown, next.fitted(in: view.bounds.width, page: pageRoom)[.sidebar] == nil { closeLists() }
    }

    /// Shows the sidebar for a search, which is no choice about the sidebar itself.
    func lendSidebar() {
        guard !isSidebarShown else { return }
        fit.lend(.sidebar, in: view.bounds.width, page: pageRoom)
        fitSidebar()
    }

    func giveSidebarBack() {
        fit.giveBack(.sidebar)
        fitSidebar()
    }

    func keepSidebar() { fit.keep(.sidebar) }

    override func toggleSidebar(_ sender: Any?) { toggle(.sidebar) }
    /// For the menu and the button. Every window answers `toggleSidebar` itself. That of an open popover then says that there
    /// is no sidebar, and both would be switched off.
    @objc func showOrHideSidebar(_ sender: Any?) { toggle(.sidebar) }

    /// Shows the project where the author left it. Called once the window has its size.
    func start() {
        fitSidebar()
        sidebar.show(contents, workingIn: rememberedPlace.flatMap { SectionID($0.section) } ?? session.firstToWrite)
        offerLabels()
        countWords()
        updateHoles()
        if session.project.sections.isEmpty { return host.show(nil) }
        openPages()
        followCaret()
    }

    /// Nil if that chapter isn't there.
    private var rememberedPlace: WritingPlace? {
        guard let place = session.memory.place, let id = SectionID(place.section), session.project.sections[id] != nil else { return nil }
        return place
    }

    /// One page or two, as the author left them. Also when all chapters were gone, and some are back.
    private func openPages() {
        let place = rememberedPlace
        guard let section = place.flatMap({ SectionID($0.section) }) ?? session.firstToWrite else { return }
        makeEditor(section)
        editor?.show(section, at: place)
        restoreSecondPage()
        if pages?.other == nil { fit.hideSecondPage() } else { fit.showSecondPage() }
        fitSidebar()
    }

    func makeEditor(_ section: SectionID) {
        let pages = PagesController(newPage(section))
        prepare(pages)
        self.pages = pages
        host.show(pages)
        view.layoutSubtreeIfNeeded()
    }

    /// The page these words are dragged from. Nil if they come from anywhere else.
    private func source(of drag: any NSDraggingInfo) -> SectionEditor? { pages?.pages.first { $0.isSource(of: drag) } }

    /// Where the author is working: the page, or what stands in its place.
    func focusText() { if let cover = host.cover { cover.focus() } else { editor?.focus() } }
    /// Now, so that the letter after a key isn't lost. And once more, because a list takes the keyboard for itself while it
    /// handles a click, also after it has said what was clicked.
    func focusTextFromList() {
        focusText()
        DispatchQueue.main.async { [weak self] in self?.focusText() }
    }

    var keyboard: KeyboardDesk? { (view.window as? ProjectWindow)?.keyboard }
    /// The author is done with something. They write on where they were.
    func giveKeyboardBack(from view: NSView? = nil) { keyboard?.giveBack(from: view) }

    func applyTextSize() {
        if let size = AppDelegate.shared?.textSize {
            for page in pages?.pages ?? [] { page.textSize = size }
            inspector.jotting.textSize = size
            inspector.lastPlaces.textSize = size
            inspector.people.textSize = size
            pinboard.textSize = size
            asking.textSize = size
            inspector.holes.textSize = size
        }
        fitSidebar()
    }

    // MARK: Following the project

    private func projectDidChange(_ change: ProjectSession.Change) {
        let project = session.project, previous = change.previous
        func shape(_ project: Project, _ isWriting: Bool) -> [ExactString]? {
            guard let id = editor?.section, let section = project.sections[id] else { return nil }
            return isWriting ? section.scenes.map { ExactString("\($0.id)") } : [section.title] + section.scenes.map(\.title)
        }
        updating?.cancel()
        if project.sections.isEmpty { closeLists() }
        // Undo shows what it changes.
        if case .travel(_?) = change.cause, project.sections != previous.sections { showPage() }
        // The rows, their names and the count stay as they are until the author rests or turns to the app. Only a row that
        // comes, goes or moves is there at once, because they did that on purpose.
        let isWriting = session.attention.state == .writing
        isBehind = true
        if change.cause != .edit || project.outline != previous.outline || shape(project, isWriting) != shape(previous, isWriting) {
            updateSidebar()
        } else if !isWriting {
            let work = DispatchWorkItem { [weak self] in self?.updateSidebar() }
            updating = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
        }
        if project.sections.isEmpty {
            session.attention.turned()
            pages = nil
            fit.hideSecondPage()
            host.show(nil)
            followInInspector()
        } else if editor == nil {
            openPages()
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
        if session.attention.state == .writing { return }
        isBehind = false
        offerLabels()
        countWords()
        updateHoles()
    }

    private func attentionChanged(_ event: WritingAttention.Event) {
        if event == .rested || event == .turned, isBehind { updateSidebar() }
        if event == .turned {
            closeEmptyBar()
            updateHoles()
        }
    }

    func authorMoved() {
        followCaret()
        find.pageMoved()
        rememberSoon()
    }

    /// The keyboard went to another view of the window.
    func keyboardMoved(to view: NSView, from before: NSView?) {
        if view === sidebar.outline, before !== view { placeBeforeList = editor?.place }
        if !isOnPage(view) { session.attention.turned() }
        pages?.keyboardMoved(to: view)
    }

    /// In the text or the title of a chapter, on either page.
    func isOnPage(_ view: NSView?) -> Bool {
        guard let view, !isPageCovered, let pages = pages?.viewIfLoaded else { return false }
        return view.isDescendant(of: pages)
    }

    func rememberSoon() {
        guard remembering == nil else { return }
        let work = DispatchWorkItem { [weak self] in self?.rememberPlace() }
        remembering = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    /// Where the words the author was at are now, after a change that moved them.
    func go(to place: ProjectSession.Place) {
        show(place)
        editor?.focus()
    }

    /// - Parameters:
    ///   - isInTheMiddle: for somewhere the author has not been for a while, with what they wrote before it above.
    ///   - isOnlyLooking: they come back to where they wrote.
    func show(_ place: ProjectSession.Place, isInTheMiddle: Bool = false, isOnlyLooking: Bool = false) {
        guard let editor, let section = session.project.sections[place.section] else { return }
        showPage()
        let caret = section.spot(at: min(place.range.lowerBound, section.length))
        let there = WritingPlace(
            section: place.section, caret: caret, selected: place.range.count, top: isInTheMiddle ? caret : nil,
            topDistance: isInTheMiddle ? host.view.safeAreaRect.height / 2 : 0
        )
        if isOnlyLooking { editor.look(around: there) } else { editor.show(place.section, at: there) }
    }

    /// Something else takes the writing's place in the window. A search stays behind with nobody to close it, so it ends.
    /// - Parameter isPageOnly: the sidebar stays. A search is about the page and ends all the same, but a new name can go on.
    func putAway(isPageOnly: Bool = false) {
        session.attention.turned()
        editor?.finishTyping()
        if isPageOnly { find.close() } else { closeLists() }
        rememberPlace()
    }

    func rememberPlace() {
        remembering?.cancel()
        remembering = nil
        pinboard.rememberPlace()
        guard let pages else { return }
        session.memory.place = pages.writing.place
        if let other = pages.other { session.memory.second = SecondPage(place: other.place, isOnTheLeft: pages.isOtherOnTheLeft) }
    }

    func followCaret() {
        guard let editor else { return }
        // Whoever reads the book as pages is where they read. Everything else goes on being about where they write.
        let (section, scene) = reading.place ?? (editor.section, editor.scene)
        let isElsewhere = sidebar.marked?.section != section || sidebar.marked?.scene != scene
        sidebar.mark(section, scene: scene)
        if isElsewhere { if session.attention.state == .writing { isBehind = true } else { showWords() } }
        followInInspector()
    }

    func open(_ item: ContentsItem.ID, isClick: Bool) {
        guard let editor, let section = item.section, session.project.sections[section] != nil else { return }
        // Whoever reads goes on reading there.
        if reading.turn(to: item) { return isClick ? focusTextFromList() : () }
        // With the arrow keys they pass by what is on no page. A click leads to where it is written.
        if reading.isOpen, !isClick { return }
        showPage()
        switch item {
        case .zone: return
        case .section: editor.show(section)
        case .scene(let scene, _):
            editor.show(section)
            editor.reveal(scene)
        }
        // After a click the author wants to write. With the arrow keys they are still looking.
        if isClick { focusTextFromList() }
    }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        isCoveredCommandAvailable(item) ?? isPinboardCommandAvailable(item) ?? isAskingAvailable(item) ?? isReadingAvailable(item) ?? isAvailable(item) ?? isPageCommandAvailable(item) ?? isFindAvailable(item) ?? super.validateUserInterfaceItem(item)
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

    /// What stands in the page's place for a while. The page is only hidden, so everything on it stays as it was.
    private(set) var cover: (any InPlaceOfPage)?

    func show(_ page: NSViewController?) {
        loadViewIfNeeded()
        for child in children where child !== cover {
            child.view.removeFromSuperview()
            child.removeFromParent()
        }
        view.subviews.forEach { if $0 !== cover?.view { $0.removeFromSuperview() } }
        if let page { place(page) } else { showEmpty() }
        hidePage()
    }

    /// It has the keyboard at once, so the next letter isn't written into the page behind it.
    func cover(with other: (any InPlaceOfPage)?) {
        guard other !== cover else { return }
        let old = cover
        cover = other
        if let other { place(other) }
        hidePage()
        old?.view.removeFromSuperview()
        old?.removeFromParent()
        for shown in view.subviews where !shown.isHidden { shown.fadeIn() }
        other?.focus()
    }

    private func hidePage() { for part in view.subviews where part !== cover?.view { part.isHidden = cover != nil } }

    private func place(_ page: NSViewController) {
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
