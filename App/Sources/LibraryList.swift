import AppKit
import ProjectEditor
import ProjectModel
import ProjectSession
import UniformTypeIdentifiers

/// The projects this Mac knows, from top to bottom. It shows what `ProjectLibrary` says, in the words of
/// `LibraryProject.words`. What is done with a project is in `LibraryCommands`.
final class LibraryListController: NSViewController {
    let library: ProjectLibrary
    private(set) var projects: [LibraryProject] = []
    /// What is being fetched or opened.
    var opening: [LibraryProject.ID: Task<Void, Never>] = [:]
    /// The ones among them that take long enough to say so.
    var slow: Set<LibraryProject.ID> = [] { didSet { if slow != oldValue { refreshRows() } } }
    let undoer = UndoManager()

    let table = LibraryTable()
    private let scroll = MarginScroll()
    private let empty = LibraryEmptyView()
    private let trouble = NSTextField(wrappingLabelWithString: "This list can’t be kept right now. The disk may be full. Your projects are safe.")
    private lazy var troubleLine = NSStackView(views: [trouble])
    private var looking: Task<Void, Never>?
    /// The list was read, so if nothing is in it there is nothing to show.
    private var hasLooked = false
    /// Files are slow to answer. Said only after a moment, so nothing flashes.
    private var isWaiting = false { didSet { if isWaiting != oldValue { refreshRows() } } }
    private var pointedAt: LibraryProject.ID?
    #if DEBUG
    /// Shown instead of the real list, for pictures.
    var invented: [LibraryProject]?
    #endif

