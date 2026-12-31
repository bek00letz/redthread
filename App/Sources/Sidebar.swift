import AppKit
import ProjectEditor
import ProjectModel
import ProjectSession

/// What is in the project. It shows exactly what `Contents` lists.
final class SidebarController: NSViewController {
    /// One row. A class, because the outline view needs something that stays the same while its text changes.
    final class Row: NSObject {
        var item: ContentsItem
        var children: [Row]
        weak var parent: Row?

        init(_ item: ContentsItem, parent: Row? = nil) {
            self.item = item
            children = []
            self.parent = parent
            super.init()
            children = item.children.map { Row($0, parent: self) }
        }
    }

    /// A row was chosen, with a click or by moving there with the keyboard.
    var onOpen: (ContentsItem.ID, _ isClick: Bool) -> Void = { _, _ in }
    /// The author wants a row on the second page.
    var onOpenBeside: (ContentsItem.ID) -> Void = { _ in }
    /// The author opened or closed a row.
    var onFold: (Folding) -> Void = { _ in }
    /// Return, Tab or Escape: back to the text.
    var onLeave: () -> Void = {}

    /// The author gave a row another title.
    var onName: (ContentsItem, String) -> Void = { _, _ in }
    var onDelete: (ContentsItem) -> Void = { _ in }
    /// The labels of the project, for the menu of a row.
    var labels: () -> [SceneLabel] = { [] }
    /// Whether the book uses them.
    var usesLabels: () -> Bool = { false }
    /// Where a row can go. Nil for one that stays where it is, or when nothing may be changed.
    var moves: (ContentsItem.ID) -> Moves? = { _ in nil }
    var onMove: (Moves, Slot) -> Void = { _, _ in }
    /// Puts on a dragged row what else it is, for the pinboard.
    var onCarry: (ContentsItem.ID, NSPasteboardItem) -> Void = { _, _ in }
    /// What VoiceOver offers for a row: opening it beside, and the same moves, because it can't drag.
    var spokenMoves: (ContentsItem.ID) -> [NSAccessibilityCustomAction] = { _ in [] }

    struct Naming {
        let row: Row
        let cell: SidebarCell
        /// The keyboard was in the list, and goes back there.
        let startedInList: Bool
    }

    var naming: Naming?
    /// What the list has to show once naming ends.
    var waitingContents: Contents?
    /// The row being dragged.
    var dragging: Moves?
    /// Whether what is dragged are words of this book that can become a loose scene, and what happens when they are let go.
    var takesWords: (any NSDraggingInfo) -> Bool = { _ in false }
    var onWords: (any NSDraggingInfo) -> Bool = { _ in false }
    /// Such words are over the list.
    var areWordsOver = false
    /// The closed row something is held over, and what opens it.
    var held: (row: Row, opening: Timer)?
    /// Where the dragged row would land now.
    var proposed: Slot?
    /// What the list was last asked to show.
    private var shownContents: Contents?
    /// Where the author was last said to be.
    private(set) var marked: (section: SectionID, scene: SceneID?)?

    private(set) var rows: [Row] = []
    private var folding: Folding
    /// Where the author is. Its scenes are the ones listed.
    private var working: SectionID?
    /// What each row was last told to be. A row that says otherwise was opened or closed by the author.
    private var told: [ContentsItem.ID: Bool] = [:]
    let outline = SidebarOutline()
    /// Where the dragged row will land.
    let landing = LandingMark()
    let scroll = SidebarScrollView()
    private var isQuiet = false
    /// The word count, and what is shown.
    let footer = SidebarFooter()
    /// Only rows with this label are listed, and what they are inside of. All of them are open then, and none can be
    /// moved: a place between two rows would not say what lies hidden there.
    private(set) var filter: SceneLabel?
    /// What the author closed in such a list. It is not remembered.
    private var closedInFilter: Set<ContentsItem.ID> = []
    private let nothing = NSTextField(wrappingLabelWithString: "")

