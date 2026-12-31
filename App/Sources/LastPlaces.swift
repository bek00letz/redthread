import AppKit
import ProjectEditor
import ProjectSession

/// "Where was I?": the last scenes the author worked on, with their own last sentences and their own notes.
///
/// It is made when it is asked for, and stays as it is while they look around. Otherwise the rows would change places
/// under the pointer.
final class LastPlacesPage: NSViewController {
    /// - Parameter isDone: they want to write there, and not only look.
    var onGo: (LastPlace, _ isDone: Bool) -> Void = { _, _ in }
    var onBack: () -> Void = {}

    /// The size of the letters on the page. The author's sentences are smaller here, and grow along with it.
    var textSize = PageLook.usualSize { didSet { if textSize != oldValue, isViewLoaded { show(places) } } }

    private var places: [LastPlace] = []
    private var isMarking = false
    private let back = NSButton(title: "In my head", target: nil, action: nil)
    private let heading = PanelHeading("Where was I?")
    private let table = KeyTable()
    private let scroll = NSScrollView()
    private let nothing = NSTextField(wrappingLabelWithString: "Nothing here yet. The scenes you work on will show up here.")

    override func loadView() {
        back.target = self
        back.action = #selector(goBack)
        back.image = NSImage(systemSymbolName: "chevron.backward", accessibilityDescription: nil)
        back.imagePosition = .imageLeading
        back.imageHugsTitle = true
        back.isBordered = false
        back.font = .preferredFont(forTextStyle: .callout)
        back.contentTintColor = RowLook.quiet
        back.setAccessibilityLabel("Back to In my head")
        back.toolTip = "Back to In my head  esc"

        let column = NSTableColumn(identifier: .init("Place"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.style = .fullWidth
        table.intercellSpacing = .zero
        table.rowHeight = 120
        table.usesAutomaticRowHeights = true
        table.backgroundColor = .clear
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(click)
        table.onReturn = { [weak self] in self?.go(isDone: true) }
        table.onEscape = { [weak self] in self?.onBack() }
        table.setAccessibilityLabel("Where was I?")
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets.bottom = 12
        nothing.font = .preferredFont(forTextStyle: .callout)
        nothing.textColor = RowLook.quiet
        nothing.isSelectable = false

        view = NSView()
        for part in [back, heading, scroll, nothing] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(part)
        }
        let margin = PanelHeading.margin
        NSLayoutConstraint.activate([
            back.topAnchor.constraint(equalTo: view.topAnchor, constant: 6),
            back.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: margin - 2),
            back.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -margin),
            back.heightAnchor.constraint(equalToConstant: 28),
            heading.topAnchor.constraint(equalTo: back.bottomAnchor, constant: 4),
            heading.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: margin),
            heading.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -margin),
            scroll.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            nothing.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 8),
            nothing.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: margin),
            nothing.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -margin),
        ])
    }

    func show(_ new: [LastPlace]) {
        loadViewIfNeeded()
        places = new
        nothing.isHidden = !new.isEmpty
        scroll.isHidden = new.isEmpty
        isMarking = true
        table.reloadData()
        // Marked, so that Return goes there. Nothing on the page moves before the author says so.
        if !new.isEmpty { table.selectRowIndexes([0], byExtendingSelection: false) }
        isMarking = false
        table.scroll(.zero)
    }

    /// Takes away what is no longer in the book.
    func keep(_ isThere: (LastPlace) -> Bool) {
        let gone = IndexSet(places.indices.filter { !isThere(places[$0]) })
        guard !gone.isEmpty else { return }
        places = places.enumerated().filter { !gone.contains($0.offset) }.map(\.element)
        isMarking = true
        table.removeRows(at: gone, withAnimation: Motion.isReduced ? [] : .effectFade)
        isMarking = false
        nothing.isHidden = !places.isEmpty
        scroll.isHidden = places.isEmpty
    }

    func focus() { view.window?.makeFirstResponder(places.isEmpty ? back : table) }

    private func go(isDone: Bool) {
        if places.indices.contains(table.selectedRow) { onGo(places[table.selectedRow], isDone) }
    }

    @objc private func click() { if table.clickedRow >= 0 { go(isDone: true) } }
    @objc private func goBack() { onBack() }
    override func cancelOperation(_ sender: Any?) { onBack() }
}