    init(_ library: ProjectLibrary) {
        self.library = library
        super.init(nibName: nil, bundle: nil)
        library.observe(self) { [weak self] in self?.update() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let column = NSTableColumn(identifier: .init("Project"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.style = .fullWidth
        table.backgroundColor = .textBackgroundColor
        table.usesAutomaticRowHeights = true
        table.rowHeight = 76
        table.intercellSpacing = .zero
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(openClicked)
        table.menu = NSMenu()
        table.menu?.delegate = self
        table.registerForDraggedTypes([.fileURL])
        table.setAccessibilityLabel("Projects")
        table.onKey = { [weak self] in self?.handle($0) ?? false }

        scroll.documentView = table
        scroll.standsOnPage()
        scroll.automaticallyAdjustsContentInsets = true

        trouble.font = .preferredFont(forTextStyle: .callout)
        trouble.textColor = RowLook.quiet
        trouble.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        troubleLine.edgeInsets = NSEdgeInsets(top: 12, left: 20, bottom: 12, right: 20)
        troubleLine.isHidden = true
        empty.isHidden = true
        empty.onNew = { AppDelegate.shared?.newProject(nil) }
        empty.onAdd = { [weak self] in self?.addProject(nil) }

        let stack = NSStackView(views: [scroll, troubleLine])
        stack.orientation = .vertical
        stack.alignment = .width
        stack.spacing = 0
        let back = NSView(frame: NSRect(x: 0, y: 0, width: 560, height: 640))
        for view in [stack, empty] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            back.addSubview(view)
        }
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: back.topAnchor), stack.bottomAnchor.constraint(equalTo: back.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: back.leadingAnchor), stack.trailingAnchor.constraint(equalTo: back.trailingAnchor),
            empty.centerYAnchor.constraint(equalTo: back.safeAreaLayoutGuide.centerYAnchor),
            empty.centerXAnchor.constraint(equalTo: back.centerXAnchor),
            empty.widthAnchor.constraint(lessThanOrEqualTo: back.widthAnchor, constant: -40),
        ])
        view = back
        update()
    }

    // MARK: Showing

    /// Looks at every file again. What is known shows at once.
    func refresh() {
        #if DEBUG
        if invented != nil {
            hasLooked = true
            return update()
        }
        #endif
        guard looking == nil else { return }
        let slow = Task { [weak self] in
            try await Task.sleep(for: .seconds(1))
            self?.isWaiting = true
        }
        looking = Task { [weak self, library] in
            await library.refresh()
            slow.cancel()
            guard let self else { return }
            looking = nil
            isWaiting = false
            hasLooked = true
            update()
        }
    }

    private func update() {
        guard isViewLoaded else { return }
        var new = library.projects
        #if DEBUG
        if let invented { new = invented }
        #endif
        show(new)
        empty.isHidden = !(hasLooked && new.isEmpty)
        troubleLine.isHidden = library.isKept
        if let pointedAt, projects.contains(where: { $0.id == pointedAt }) { mark(pointedAt) }
    }

    /// Changes only the rows that differ, so nothing jumps and the marked row stays marked.
    private func show(_ new: [LibraryProject]) {
        guard new != projects else { return }
        let old = projects, isFirst = old.isEmpty
        projects = new
        guard !isFirst else { return table.reloadData() }
        let chosen = selected?.id
        let effect: NSTableView.AnimationOptions = Motion.isReduced || view.window?.isVisible != true ? [] : [.effectFade, .slideUp]
        NSAnimationContext.runAnimationGroup { context in
            Motion.settle(context, 0.28)
            table.beginUpdates()
            for change in new.map(\.id).difference(from: old.map(\.id)) {
                switch change {
                case .remove(let index, _, _): table.removeRows(at: [index], withAnimation: effect)
                case .insert(let index, _, _): table.insertRows(at: [index], withAnimation: effect)
                }
            }
            table.endUpdates()
            let before = Dictionary(old.map { ($0.id, $0) }) { first, _ in first }
            let changed = IndexSet(new.indices.filter { row in before[new[row].id].map { $0 != new[row] } ?? false })
            fill(changed)
            table.noteHeightOfRows(withIndexesChanged: changed)
        }
        if let chosen, selected?.id != chosen { select(chosen) }
    }

    /// Rows on screen take their new words in place.
    private func fill(_ rows: IndexSet) {
        for row in rows {
            if let cell = table.view(atColumn: 0, row: row, makeIfNecessary: false) as? LibraryCell { fill(cell, projects[row]) }
        }
    }

    private func refreshRows() { if isViewLoaded { fill(IndexSet(projects.indices)) } }

    private func fill(_ cell: LibraryCell, _ project: LibraryProject) {
        let isOpening = slow.contains(project.id)
        let busy: String? = isOpening ? (project.state == .notDownloaded ? "Downloading…" : "Opening…")
            : isWaiting && project.state == .notCheckedYet ? "Looking for its file…" : nil
        cell.show(project, project.words(app: Product.name), busy: busy, canStop: isOpening)
    }

    func applyTextSize() {
        table.reloadData()
        table.noteHeightOfRows(withIndexesChanged: IndexSet(projects.indices))
    }

    func focus() { view.window?.makeFirstResponder(table) }

    // MARK: The marked row

    var selected: LibraryProject? { projects.indices.contains(table.selectedRow) ? projects[table.selectedRow] : nil }

    private func select(_ id: LibraryProject.ID) {
        guard let row = projects.firstIndex(where: { $0.id == id }) else { return }
        table.selectRowIndexes([row], byExtendingSelection: false)
    }

    /// Marks a project and brings it into view, now or as soon as it is in the list.
    func mark(_ id: LibraryProject.ID) {
        pointedAt = id
        guard isViewLoaded, projects.contains(where: { $0.id == id }) else { return }
        pointedAt = nil
        select(id)
        table.scrollRowToVisible(table.selectedRow)
    }

    @objc private func openClicked() {
        if projects.indices.contains(table.clickedRow) { open(projects[table.clickedRow]) }
    }

    private func handle(_ key: LibraryTable.Key) -> Bool {
        guard let selected else { return false }
        switch key {
        case .open: open(selected)
        case .takeOff: takeOff(selected)
        case .trash: moveToTrash(selected)
        }
        return true
    }
}