    init(folding: Folding) {
        self.folding = folding
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let column = NSTableColumn(identifier: .init("Title"))
        column.resizingMask = .autoresizingMask
        outline.addTableColumn(column)
        outline.outlineTableColumn = column
        outline.headerView = nil
        outline.style = .sourceList
        outline.backgroundColor = .clear
        outline.rowSizeStyle = .default
        outline.floatsGroupRows = false
        outline.allowsEmptySelection = true
        outline.allowsMultipleSelection = false
        outline.autosaveExpandedItems = false
        outline.dataSource = self
        outline.delegate = self
        outline.target = self
        outline.action = #selector(clicked)
        outline.onLeave = { [weak self] in self?.onLeave() }
        // After the keyboard has moved on, not while it is moving.
        outline.onRest = { [weak self] in
            DispatchQueue.main.async {
                self?.tidy()
                self?.markAgain()
            }
        }
        outline.setAccessibilityLabel("Contents")
        prepareForEditing()

        // The system's line is in the accent colour, which can't be seen on this tint.
        outline.draggingDestinationFeedbackStyle = .none
        outline.onDragIn = { [weak self] in self?.beginDrop($0) }
        outline.onDragOut = { [weak self] in self?.leaveDrop() }

        scroll.documentView = outline
        let back = TintView()
        back.onExit = { [weak self] in self?.tidy() }
        back.frame = NSRect(x: 0, y: 0, width: 240, height: 700)
        nothing.font = .preferredFont(forTextStyle: .callout)
        nothing.textColor = RowLook.quiet
        nothing.alignment = .center
        nothing.isHidden = true
        for view in [scroll, landing, nothing, footer] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            back.addSubview(view)
        }
        // The list goes on behind the footer, so that a row dragged to the edge of the window still scrolls it.
        var rules = [(scroll, back.bottomAnchor), (landing, footer.topAnchor)].flatMap { (view: NSView, bottom) in [
            view.topAnchor.constraint(equalTo: back.topAnchor), view.bottomAnchor.constraint(equalTo: bottom),
            view.leadingAnchor.constraint(equalTo: back.leadingAnchor), view.trailingAnchor.constraint(equalTo: back.trailingAnchor),
        ] }
        rules += [
            footer.leadingAnchor.constraint(equalTo: back.leadingAnchor), footer.trailingAnchor.constraint(equalTo: back.trailingAnchor),
            footer.bottomAnchor.constraint(equalTo: back.bottomAnchor),
            nothing.topAnchor.constraint(equalTo: back.safeAreaLayoutGuide.topAnchor, constant: 32),
            nothing.leadingAnchor.constraint(equalTo: back.leadingAnchor, constant: 24),
            nothing.trailingAnchor.constraint(equalTo: back.trailingAnchor, constant: -24),
        ]
        NSLayoutConstraint.activate(rules)
        view = back
    }

    /// Puts something else in the place of the list for a while, or takes it away again. The list stays as it was.
    func cover(with other: NSViewController?) {
        for child in children {
            child.view.removeFromSuperview()
            child.removeFromParent()
        }
        if let other {
            addChild(other)
            other.view.frame = view.bounds
            other.view.autoresizingMask = [.width, .height]
            view.addSubview(other.view)
        }
        // Hidden, so that neither the keyboard nor VoiceOver finds what can't be seen.
        for part in [scroll, footer] as [NSView] { part.isHidden = other != nil }
        nothing.alphaValue = other == nil ? 1 : 0
        guard animates else { return }
        for shown in other.map({ [$0.view] }) ?? [scroll, footer] {
            shown.alphaValue = 0
            NSAnimationContext.runAnimationGroup { context in
                Motion.settle(context, 0.22)
                shown.animator().alphaValue = 1
            }
        }
    }

    /// Below the toolbar, with a little air above the first heading, and down to the footer.
    override func viewDidLayout() {
        super.viewDidLayout()
        let top = view.safeAreaInsets.top + 8, bottom = footer.frame.height + 8, clip = scroll.contentView
        guard scroll.contentInsets.top != top || scroll.contentInsets.bottom != bottom else { return }
        let wasAtTop = clip.bounds.minY <= -scroll.contentInsets.top + 1
        scroll.contentInsets = NSEdgeInsets(top: top, left: 0, bottom: bottom, right: 0)
        scroll.scrollerInsets = NSEdgeInsets(top: -8, left: 0, bottom: -8, right: 0)
        guard wasAtTop else { return }
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: -top))
        scroll.reflectScrolledClipView(clip)
    }

    // MARK: Showing

    /// - Parameter section: where the author is, when the list is shown for the first time.
    func show(_ contents: Contents, workingIn section: SectionID? = nil) {
        loadViewIfNeeded()
        // The field being typed in stays where it is.
        if naming != nil { return waitingContents = contents }
        shownContents = contents
        var zones = filter.map { contents.only($0.id) } ?? contents.zones
        nothing.isHidden = filter == nil || !zones.isEmpty
        nothing.stringValue = "Nothing has the label “\(filter?.name.string ?? "")”."
        // Something can always be set aside, also when nothing is yet. It comes last, so no row moves.
        if dragging?.aside != nil || areWordsOver, !zones.contains(where: { $0.id == .zone(.unplaced) }) { zones.append(.emptyUnplaced) }
        isQuiet = true
        defer { isQuiet = false }
        if rows.isEmpty, filter == nil, working == nil {
            working = section
            rows = zones.map { Row($0) }
            outline.reloadData()
            arrange(rows, isAnimated: false, mayClose: true)
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            Motion.settle(context, 0.28)
            outline.beginUpdates()
            change(nil, to: zones, animates ? [.effectFade, .slideDown] : [])
            outline.endUpdates()
        }
    }

    /// Lists only what has a label, or everything again.
    func show(_ contents: Contents, only label: SceneLabel?) {
        let old = filter
        filter = label
        show(contents)
        footer.showFilter(label, isAnimated: animates)
        guard old?.id != label?.id else { return }
        closedInFilter = []
        isQuiet = true
        arrange(rows, isAnimated: animates, mayClose: true)
        isQuiet = false
    }

    /// Whether the author may want a row of its own for this.
    func isListed(_ id: ContentsItem.ID) -> Bool { find(rows, id) != nil }

    /// The same contents again, when what is listed beside them is another matter now.
    func showAgain() { if let shownContents { show(shownContents) } }

    /// Turns one list of rows into another, touching only what differs, so nothing jumps and folding stays.
    private func change(_ parent: Row?, to items: [ContentsItem], _ effect: NSTableView.AnimationOptions) {
        var list = parent?.children ?? rows
        func store() { if let parent { parent.children = list } else { rows = list } }
        for change in items.map(\.id).difference(from: list.map(\.item.id)) {
            switch change {
            case .remove(let index, _, _):
                list.remove(at: index)
                store()
                outline.removeItems(at: IndexSet(integer: index), inParent: parent, withAnimation: effect)
            case .insert(let index, let id, _):
                guard let item = items.first(where: { $0.id == id }) else { continue }
                list.insert(Row(item, parent: parent), at: index)
                store()
                outline.insertItems(at: IndexSet(integer: index), inParent: parent, withAnimation: effect)
                arrange([list[index]], isAnimated: false, mayClose: true)
            }
        }
        for (row, item) in zip(list, items) where row.item != item {
            let hadChildren = !row.children.isEmpty
            change(row, to: item.children, effect)
            row.item = item
            outline.reloadItem(row)
            if !hadChildren, !row.children.isEmpty { arrange([row], isAnimated: false, mayClose: true) }
        }
    }

    // MARK: Opening and closing rows

    /// Someone is pointing at the list, or going through it with the keyboard.
    private var isInUse: Bool { naming != nil || dragging != nil || pointedRow != nil || view.window?.firstResponder === outline }

    /// The row under the pointer, or -1 below the last one. Nil if the pointer is elsewhere.
    private var pointedRow: Int? {
        guard let window = view.window, window.isVisible else { return nil }
        let point = window.mouseLocationOutsideOfEventStream
        guard view.bounds.contains(view.convert(point, from: nil)) else { return nil }
        return outline.row(at: outline.convert(point, from: nil))
    }

    /// Opens and closes rows as `Folding` says.
    private func arrange(_ rows: [Row], isAnimated: Bool, mayClose: Bool) {
        for row in rows where !row.children.isEmpty {
            let isOpen = filter == nil ? folding.isOpen(row.item, workingIn: working) : !closedInFilter.contains(row.item.id)
            if isOpen != outline.isItemExpanded(row), isOpen || mayClose {
                told[row.item.id] = isOpen
                let list = isAnimated ? outline.animator() : outline
                if isOpen { list.expandItem(row) } else { list.collapseItem(row) }
            }
            if isOpen { arrange(row.children, isAnimated: isAnimated, mayClose: mayClose) }
        }
    }

    /// Shows the scenes of the section the author went to. While the list is in use nothing in it closes, and
    /// what opens above the pointer moves the list along, so the row being pointed at stays where it is.
    private func follow(_ section: SectionID) {
        guard section != working else { return }
        working = section
        let wasQuiet = isQuiet
        isQuiet = true
        defer { isQuiet = wasQuiet }
        let pointed = pointedRow.flatMap { $0 >= 0 ? outline.item(atRow: $0) as? Row : nil }
        guard let pointed else { return arrange(rows, isAnimated: animates, mayClose: !isInUse) }
        let before = outline.rect(ofRow: outline.row(forItem: pointed)).minY
        let opens = find(rows, .section(section)).map { outline.row(forItem: $0) } ?? -1
        let isAbove = opens >= 0 && opens < outline.row(forItem: pointed)
        arrange(rows, isAnimated: animates && !isAbove, mayClose: false)
        guard isAbove else { return }
        outline.layoutSubtreeIfNeeded()
        let moved = outline.rect(ofRow: outline.row(forItem: pointed)).minY - before
        let clip = scroll.contentView
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: clip.bounds.minY + moved))
        scroll.reflectScrolledClipView(clip)
    }

    /// Closes what is no longer worked on, once nobody is pointing at the list.
    func tidy() {
        guard !isInUse, !rows.isEmpty else { return }
        isQuiet = true
        arrange(rows, isAnimated: animates, mayClose: true)
        isQuiet = false
    }

    var animates: Bool {
        view.window?.isVisible == true && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    func find(_ rows: [Row], _ id: ContentsItem.ID) -> Row? {
        for row in rows {
            if row.item.id == id { return row }
            if let found = find(row.children, id) { return found }
        }
        return nil
    }

    /// The author is at none of the rows, because something else stands in the page's place.
    var isElsewhere = false { didSet { if isElsewhere != oldValue { markAgain() } } }

    private func markAgain() { if isElsewhere || outline.selectedRow < 0, let marked { mark(marked.section, scene: marked.scene) } }

    /// Marks where the author is. A chapter stays marked as a whole until a scene in it was chosen.
    /// - Parameter isChoice: the scene itself is meant, not only the chapter it is in.
    func mark(_ section: SectionID, scene: SceneID?, isChoice: Bool = false) {
        marked = (section, scene)
        if naming != nil { return }
        follow(section)
        // Someone who goes through the list with the keyboard has to see where they are in it.
        if isElsewhere, view.window?.firstResponder !== outline {
            isQuiet = true
            outline.deselectAll(nil)
            isQuiet = false
            return
        }
        var target = find(rows, .section(section))
        var isScene = isChoice
        if let selected = outline.item(atRow: outline.selectedRow) as? Row, case .scene(_, in: section) = selected.item.id {
            isScene = true
        }
        if isScene, let scene, let row = find(rows, .scene(scene, in: section)) { target = row }
        // Inside something folded, the row that can be seen stands for it.
        while let row = target, outline.row(forItem: row) < 0 { target = row.parent }
        let index = target.map { outline.row(forItem: $0) } ?? -1
        if index < 0, filter != nil {
            // Where the author is has another label. No other row may stand for it.
            isQuiet = true
            outline.deselectAll(nil)
            isQuiet = false
        }
        guard index >= 0, index != outline.selectedRow else { return }
        isQuiet = true
        outline.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        isQuiet = false
        outline.scrollRowToVisible(index)
    }

    /// Brings a row into sight that just came, or whatever it is folded into.
    func reveal(_ id: ContentsItem.ID) {
        var row = find(rows, id)
        while let inner = row, outline.row(forItem: inner) < 0 { row = inner.parent }
        if let row { outline.scrollRowToVisible(outline.row(forItem: row)) }
    }

    /// Keeps the marked row in sight, for example while it moves.
    func showMarked() { if outline.selectedRow >= 0 { outline.scrollRowToVisible(outline.selectedRow) } }

    @objc private func clicked() {
        #if DEBUG
        Rehearsal.note("clicked row \(outline.clickedRow), selected \(outline.selectedRow)")
        #endif
        guard let row = outline.item(atRow: outline.clickedRow) as? Row, canOpen(row) else { return }
        onOpen(row.item.id, true)
    }

    /// Hands the arrow keys to the list.
    func focus() {
        view.window?.makeFirstResponder(outline)
        markAgain()
    }

    private func canOpen(_ row: Row) -> Bool { row.item.id.section != nil }
}

