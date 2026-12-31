import AppKit
import ProjectEditor
import ProjectModel
import WordOpening

/// The text where a chapter or scene begins, paragraph by paragraph. The room above each one is where something new
/// can begin, so the buttons for that are there, and nothing moves when they appear.
final class LookOverText: NSViewController {
    var onScene: (BlockID) -> Void = { _ in }
    var onChapter: (BlockID) -> Void = { _ in }

    private var lines: [Arrangement.Line] = []
    private var chapterName = "chapter"
    private let table = LookOverTable()
    private let scroll = NSScrollView()

    override func loadView() {
        let column = NSTableColumn(identifier: .init("Paragraph"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.style = .plain
        table.usesAutomaticRowHeights = true
        table.rowHeight = 60
        table.intercellSpacing = .zero
        table.backgroundColor = .textBackgroundColor
        table.dataSource = self
        table.delegate = self
        table.onReturn = { [weak self] in
            guard let self, let line = chosen, line.canBeginScene else { return NSSound.beep() }
            onScene(line.id)
        }
        table.setAccessibilityLabel("Text")
        table.setAccessibilityIdentifier("LookOverText")
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.backgroundColor = .textBackgroundColor
        scroll.contentInsets.bottom = 24
        view = scroll
    }

    /// - Parameter keepsPlace: the same text, a little changed, so it stays where it was scrolled to.
    func show(_ new: [Arrangement.Line], chapterName: String, keepsPlace: Bool) {
        loadViewIfNeeded()
        guard new != lines else { return }
        let old = lines, chosen = self.chosen?.id
        lines = new
        self.chapterName = chapterName
        table.reloadData()
        if keepsPlace, let index = new.firstIndex(where: { $0.id == chosen }) {
            table.selectRowIndexes([index], byExtendingSelection: false)
            table.scrollRowToVisible(index)
        } else if new.map(\.id) != old.map(\.id), !new.isEmpty {
            scroll.contentView.scroll(to: .zero)
            scroll.reflectScrolledClipView(scroll.contentView)
        }
    }

    var chosen: Arrangement.Line? { lines.indices.contains(table.selectedRow) ? lines[table.selectedRow] : nil }

}

extension LookOverText: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int { lines.count }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let id = NSUserInterfaceItemIdentifier("LookOverParagraph")
        let cell = tableView.makeView(withIdentifier: id, owner: nil) as? LookOverParagraph ?? LookOverParagraph()
        cell.identifier = id
        let line = lines[row]
        // The first line that isn't only there to show what stands before.
        let isStart = !line.isBefore && row > 0 && lines[row - 1].isBefore
        // It may have been a chosen row before.
        cell.dress(.list, isInHand: false)
        cell.show(line, isStart: isStart, chapterName: chapterName)
        cell.onScene = { [weak self] in self?.onScene(line.id) }
        cell.onChapter = { [weak self] in self?.onChapter(line.id) }
        return cell
    }

    /// What stands before is only there to be read, so it doesn't answer to the pointer.
    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { lines[row].isBefore ? nil : ListRowView(air: 0) }
    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { !lines[row].isBefore }
}

private final class LookOverTable: NSTableView {
    var onReturn: () -> Void = {}

    override func keyDown(with event: NSEvent) {
        switch event.specialKey {
        case .carriageReturn, .enter, .newline: onReturn()
        default: super.keyDown(with: event)
        }
    }
}

/// One paragraph, with the room above it.
final class LookOverParagraph: NSTableCellView, ListCell {
    var onScene: () -> Void = {}
    var onChapter: () -> Void = {}
    private var isInHand = false { didSet { if isInHand != oldValue { showButtons() } } }
    private var place = RowLook.Place.list { didSet { if place != oldValue { dress() } } }
    private var isMarked = false

    private let words = NSTextField(wrappingLabelWithString: ""), caption = NSTextField(labelWithString: "")
    private let scene = FooterButton(), chapter = FooterButton(), room = NSStackView()
    private lazy var roomStart = room.leadingAnchor.constraint(equalTo: words.leadingAnchor)
    private var line: Arrangement.Line?, newChapter = ""

