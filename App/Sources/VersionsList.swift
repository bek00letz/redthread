import AppKit
import ProjectEditor
import ProjectModel
import ProjectSession

/// "Now" and the versions below it, newest first.
final class VersionsList: NSViewController {
    var onChoose: (VersionsController.Row) -> Void = { _ in }
    var onSave: () -> Void = {}

    private var versions: [SavedVersion] = []
    private var isMarking = false
    private let table = NSTableView()
    private let scroll = NSScrollView()
    private let note = NSTextField(wrappingLabelWithString: "")
    private let save = NSButton(title: "Save a version…", target: nil, action: nil)

    override func loadView() {
        let column = NSTableColumn(identifier: .init("Version"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.style = .fullWidth
        table.intercellSpacing = .zero
        table.rowHeight = 44
        table.usesAutomaticRowHeights = true
        table.backgroundColor = .textBackgroundColor
        table.allowsEmptySelection = false
        table.dataSource = self
        table.delegate = self
        table.setAccessibilityLabel("Versions")
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        // The first row begins level with the menu of chapters.
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets.top = 10
        scroll.backgroundColor = .textBackgroundColor
        note.font = .preferredFont(forTextStyle: .callout)
        note.textColor = RowLook.quiet
        note.isSelectable = false
        note.isHidden = true
        save.target = self
        save.action = #selector(saveVersion)
        let foot = NSStackView(views: [note, save])
        foot.orientation = .vertical
        foot.alignment = .leading
        foot.spacing = 12
        foot.setHuggingPriority(.init(1), for: .horizontal)
        foot.edgeInsets = NSEdgeInsets(top: 12, left: 16, bottom: 16, right: 16)
        // Words that wrap would take the right margin too.
        note.widthAnchor.constraint(equalTo: foot.widthAnchor, constant: -32).isActive = true
        let stack = NSStackView(views: [scroll, foot])
        stack.orientation = .vertical
        stack.alignment = .width
        stack.spacing = 0
        view = stack
        view.clipsToBounds = true
        table.reloadData()
    }

    private var isFilled = false

    func show(_ new: [SavedVersion], unreadable: Int) {
        loadViewIfNeeded()
        let old = versions.map(\.id)
        versions = new
        if new.isEmpty {
            note.stringValue = "No versions yet. Save one before a big change, and you can always look back at it here."
        } else {
            note.stringValue = unreadable == 1 ? "One more version is damaged and can’t be shown."
                : "\(unreadable) more versions are damaged and can’t be shown."
        }
        note.isHidden = !new.isEmpty && unreadable == 0
        isMarking = true
        // The first time there is nothing to move from. AppKit would also leave rows below a long name too high.
        let motion = isFilled ? Self.motion : []
        isFilled = true
        table.beginUpdates()
        // Row 0 is "Now".
        for change in new.map(\.id).difference(from: old) {
            switch change {
            case .remove(let index, _, _): table.removeRows(at: [index + 1], withAnimation: motion)
            case .insert(let index, _, _): table.insertRows(at: [index + 1], withAnimation: motion)
            }
        }
        table.endUpdates()
        isMarking = false
    }

    private static var motion: NSTableView.AnimationOptions {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? [] : [.effectFade]
    }

    /// Why there is no list.
    func show(_ trouble: Explanation) {
        loadViewIfNeeded()
        note.stringValue = "\(trouble.title). \(trouble.advice)"
        note.isHidden = false
    }

    func mark(_ row: VersionsController.Row) {
        loadViewIfNeeded()
        let index = switch row {
        case .now: 0
        case .version(let id): (versions.firstIndex { $0.id == id } ?? -1) + 1
        }
        guard table.selectedRow != index else { return }
        isMarking = true
        table.selectRowIndexes([index], byExtendingSelection: false)
        table.scrollRowToVisible(index)
        isMarking = false
    }

    func focus() { view.window?.makeFirstResponder(table) }

    @objc private func saveVersion() { onSave() }
}

extension VersionsList: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int { versions.count + 1 }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { ListRowView(air: 1) }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let id = NSUserInterfaceItemIdentifier("Version")
        let cell = tableView.makeView(withIdentifier: id, owner: nil) as? VersionCell ?? VersionCell(id)
        if row == 0 {
            cell.show("Now", "Your project as it is")
        } else {
            cell.show(versions[row - 1].shownName, versions[row - 1].facts())
        }
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !isMarking, table.selectedRow >= 0 else { return }
        onChoose(table.selectedRow == 0 ? .now : .version(versions[table.selectedRow - 1].id))
    }

    func tableView(_ tableView: NSTableView, typeSelectStringFor column: NSTableColumn?, row: Int) -> String? {
        row == 0 ? "Now" : versions[row - 1].shownName
    }
}

private final class VersionCell: NSTableCellView, ListCell {
    private let name = NSTextField(wrappingLabelWithString: ""), facts = NSTextField(wrappingLabelWithString: "")

    init(_ id: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        identifier = id
        name.font = .preferredFont(forTextStyle: .body)
        name.maximumNumberOfLines = 2
        name.cell?.truncatesLastVisibleLine = true
        facts.font = .monospacedDigitSystemFont(ofSize: NSFont.preferredFont(forTextStyle: .subheadline).pointSize, weight: .regular)
        for label in [name, facts] {
            label.isSelectable = false
            label.setContentCompressionResistancePriority(.init(1), for: .horizontal)
            // As wide as the row, so that both lines begin at the same edge.
            label.setContentHuggingPriority(.init(1), for: .horizontal)
        }
        let stack = NSStackView(views: [name, facts])
        stack.orientation = .vertical
        stack.alignment = .width
        stack.spacing = 2
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 6), stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14), stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    private var place = RowLook.Place.list { didSet { if place != oldValue { dress() } } }

    func dress(_ place: RowLook.Place, isInHand: Bool) { self.place = place }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        dress()
    }

    func show(_ title: String, _ line: String) {
        name.stringValue = title
        name.toolTip = title
        facts.stringValue = line
        dress()
    }

    private func dress() {
        name.textColor = RowLook(.title, place, in: effectiveAppearance).words
        facts.textColor = RowLook(.scene, place, in: effectiveAppearance).words
    }
}