extension LibraryListController: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int { projects.count }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let id = NSUserInterfaceItemIdentifier("Project"), project = projects[row]
        let cell = tableView.makeView(withIdentifier: id, owner: nil) as? LibraryCell ?? LibraryCell(id)
        fill(cell, project)
        cell.onHelp = { [weak self] in self?.withProject(project.id) { $0.help($1) } }
        cell.onStop = { [weak self] in self?.opening[project.id]?.cancel() }
        cell.makeMenu = { [weak self] in self?.items(for: project.id) ?? [] }
        cell.spokenActions = { [weak self] in self?.spokenActions(project.id) ?? [] }
        return cell
    }

    /// A row outlives the state it was made for, so what is done with it is done with what the list says now.
    func withProject(_ id: LibraryProject.ID, _ body: (LibraryListController, LibraryProject) -> Void) {
        if let project = projects.first(where: { $0.id == id }) { body(self, project) }
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { ListRowView(air: 3) }

    func tableView(_ tableView: NSTableView, typeSelectStringFor column: NSTableColumn?, row: Int) -> String? { projects[row].shownTitle }

    // MARK: Files dragged in from the Finder

    private func files(_ info: any NSDraggingInfo) -> [URL] {
        let found = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return found.filter { OpenableFiles.isProject($0) || OpenableFiles.isText($0) }
    }

    func tableView(
        _ tableView: NSTableView, validateDrop info: any NSDraggingInfo, proposedRow row: Int, proposedDropOperation: NSTableView.DropOperation
    ) -> NSDragOperation {
        if files(info).isEmpty { return [] }
        // The list has its own order, so the whole of it is the target.
        tableView.setDropRow(-1, dropOperation: .on)
        return .link
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: any NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        let files = files(info)
        add(files)
        return !files.isEmpty
    }
}

/// The list, which also understands Return and Delete.
final class LibraryTable: NSTableView {
    enum Key { case open, takeOff, trash }
    var onKey: (Key) -> Bool = { _ in false }

    /// A right click where there is no row opens nothing.
    override func menu(for event: NSEvent) -> NSMenu? { super.menu(for: event)?.unlessEmpty }

    override func keyDown(with event: NSEvent) {
        let isCommand = event.modifierFlags.contains(.command)
        let key: Key? = switch event.charactersIgnoringModifiers {
        case "\r", "\u{3}": .open
        case "\u{7F}", "\u{F728}": isCommand ? .trash : .takeOff
        default: nil
        }
        if let key, onKey(key) { return }
        super.keyDown(with: event)
    }

    /// Command and Delete arrive here first.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let isTrash = event.charactersIgnoringModifiers == "\u{7F}"
            && event.modifierFlags.intersection([.command, .control, .option, .shift]) == .command
        if isTrash, window?.firstResponder === self { return onKey(.trash) }
        return super.performKeyEquivalent(with: event)
    }
}

/// Said once the list was read and nothing is in it.
final class LibraryEmptyView: NSStackView {
    var onNew: () -> Void = {}
    var onAdd: () -> Void = {}

    init() {
        super.init(frame: .zero)
        orientation = .vertical
        spacing = 8
        let icon = NSImageView()
        icon.image = NSImage(systemSymbolName: "books.vertical", accessibilityDescription: nil)
        icon.symbolConfiguration = .init(pointSize: 40, weight: .light)
        icon.contentTintColor = .tertiaryLabelColor
        icon.isSpoken = false
        let title = NSTextField(labelWithString: "No projects yet")
        title.font = .preferredFont(forTextStyle: .title2)
        let text = NSTextField(wrappingLabelWithString: "What you write shows up here, and so does every project you open.")
        text.font = .preferredFont(forTextStyle: .body)
        text.textColor = RowLook.quiet
        text.alignment = .center
        text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let new = NSButton(title: "New project", target: self, action: #selector(startNew))
        let add = NSButton(title: "Add a project…", target: self, action: #selector(addOne))
        for button in [new, add] { button.controlSize = .large }
        let buttons = NSStackView(views: [add, new])
        buttons.spacing = 12
        for view in [icon, title, text, buttons] as [NSView] { addArrangedSubview(view) }
        setCustomSpacing(16, after: icon)
        setCustomSpacing(20, after: text)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    @objc private func startNew() { onNew() }
    @objc private func addOne() { onAdd() }
}