extension SidebarController: NSOutlineViewDataSource, NSOutlineViewDelegate {
    private func children(_ item: Any?) -> [Row] { (item as? Row)?.children ?? (item == nil ? rows : []) }

    func outlineView(_ view: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int { children(item).count }
    func outlineView(_ view: NSOutlineView, child index: Int, ofItem item: Any?) -> Any { children(item)[index] }
    func outlineView(_ view: NSOutlineView, isItemExpandable item: Any) -> Bool { !children(item).isEmpty }

    func outlineView(_ view: NSOutlineView, isGroupItem item: Any) -> Bool {
        if case .zone = (item as? Row)?.item.id { true } else { false }
    }

    func outlineView(_ view: NSOutlineView, shouldSelectItem item: Any) -> Bool { (item as? Row).map(canOpen) ?? false }
    func outlineView(_ view: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? { SidebarRowView() }

    func outlineView(_ view: NSOutlineView, viewFor column: NSTableColumn?, item: Any) -> NSView? {
        guard let row = item as? Row else { return nil }
        let isHeading = if case .zone = row.item.id { true } else { false }
        let kind = NSUserInterfaceItemIdentifier(isHeading ? "Heading" : "Cell")
        let cell = view.makeView(withIdentifier: kind, owner: nil) as? SidebarCell ?? SidebarCell(kind, isHeading: isHeading)
        cell.show(row.item)
        let id = row.item.id
        cell.moves = { [weak self] in self?.spokenMoves(id) ?? [] }
        return cell
    }

    func outlineView(_ view: NSOutlineView, typeSelectStringFor column: NSTableColumn?, item: Any) -> String? {
        (item as? Row)?.item.title
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        guard !isQuiet, let row = outline.item(atRow: outline.selectedRow) as? Row else { return }
        #if DEBUG
        Rehearsal.note("selected row \(outline.selectedRow) by event \(NSApp.currentEvent?.type.rawValue ?? 0)")
        #endif
        // A click arrives through the action as well, which then moves on to the text.
        if NSApp.currentEvent?.type == .leftMouseDown || NSApp.currentEvent?.type == .leftMouseUp { return }
        onOpen(row.item.id, false)
    }

    func outlineViewItemDidExpand(_ notification: Notification) { changed(notification, isOpen: true) }
    func outlineViewItemDidCollapse(_ notification: Notification) { changed(notification, isOpen: false) }

    private func changed(_ notification: Notification, isOpen: Bool) {
        guard let row = notification.userInfo?["NSObject"] as? Row, told[row.item.id] != isOpen else { return }
        told[row.item.id] = isOpen
        // A chapter that opens because something is held over it was not opened by the author.
        if dragging != nil { return }
        if filter != nil {
            if isOpen { closedInFilter.remove(row.item.id) } else { closedInFilter.insert(row.item.id) }
            if isOpen { arrange(row.children, isAnimated: false, mayClose: true) }
            return
        }
        folding.choose(row.item.id, isOpen: isOpen)
        onFold(folding)
        // What is inside could not be arranged while it was closed.
        if isOpen { arrange(row.children, isAnimated: false, mayClose: true) }
    }
}

/// Holds the list. The room above its first row and below its last, behind the toolbar and the line of words, is no part of
/// the list for AppKit. For whoever drags a row there it is, so what is dragged over it goes to the list.
final class SidebarScrollView: MarginScroll {
    private var list: SidebarOutline? { documentView as? SidebarOutline }

    // Only what a list answers. It has no `draggingEnded`, and calling that would end the app.
    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { list?.draggingEntered(sender) ?? [] }
    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation { list?.draggingUpdated(sender) ?? [] }
    override func draggingExited(_ sender: (any NSDraggingInfo)?) { list?.draggingExited(sender) }
    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool { list?.prepareForDragOperation(sender) ?? false }
    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool { list?.performDragOperation(sender) ?? false }
    override func concludeDragOperation(_ sender: (any NSDraggingInfo)?) { list?.concludeDragOperation(sender) }
}

final class SidebarOutline: NSOutlineView {
    var onLeave: () -> Void = {}
    /// Option and Return: the chosen row goes on the second page.
    var onLeaveBeside: () -> Void = {}
    /// Whether Option and a click on this row open it on the second page.
    var canOpenBeside: (Int) -> Bool = { _ in false }
    var onOpenBeside: (Int) -> Void = { _ in }
    var onDelete: () -> Void = {}
    /// The keyboard went elsewhere.
    var onRest: () -> Void = {}

    /// Something dragged came to the list, or the list moved under it.
    var onDragIn: (any NSDraggingInfo) -> Void = { _ in }
    /// What is dragged left the list, or was let go.
    var onDragOut: () -> Void = {}

    /// Where the list was scrolled to when AppKit last asked what a drop would mean.
    private var placeAsked: NSPoint?
    /// When something dragged was last heard of.
    private var lastHeard: TimeInterval = 0

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        placeAsked = enclosingScrollView?.contentView.bounds.origin
        lastHeard = ProcessInfo.processInfo.systemUptime
        onDragIn(sender)
        return super.draggingEntered(sender)
    }

    /// AppKit asks again only when the pointer moves. Held still near an edge, it is the list that moves, and other
    /// rows come under the pointer.
    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        scrollPastTheEdge(sender)
        if enclosingScrollView?.contentView.bounds.origin != placeAsked { return draggingEntered(sender) }
        return super.draggingUpdated(sender)
    }

