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

        /// How folding is remembered.
        var key: String {
            switch item.id {
            case .zone(let zone): zone.rawValue
            case .section(let id): id.description
            case .scene(let id, _): id.description
            }
        }
    }

    /// A row was chosen, with a click or by moving there with the keyboard.
    var onOpen: (ContentsItem.ID, _ isClick: Bool) -> Void = { _, _ in }
    var onFold: (Set<String>) -> Void = { _ in }
    /// Return, Tab or Escape: back to the text.
    var onLeave: () -> Void = {}

    private var rows: [Row] = []
    private var folded: Set<String>
    private let outline = SidebarOutline()
    private var isQuiet = false

    init(folded: Set<String>) {
        self.folded = folded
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
        outline.setAccessibilityLabel("Contents")

        let scroll = NSScrollView()
        scroll.documentView = outline
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        let back = TintView()
        back.frame = NSRect(x: 0, y: 0, width: 240, height: 700)
        scroll.frame = back.bounds
        scroll.autoresizingMask = [.width, .height]
        back.addSubview(scroll)
        view = back
    }

    // MARK: Showing

    func show(_ contents: Contents, isAnimated: Bool) {
        loadViewIfNeeded()
        isQuiet = true
        defer { isQuiet = false }
        if rows.isEmpty {
            rows = contents.zones.map { Row($0) }
            outline.reloadData()
            unfold(rows)
            return
        }
        let animates = isAnimated && view.window != nil && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        outline.beginUpdates()
        change(nil, to: contents.zones, animates ? [.effectFade, .slideDown] : [])
        outline.endUpdates()
    }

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
                unfold([list[index]])
            }
        }
        for (row, item) in zip(list, items) where row.item != item {
            let hadChildren = !row.children.isEmpty
            change(row, to: item.children, effect)
            row.item = item
            outline.reloadItem(row)
            if !hadChildren, !row.children.isEmpty { unfold([row]) }
        }
    }

    private func unfold(_ rows: [Row]) {
        for row in rows where !row.children.isEmpty {
            if !folded.contains(row.key) { outline.expandItem(row) }
            unfold(row.children)
        }
    }

    /// Marks where the author is. A chapter stays marked as a whole until a scene in it was chosen.
    func mark(_ section: SectionID, scene: SceneID?) {
        func find(_ rows: [Row], _ id: ContentsItem.ID) -> Row? {
            for row in rows {
                if row.item.id == id { return row }
                if let found = find(row.children, id) { return found }
            }
            return nil
        }
        var target = find(rows, .section(section))
        if let selected = outline.item(atRow: outline.selectedRow) as? Row,
           case .scene(_, in: section) = selected.item.id, let scene,
           let row = find(rows, .scene(scene, in: section)) { target = row }
        // Inside something folded, the row that can be seen stands for it.
        while let row = target, outline.row(forItem: row) < 0 { target = row.parent }
        let index = target.map { outline.row(forItem: $0) } ?? -1
        guard index >= 0, index != outline.selectedRow else { return }
        isQuiet = true
        outline.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        isQuiet = false
        outline.scrollRowToVisible(index)
    }

    @objc private func clicked() {
        guard let row = outline.item(atRow: outline.clickedRow) as? Row, canOpen(row) else { return }
        onOpen(row.item.id, true)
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
        let id = NSUserInterfaceItemIdentifier("Cell")
        let cell = view.makeView(withIdentifier: id, owner: nil) as? SidebarCell ?? SidebarCell(id)
        cell.show(row.item)
        return cell
    }

    func outlineView(_ view: NSOutlineView, typeSelectStringFor column: NSTableColumn?, item: Any) -> String? {
        (item as? Row)?.item.title
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        guard !isQuiet, let row = outline.item(atRow: outline.selectedRow) as? Row else { return }
        // A click arrives through the action as well, which then moves on to the text.
        if NSApp.currentEvent?.type == .leftMouseDown || NSApp.currentEvent?.type == .leftMouseUp { return }
        onOpen(row.item.id, false)
    }

    func outlineViewItemDidExpand(_ notification: Notification) { fold(notification, false) }
    func outlineViewItemDidCollapse(_ notification: Notification) { fold(notification, true) }

    private func fold(_ notification: Notification, _ isFolded: Bool) {
        guard !isQuiet, let row = notification.userInfo?["NSObject"] as? Row else { return }
        if isFolded { folded.insert(row.key) } else { folded.remove(row.key) }
        onFold(folded)
    }
}

private final class SidebarOutline: NSOutlineView {
    var onLeave: () -> Void = {}

    override func keyDown(with event: NSEvent) {
        switch event.charactersIgnoringModifiers {
        case "\r", "\t", "\u{1B}", "\u{3}": onLeave()
        default: super.keyDown(with: event)
        }
    }
}

/// One line: the title, and a quiet hollow mark for a scene that is planned but not written.
private final class SidebarCell: NSTableCellView {
    private let label = NSTextField(labelWithString: "")
    private let mark = NSImageView()
    private var item: ContentsItem?

    init(_ id: NSUserInterfaceItemIdentifier) {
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
        textField = label
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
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
        var spoken = item.hasOwnTitle ? "\(item.name), \(item.title)" : item.title
        if case .scene = item.id, !item.hasOwnTitle { spoken = "\(item.name), \(item.title)" }
        if item.isUnwritten { spoken += ", not written yet" }
        label.setAccessibilityLabel(spoken)
        dress()
    }

    override var backgroundStyle: NSView.BackgroundStyle { didSet { dress() } }

    private func dress() {
        guard let item else { return }
        if case .zone = item.id { return }
        let isOnAccent = backgroundStyle == .emphasized
        let isScene = if case .scene = item.id { true } else { false }
        if isOnAccent {
            // White never goes on lavender.
            label.textColor = SidebarRowView.usesOwnAccent(effectiveAppearance) ? SidebarRowView.onAccent : .alternateSelectedControlTextColor
        } else {
            label.textColor = isScene && !effectiveAppearance.isHighContrast ? .secondaryLabelColor : .labelColor
        }
        mark.contentTintColor = isOnAccent ? label.textColor : .secondaryLabelColor
    }
}

private final class SidebarRowView: NSTableRowView {
    static let accent = NSColor(srgbRed: 0xCD / 255, green: 0xC2 / 255, blue: 0xF2 / 255, alpha: 1)
    static let onAccent = NSColor(srgbRed: 0x33 / 255, green: 0x26 / 255, blue: 0x5F / 255, alpha: 1)

    static func usesOwnAccent(_ appearance: NSAppearance) -> Bool { PageColor.chosenAccent(in: appearance) == nil }

    override func drawSelection(in dirtyRect: NSRect) {
        guard Self.usesOwnAccent(effectiveAppearance) else { return super.drawSelection(in: dirtyRect) }
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 10, dy: 0), xRadius: 8, yRadius: 8)
        // While the author writes, the row only says where they are, so it steps back.
        Self.accent.withAlphaComponent(isEmphasized ? 1 : effectiveAppearance.isDark ? 0.24 : 0.5).setFill()
        shape.fill()
        if effectiveAppearance.isHighContrast {
            NSColor.labelColor.setStroke()
            shape.lineWidth = 1
            shape.stroke()
        }
    }
}

private final class TintView: NSView {
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = NSColor(named: "SidebarTint")?.cgColor }
}