    init() {
        super.init(frame: .zero)
        textField = words
        words.isSelectable = false
        words.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        caption.font = SidebarFooter.font
        caption.lineBreakMode = .byTruncatingTail
        caption.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        for (button, action) in [(scene, #selector(beginScene)), (chapter, #selector(beginChapter))] {
            button.target = self
            button.action = action
        }
        scene.setAccessibilityIdentifier("NewSceneHere")
        chapter.setAccessibilityIdentifier("NewChapterHere")
        for view in [caption, scene, chapter] { room.addArrangedSubview(view) }
        room.spacing = 4
        room.alignment = .centerY
        for view in [words, room] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        let trailing = words.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -24)
        // A table lays its cells out before they have a width.
        trailing.priority = .defaultHigh
        NSLayoutConstraint.activate([
            room.topAnchor.constraint(equalTo: topAnchor, constant: 2), room.heightAnchor.constraint(equalToConstant: 24),
            roomStart, room.trailingAnchor.constraint(lessThanOrEqualTo: words.trailingAnchor),
            words.topAnchor.constraint(equalTo: room.bottomAnchor, constant: 2),
            words.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 24), trailing,
            words.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
            words.widthAnchor.constraint(lessThanOrEqualToConstant: PageLook(size: PageLook.sizes[1]).columnWidth),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(_ line: Arrangement.Line, isStart: Bool, chapterName: String) {
        self.line = line
        words.font = PageLook.font(PageLook.sizes[1], weight: line.isHeading ? .semibold : .regular)
        words.stringValue = line.text.isEmpty ? "Nothing is written here yet" : line.text
        let says = [line.scene, line.hint?.sentence].compactMap { $0 }
        caption.stringValue = says.isEmpty && isStart ? "It begins here" : says.joined(separator: " · ")
        isMarked = line.scene != nil || isStart && says.isEmpty
        newChapter = "New \(chapterName) here"
        dress()
        words.setAccessibilityLabel([line.isBefore ? "Before it" : nil, caption.stringValue, words.stringValue]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "))
        showButtons()
    }

    func dress(_ place: RowLook.Place, isInHand: Bool) {
        self.place = place
        self.isInHand = isInHand
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        dress()
    }

    /// On the page the words look like those of the page. On a chosen row they take the colour that belongs to it.
    private func dress() {
        guard let line else { return }
        let chosen = place == .list ? nil : RowLook(.title, place, in: effectiveAppearance).words
        words.textColor = chosen ?? (line.isBefore || line.text.isEmpty ? RowLook.quiet : PageColor.text)
        caption.textColor = chosen ?? (isMarked ? PageColor.line : RowLook.quiet)
        scene.show("New scene here", color: chosen ?? .labelColor)
        chapter.show(newChapter, color: chosen ?? .labelColor)
    }

    /// They fade, and keep their place while they can't be seen.
    private func showButtons() {
        guard let line else { return }
        let isShown = isInHand || line.hint != nil
        scene.isHidden = !line.canBeginScene
        chapter.isHidden = !line.canBeginChapter
        caption.isHidden = caption.stringValue.isEmpty
        // Whatever comes first, its letters stand above those of the text.
        roomStart.constant = caption.isHidden ? -FooterButton.padding : 0
        for button in [scene, chapter] { button.isEnabled = isShown }
        NSAnimationContext.runAnimationGroup { context in
            Motion.settle(context, Motion.isReduced || window?.isVisible != true ? 0 : 0.2)
            for button in [scene, chapter] { button.animator().alphaValue = isShown ? 1 : 0 }
        }
    }

    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        guard let line else { return nil }
        var actions: [NSAccessibilityCustomAction] = []
        if line.canBeginScene {
            actions.append(NSAccessibilityCustomAction(name: "New scene here") { [weak self] in
                MainActor.assumeIsolated { self?.onScene() }
                return true
            })
        }
        if line.canBeginChapter {
            actions.append(NSAccessibilityCustomAction(name: chapter.attributedTitle.string) { [weak self] in
                MainActor.assumeIsolated { self?.onChapter() }
                return true
            })
        }
        return actions
    }

    @objc private func beginScene() { onScene() }
    @objc private func beginChapter() { onChapter() }
}