    /// AppKit scrolls a list near the edge of the part that is free, and stops where something lies over it: the toolbar
    /// at the top, the line of words at the bottom. The list goes on behind both, so there it goes on scrolling. AppKit
    /// keeps telling about something held still, so this needs no clock of its own.
    private func scrollPastTheEdge(_ sender: any NSDraggingInfo) {
        let now = ProcessInfo.processInfo.systemUptime, passed = min(now - lastHeard, 0.1)
        lastHeard = now
        guard let scroll = enclosingScrollView else { return }
        let clip = scroll.contentView, pointer = clip.convert(sender.draggingLocation, from: nil).y, seen = clip.bounds
        let direction: CGFloat = if pointer < seen.minY + scroll.contentInsets.top { -1 }
            else if pointer > seen.maxY - scroll.contentInsets.bottom { 1 } else { 0 }
        guard direction != 0 else { return }
        let there = clip.constrainBoundsRect(seen.offsetBy(dx: 0, dy: direction * Self.speedAtTheEdge * passed)).origin
        guard there != seen.origin else { return }
        clip.scroll(to: there)
        scroll.reflectScrolledClipView(clip)
    }

    /// Points in a second, as fast as AppKit scrolls right at the edge, so that nothing changes in passing it.
    private static let speedAtTheEdge: CGFloat = 640

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        super.draggingExited(sender)
        onDragOut()
    }

    /// Always leaves room for the arrows. AppKit decides that only when the whole list is loaded, so the first scene
    /// of a book would get no indent, and its chapter an arrow on top of the title.
    override func frameOfCell(atColumn column: Int, row: Int) -> NSRect {
        var frame = super.frameOfCell(atColumn: column, row: row)
        let level = level(forRow: row)
        guard level > 0 else { return frame }
        // The mark of a label stands in front of the title, in room no title uses.
        let start = start(ofLevel: level) - LabelMark.room
        frame.size.width += frame.minX - start
        frame.origin.x = start
        return frame
    }

    /// Where titles begin. AppKit has them at 25 once a list was loaded with arrows, at every sidebar size. A little
    /// further in, there is room for the mark of a label beside the arrow.
    func start(ofLevel level: Int) -> CGFloat { 33 + CGFloat(max(0, level - 1)) * indentationPerLevel }

    /// With Option, a click is about the second page. The list keeps out of it: nothing is chosen in it, and the keyboard
    /// stays where the author writes.
    override func mouseDown(with event: NSEvent) {
        guard let index = rowToOpenBeside(event) else { return super.mouseDown(with: event) }
        if event.clickCount == 1 { onOpenBeside(index) }
    }

    /// AppKit gives the keyboard to what was clicked before it tells of the click. In `mouseDown` it is too late to say no.
    override var acceptsFirstResponder: Bool {
        if let event = NSApp.currentEvent, rowToOpenBeside(event) != nil { return false }
        return super.acceptsFirstResponder
    }

    private func rowToOpenBeside(_ event: NSEvent) -> Int? {
        guard event.type == .leftMouseDown, event.window === window,
              event.modifierFlags.intersection([.command, .control, .option, .shift]) == .option else { return nil }
        let index = row(at: convert(event.locationInWindow, from: nil))
        return index >= 0 && canOpenBeside(index) ? index : nil
    }

    override func resignFirstResponder() -> Bool {
        let isResigning = super.resignFirstResponder()
        if isResigning { onRest() }
        return isResigning
    }

    override func keyDown(with event: NSEvent) {
        switch event.charactersIgnoringModifiers {
        case "\r" where event.modifierFlags.contains(.option), "\u{3}" where event.modifierFlags.contains(.option): onLeaveBeside()
        case "\r", "\t", "\u{1B}", "\u{3}": onLeave()
        case "\u{7F}", "\u{F728}": onDelete()
        default: super.keyDown(with: event)
        }
    }
}