extension LastPlacesPage: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int { places.count }
    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { ListRowView(air: 1) }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let cell = LastPlaceCell(textSize)
        cell.show(places[row]) { [weak self] in
            guard let self, let row = places.firstIndex(of: $0) else { return false }
            onGo(places[row], true)
            return true
        }
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        // A click is looked at when the button is let go. The arrow keys only look around.
        if !isMarking, NSApp.currentEvent?.type == .keyDown { go(isDone: false) }
    }

    func tableView(_ tableView: NSTableView, typeSelectStringFor column: NSTableColumn?, row: Int) -> String? { places[row].name.title }
}

/// A list that Return opens and Escape leaves.
private final class KeyTable: NSTableView {
    var onReturn: () -> Void = {}, onEscape: () -> Void = {}

    override func keyDown(with event: NSEvent) {
        switch event.specialKey {
        case .carriageReturn, .enter, .newline: onReturn()
        default: super.keyDown(with: event)
        }
    }

    override func cancelOperation(_ sender: Any?) { onEscape() }
}

private final class LastPlaceCell: NSTableCellView, ListCell {
    private let name = NSTextField(wrappingLabelWithString: ""), chapter = NSTextField(wrappingLabelWithString: "")
    private let words = NSTextField(wrappingLabelWithString: ""), note = NSTextField(wrappingLabelWithString: "")
    private var place = RowLook.Place.list { didSet { if place != oldValue { dress() } } }
    private var press: () -> Bool = { false }

    init(_ textSize: CGFloat) {
        super.init(frame: .zero)
        name.font = .preferredFont(forTextStyle: .headline)
        chapter.font = .preferredFont(forTextStyle: .subheadline)
        words.font = PageLook.font(max(14, (textSize * 0.82).rounded()))
        note.font = .systemFont(ofSize: max(12, (textSize * 0.72).rounded()))
        let stack = NSStackView(views: [name, chapter, words, note])
        // The list itself leaves some room beside its rows.
        let margin = PanelHeading.margin - 6
        for (label, lines) in [(name, 2), (chapter, 2), (words, 0), (note, 4)] {
            label.isSelectable = false
            label.maximumNumberOfLines = lines
            label.cell?.truncatesLastVisibleLine = true
            label.setContentCompressionResistancePriority(.init(1), for: .horizontal)
            label.setContentHuggingPriority(.init(1), for: .horizontal)
        }
        stack.orientation = .vertical
        stack.alignment = .width
        stack.spacing = 2
        stack.setCustomSpacing(6, after: name)
        stack.setCustomSpacing(6, after: chapter)
        stack.setCustomSpacing(8, after: words)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 10), stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: margin),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -margin),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(_ last: LastPlace, _ press: @escaping (LastPlace) -> Bool) {
        self.press = { press(last) }
        name.stringValue = last.name.title
        chapter.stringValue = last.name.chapter ?? ""
        words.stringValue = last.words
        // There is little room, and none for empty lines.
        note.stringValue = last.note.split(separator: "\n").joined(separator: "\n")
        for label in [name, chapter, words, note] { label.isHidden = label.stringValue.isEmpty }
        if !chapter.isHidden { (name.superview as? NSStackView)?.setCustomSpacing(1, after: name) }
        note.toolTip = last.note
        setAccessibilityLabel([last.name.title, last.name.chapter, last.words].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "))
        setAccessibilityValue(last.note.isEmpty ? nil : "In my head: \(last.note)")
        dress()
    }

    override func accessibilityPerformPress() -> Bool { press() }
    func dress(_ place: RowLook.Place, isInHand: Bool) { self.place = place }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        dress()
    }

    private func dress() {
        let strong = RowLook(.title, place, in: effectiveAppearance).words, quiet = RowLook(.scene, place, in: effectiveAppearance).words
        for label in [name, words] { label.textColor = strong }
        for label in [chapter, note] { label.textColor = quiet }
    }
}