/// One line: the mark of its label, the title, and a quiet hollow mark for a scene that is planned but not written.
final class SidebarCell: NSTableCellView {
    private let label = SidebarLabel(labelWithString: "")
    private let mark = NSImageView()
    private let labelMark = LabelMark()
    /// Where the title begins.
    private let start: CGFloat
    private var item: ContentsItem?
    private var field: NamingField?
    /// What VoiceOver offers for this row.
    var moves: () -> [NSAccessibilityCustomAction] {
        get { label.moves }
        set { label.moves = newValue }
    }

    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? { label.accessibilityCustomActions() }

    init(_ id: NSUserInterfaceItemIdentifier, isHeading: Bool) {
        start = isHeading ? 0 : LabelMark.room
        super.init(frame: .zero)
        identifier = id
        label.lineBreakMode = .byTruncatingTail
        label.cell?.truncatesLastVisibleLine = true
        label.allowsExpansionToolTips = true
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        mark.image = NSImage(systemSymbolName: "circle.dotted", accessibilityDescription: nil)
        mark.symbolConfiguration = .init(textStyle: .caption1)
        mark.setContentHuggingPriority(.required, for: .horizontal)
        let row = NSStackView(views: [label, mark])
        row.spacing = 4
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        addSubview(labelMark)
        // AppKit isn't told which view is the title (`textField`). It gives the title of a chosen row colours of its own
        // choosing, and gives back old ones later, so the words could end up on a background they can't be read on.
        NSLayoutConstraint.activate([
            labelMark.leadingAnchor.constraint(equalTo: leadingAnchor), labelMark.widthAnchor.constraint(equalToConstant: LabelMark.room),
            labelMark.topAnchor.constraint(equalTo: topAnchor), labelMark.bottomAnchor.constraint(equalTo: bottomAnchor),
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: start),
            row.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            row.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(_ item: ContentsItem) {
        self.item = item
        label.stringValue = item.title
        mark.isHidden = !item.isUnwritten
        mark.toolTip = "Not written yet"
        labelMark.label = item.label
        var spoken = [item.nameBeside, item.title].compactMap(\.self).joined(separator: ", ")
        if item.isUnwritten { spoken += ", not written yet" }
        if let label = item.label { spoken += ", label \(label.name.string)" }
        label.setAccessibilityLabel(spoken)
        dress()
    }

    // MARK: Naming

    /// - Parameter delegate: hears when the author is done.
    func beginNaming(_ delegate: any NSTextFieldDelegate) {
        guard let item, field == nil, let row = superview else { return }
        let field = NamingField(font: label.font)
        field.stringValue = item.hasOwnTitle ? item.title : ""
        field.placeholderString = item.title
        field.setAccessibilityLabel(item.titleFieldName)
        field.delegate = delegate
        self.field = field
        addSubview(field)
        // As high and as wide as the row, with room for the focus ring around it.
        let end = row.bounds.width - SidebarRowView.inset - NamingField.ring - frame.maxX
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: start - NamingField.inset),
            field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: end),
            field.centerYAnchor.constraint(equalTo: centerYAnchor),
            field.heightAnchor.constraint(equalToConstant: row.bounds.height - NamingField.ring * 2),
        ])
        label.isHidden = true
        mark.isHidden = true
        labelMark.isHidden = true
        arrow?.alphaValue = 0
        layoutSubtreeIfNeeded()
        window?.makeFirstResponder(field)
        field.currentEditor()?.selectAll(nil)
    }

    /// Beside a chapter, where the box begins.
    private var arrow: NSView? { superview?.subviews.first { $0.identifier == NSOutlineView.disclosureButtonIdentifier } }

    /// Makes it a line of the list again.
    /// - Parameter isGivenUp: the author pressed Escape, so the field is still being typed in.
    /// - Returns: what was typed.
    func endNaming(isGivenUp: Bool) -> String {
        guard let field else { return "" }
        let title = field.stringValue.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        self.field = nil
        field.delegate = nil
        if isGivenUp { field.abortEditing() }
        field.isHidden = true
        // It is still giving up the keyboard.
        DispatchQueue.main.async { field.removeFromSuperview() }
        label.isHidden = false
        labelMark.isHidden = labelMark.label == nil
        arrow?.alphaValue = 1
        if let item { show(item) }
        return title
    }

    /// Whether the row is chosen, and has the keyboard. The row says so.
    var place = RowLook.Place.list { didSet { if place != oldValue { dress() } } }
    /// The size of sidebars from System Settings.
    override var rowSizeStyle: NSTableView.RowSizeStyle { didSet { if rowSizeStyle != oldValue { dress() } } }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        dress()
    }

    private var words: RowLook.Words {
        switch item?.id {
        case .zone: .heading
        case .scene: .scene
        default: .title
        }
    }

    private var font: NSFont {
        if words == .heading {
            return .systemFont(ofSize: NSFont.preferredFont(forTextStyle: .subheadline).pointSize, weight: .semibold)
        }
        let size: CGFloat = switch rowSizeStyle {
        case .small: 11
        case .large: 15
        default: 13
        }
        return .systemFont(ofSize: size, weight: place == .list ? .regular : .semibold)
    }

    private func dress() {
        guard item != nil else { return }
        let look = RowLook(words, place, in: effectiveAppearance)
        label.textColor = look.words
        if label.font != font { label.font = font }
        mark.contentTintColor = look.sign
        labelMark.background = look.background
    }

    /// The arrow of a chapter reaches into the room for the mark.
    override func hitTest(_ point: NSPoint) -> NSView? {
        if start > 0, labelMark.label == nil, field == nil, convert(point, from: superview).x < start { return nil }
        return super.hitTest(point)
    }
}

/// The title of a row. For VoiceOver this is the row, so what can be done with it is found here.
private final class SidebarLabel: NSTextField {
    var moves: () -> [NSAccessibilityCustomAction] = { [] }
    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? { moves() }
}

/// Where a title is typed. Its letters stand exactly where the title stood.
private final class NamingField: NSTextField {
    /// The room the focus ring takes on each side.
    static let ring: CGFloat = 3
    /// From the edge of the box to where the title began.
    static let inset: CGFloat = 6

    override class var cellClass: AnyClass? { get { NamingCell.self } set {} }

    init(font: NSFont?) {
        super.init(frame: .zero)
        self.font = font
        isBordered = false
        drawsBackground = false
        isEditable = true
        isSelectable = true
        textColor = .textColor
        focusRingType = .default
        cell?.isScrollable = true
        cell?.usesSingleLineMode = true
        translatesAutoresizingMaskIntoConstraints = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }
}

private final class NamingCell: NSTextFieldCell {
    private func box(_ frame: NSRect) -> NSBezierPath {
        // Concentric with the row's own corners.
        let radius = SidebarRowView.radius - NamingField.ring
        return NSBezierPath(roundedRect: frame, xRadius: radius, yRadius: radius)
    }

    /// One line in the middle, as in the row.
    private func line(_ frame: NSRect) -> NSRect {
        let height = min(frame.height, super.cellSize(forBounds: frame).height)
        return NSRect(
            x: frame.minX + NamingField.inset, y: frame.minY + (frame.height - height) / 2,
            width: max(0, frame.width - NamingField.inset * 2), height: height
        )
    }

    override func draw(withFrame frame: NSRect, in view: NSView) {
        NSColor.textBackgroundColor.setFill()
        box(frame).fill()
        super.draw(withFrame: line(frame), in: view)
    }

    override func edit(withFrame frame: NSRect, in view: NSView, editor: NSText, delegate: Any?, event: NSEvent?) {
        super.edit(withFrame: line(frame), in: view, editor: editor, delegate: delegate, event: event)
    }

    override func select(withFrame frame: NSRect, in view: NSView, editor: NSText, delegate: Any?, start: Int, length: Int) {
        super.select(withFrame: line(frame), in: view, editor: editor, delegate: delegate, start: start, length: length)
    }

    override func resetCursorRect(_ frame: NSRect, in view: NSView) { view.addCursorRect(frame, cursor: .iBeam) }
    override func focusRingMaskBounds(forFrame frame: NSRect, in view: NSView) -> NSRect { frame }
    override func drawFocusRingMask(withFrame frame: NSRect, in view: NSView) { box(frame).fill() }
}

/// Shows where the author is. AppKit draws the selection of a source list itself and in grey, so this row has a
/// view of its own for it, behind the text.
final class SidebarRowView: NSTableRowView {
    /// How far the selection stays away from the sides, and how round it is.
    static let inset: CGFloat = 10, radius: CGFloat = 8

    private let selection = SelectionView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        selection.isHidden = true
        addSubview(selection)
        setFrameSize(frame.size)
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        selection.frame = NSRect(x: Self.inset, y: 0, width: max(0, size.width - Self.inset * 2), height: size.height)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var selectionHighlightStyle: NSTableView.SelectionHighlightStyle { get { .none } set {} }
    override var isSelected: Bool { didSet { update() } }
    override var isEmphasized: Bool { didSet { update() } }
    private var place: RowLook.Place { !isSelected ? .list : isEmphasized ? .chosenWithKeyboard : .chosen }
    /// Decides the colour of the arrow beside a chapter. On lavender it stays dark, because white can't be seen there.
    override var interiorBackgroundStyle: NSView.BackgroundStyle {
        RowLook(.title, place, in: effectiveAppearance).isStrong ? .emphasized : .normal
    }

    override func didAddSubview(_ view: NSView) {
        super.didAddSubview(view)
        update()
    }

    private func update() {
        selection.isHidden = !isSelected
        selection.place = place
        dressArrow(place)
        for case let cell as SidebarCell in subviews { cell.place = place }
    }
}

/// What a chosen row stands on, here and in the other lists of the app.
final class SelectionView: NSView {
    var place = RowLook.Place.list { didSet { if place != oldValue { needsDisplay = true } } }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        let isHighContrast = effectiveAppearance.isHighContrast
        layer?.backgroundColor = RowLook(.title, place, in: effectiveAppearance).background.cgColor
        layer?.cornerRadius = SidebarRowView.radius
        layer?.cornerCurve = .continuous
        layer?.borderWidth = isHighContrast ? 1 : 0
        layer?.borderColor = NSColor.labelColor.cgColor
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { false }
}

private final class TintView: NSView {
    /// The pointer left the sidebar.
    var onExit: () -> Void = {}
    private var tracking: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        onExit()
    }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = RowLook.tint.cgColor }
}
