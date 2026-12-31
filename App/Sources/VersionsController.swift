import AppKit
import ProjectEditor
import ProjectFile
import ProjectModel
import ProjectSession

/// Looking back: an older version on the page with what changed since marked in it, and the versions beside it.
///
/// It stands in the window in place of the writing, which stays as it was behind it. The page is the ordinary one,
/// with a session that only looks. Bringing back goes through the real session, so it is one undo like any other.
final class VersionsController: NSViewController {
    /// A row of the list.
    enum Row: Hashable {
        case now
        case version(VersionID)
    }

    let session: ProjectSession
    private let start: WritingPlace?
    private let looking: ProjectSession
    private var editor: SectionEditor?
    private(set) var versions: [SavedVersion] = []
    private(set) var chosen = Row.now
    /// The version on the page. Nil while that is what is there now.
    private var compared: ComparedVersion?
    private var marked: MarkedSection?
    private var section: SectionID?
    /// Chapters where the author turned the marks on or off. Elsewhere they are on, unless little of the old text is left.
    private var wantsMarks: [SectionID: Bool] = [:]
    private var names: Contents
    private var work: Task<Void, Never>?
    private(set) var isBusy = false
    /// What is being brought back. Escape takes it back until then.
    private var changing: Task<Void, Never>?

    var onLeave: (SectionID?) -> Void = { _ in }

    private let host = PageHost()
    let list = VersionsList()
    private let versionMenu = NSPopUpButton()
    private let chapterMenu = NSPopUpButton()
    private let earlier = NSButton(), later = NSButton()
    private let showsMarks = NSButton(checkboxWithTitle: "Show changes", target: nil, action: nil)
    private let bringBack = NSButton(title: "Bring back this chapter", target: nil, action: nil)
    private let status = NSTextField(wrappingLabelWithString: "")
    private let busySign = NSProgressIndicator()
    private let controls = NSStackView(), top = NSStackView()
    private var listWidth: NSLayoutConstraint?
    private var isNarrow = false

    init(_ session: ProjectSession, at place: WritingPlace?) {
        self.session = session
        start = place
        names = Contents(session.project)
        looking = ProjectSession(lookingAt: session.project, folders: session.folders, besides: session)
        section = place.flatMap { SectionID($0.section) }
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    // MARK: Building

    override func loadView() {
        for (button, symbol, name) in [(earlier, "chevron.up", "Change before"), (later, "chevron.down", "Next change")] {
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: name)
            button.imagePosition = .imageOnly
            button.bezelStyle = .push
            button.toolTip = name
            button.target = self
        }
        earlier.action = #selector(showEarlier)
        later.action = #selector(showLater)
        versionMenu.target = self
        versionMenu.action = #selector(pickVersion)
        versionMenu.setAccessibilityLabel("Version")
        chapterMenu.target = self
        chapterMenu.action = #selector(pickChapter)
        chapterMenu.setAccessibilityLabel("Chapter")
        for menu in [versionMenu, chapterMenu] {
            menu.autoenablesItems = false
            menu.lineBreakMode = .byTruncatingTail
            menu.setContentCompressionResistancePriority(.init(1), for: .horizontal)
            menu.setContentHuggingPriority(.init(1), for: .horizontal)
        }
        showsMarks.target = self
        showsMarks.action = #selector(toggleMarks)
        bringBack.target = self
        bringBack.action = #selector(bringBackChapter)
        status.font = .preferredFont(forTextStyle: .callout)
        status.textColor = RowLook.quiet
        status.isSelectable = false
        status.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        status.setContentHuggingPriority(.init(1), for: .horizontal)
        busySign.style = .spinning
        busySign.controlSize = .small
        busySign.isHidden = true

        let chapterLine = NSStackView(views: [chapterMenu, earlier, later])
        chapterLine.setHuggingPriority(.init(1), for: .horizontal)
        let space = NSView()
        space.setContentHuggingPriority(.init(1), for: .horizontal)
        for view in [showsMarks, space, bringBack] { controls.addArrangedSubview(view) }
        controls.spacing = 12
        for view in [chapterLine, controls] { top.addArrangedSubview(view) }
        top.spacing = 12
        let statusLine = NSStackView(views: [status, busySign])
        let header = NSStackView(views: [versionMenu, top, statusLine])
        header.orientation = .vertical
        header.alignment = .width
        header.spacing = 8
        header.edgeInsets = NSEdgeInsets(top: 12, left: 20, bottom: 12, right: 20)
        let line = NSBox(), side = NSBox()
        line.boxType = .separator
        side.boxType = .separator

        list.onChoose = { [weak self] in self?.choose($0) }
        list.onSave = { [weak self] in self?.save() }
        addChild(host)
        addChild(list)
        let back = VersionsBackView(frame: NSRect(x: 0, y: 0, width: 1080, height: 760))
        back.onCancel = { [weak self] in
            self?.changing?.cancel()
            self?.leave(nil)
        }
        for view in [header, line, host.view, side, list.view] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            back.addSubview(view)
        }
        let listWidth = list.view.widthAnchor.constraint(equalToConstant: 260)
        self.listWidth = listWidth
        let safe = back.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: safe.topAnchor), header.leadingAnchor.constraint(equalTo: back.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: side.leadingAnchor),
            line.topAnchor.constraint(equalTo: header.bottomAnchor), line.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            line.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: line.bottomAnchor), host.view.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: header.trailingAnchor), host.view.bottomAnchor.constraint(equalTo: back.bottomAnchor),
            side.topAnchor.constraint(equalTo: safe.topAnchor), side.bottomAnchor.constraint(equalTo: back.bottomAnchor),
            side.trailingAnchor.constraint(equalTo: list.view.leadingAnchor), side.widthAnchor.constraint(equalToConstant: 1),
            list.view.topAnchor.constraint(equalTo: safe.topAnchor), list.view.bottomAnchor.constraint(equalTo: back.bottomAnchor),
            list.view.trailingAnchor.constraint(equalTo: back.trailingAnchor), listWidth,
        ])
        view = back
        versionMenu.isHidden = true
        fitWidth()
        showNow()
        refreshList(choosingNewest: true)
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        fitWidth()
    }

    /// The list needs room beside a comfortable page. Without it, a menu above the page takes its place.
    private func fitWidth() {
        let look = PageLook(size: AppDelegate.shared?.textSize ?? PageLook.usualSize), width = view.bounds.width
        let isNarrow = width < look.comfortableWidth + 260
        top.orientation = (isNarrow ? width : width - 260) < 620 ? .vertical : .horizontal
        top.alignment = top.orientation == .vertical ? .width : .centerY
        guard isNarrow != self.isNarrow else { return }
        self.isNarrow = isNarrow
        list.view.isHidden = isNarrow
        listWidth?.constant = isNarrow ? 0 : 260
        versionMenu.isHidden = !isNarrow
    }

    func applyTextSize() {
        if let size = AppDelegate.shared?.textSize { editor?.textSize = size }
        fitWidth()
    }

    func focus() { if isNarrow { view.window?.makeFirstResponder(versionMenu) } else { list.focus() } }

    // MARK: The list

    func refreshList(choosingNewest: Bool = false) {
        Task {
            do throws(VersionFailure) {
                let found = try await session.versions()
                versions = found.versions
                list.show(versions, unreadable: found.unreadable)
                fillVersionMenu()
                if choosingNewest, chosen == .now, let newest = versions.first { choose(.version(newest.id)) }
            } catch {
                list.show(error.words(.looking, app: Product.name))
            }
        }
    }

    private func fillVersionMenu() {
        versionMenu.removeAllItems()
        for row in [Row.now] + versions.map({ .version($0.id) }) {
            let item = NSMenuItem(title: "Now", action: nil, keyEquivalent: "")
            if let version = version(row) {
                item.title = version.shownName
                item.subtitle = version.facts()
            }
            item.representedObject = row
            versionMenu.menu?.addItem(item)
            if row == chosen { versionMenu.select(item) }
        }
    }

    private func version(_ row: Row) -> SavedVersion? {
        guard case .version(let id) = row else { return nil }
        return versions.first { $0.id == id }
    }

    @objc private func pickVersion() { if let row = versionMenu.selectedItem?.representedObject as? Row { choose(row) } }

    func choose(_ row: Row) {
        guard row != chosen || (compared == nil && row != .now) else { return }
        chosen = row
        list.mark(row)
        fillVersionMenu()
        guard let version = version(row) else { return showNow() }
        run { [self] in
            do {
                let compared = try await session.compare(with: version.version)
                guard chosen == row, !Task.isCancelled else { return }
                await show(compared)
            } catch {
                guard chosen == row, !Task.isCancelled else { return }
                explain(VersionFailure(error).words(.looking, app: Product.name))
                chosen = .now
                list.mark(.now)
                fillVersionMenu()
                showNow()
            }
        }
    }

    // MARK: The page

    private func showNow() {
        work?.cancel()
        compared = nil
        marked = nil
        names = Contents(session.project)
        if section.flatMap({ session.project.sections[$0] }) == nil {
            section = session.project.outline.all.first { session.project.sections[$0] != nil }
        }
        showSection()
    }

    private func show(_ compared: ComparedVersion) async {
        var section = self.section
        if section.flatMap(compared.chapter) == nil { section = compared.chapters.first { $0.canBeBroughtBack }?.id ?? compared.chapters.first?.id }
        let marked: MarkedSection? = if let section { await compared.marked(section) } else { nil }
        guard !Task.isCancelled else { return }
        // Everything is worked out by now, so the page changes once.
        self.compared = compared
        self.section = section
        self.marked = marked
        names = Contents(compared.contents.project)
        showSection()
    }

    private func showSection() {
        // A chapter that was written since is only in the project as it is now.
        let project = isOnlyNow ? session.project : compared?.contents.project ?? session.project
        if !looking.isLooking(at: project) {
            editor?.show(nil)
            looking.look(at: project)
        }
        if let section, looking.project.sections[section] != nil {
            if editor == nil { makeEditor(section) }
            editor?.show(section)
            editor?.show(isMarking ? marked : nil)
        } else {
            editor = nil
            host.show(nil)
        }
        refreshHeader()
    }

    private func makeEditor(_ section: SectionID) {
        let editor = SectionEditor(
            session: looking, section: section, clipboard: Clipboard(type: Product.clipboardType),
            textSize: AppDelegate.shared?.textSize ?? PageLook.usualSize
        )
        editor.nameOfSection = { [weak self] id in
            guard let self else { return "" }
            let name = names.name(of: id)
            return name.isEmpty ? compared?.chapter(id)?.name ?? "" : name
        }
        self.editor = editor
        host.show(editor)
        view.layoutSubtreeIfNeeded()
        editor.show(section, at: start)
    }

    /// A chapter that is only there now has no older text, so without marks there would be nothing to show.
    private var isOnlyNow: Bool { section.map { id in compared.map { $0.contents.project.sections[id] == nil } ?? false } ?? false }

    private var isMarking: Bool {
        guard let marked, let section, compared != nil else { return false }
        if isOnlyNow { return true }
        return wantsMarks[section] ?? !(marked.isMostlyRewritten || compared?.now.sections[section] == nil)
    }

    private func refreshHeader() {
        chapterMenu.removeAllItems()
        if let compared {
            for chapter in compared.chapters { addChapter(chapter.id, chapter.name, chapter.changes) }
        } else {
            for id in session.project.outline.all where session.project.sections[id] != nil {
                addChapter(id, SectionNames.full(names.name(of: id), id, in: session.project), nil)
            }
        }
        let chapter = section.flatMap { compared?.chapter($0) }
        let hasMarks = marked?.hasMarks == true
        showsMarks.isHidden = compared == nil
        showsMarks.isEnabled = hasMarks && !isOnlyNow
        showsMarks.state = isMarking && hasMarks ? .on : .off
        bringBack.isHidden = compared == nil
        bringBack.isEnabled = chapter?.canBeBroughtBack == true && session.isEditable && !isBusy
        for button in [earlier, later] {
            button.isHidden = compared == nil
            button.isEnabled = isMarking && hasMarks
        }
        status.stringValue = words(for: chapter)
        view.window?.toolbar?.validateVisibleItems()
    }

    private func addChapter(_ id: SectionID, _ name: String, _ changes: String?) {
        let item = NSMenuItem(title: name, action: nil, keyEquivalent: "")
        item.subtitle = changes
        if let label = names.item(.section(id))?.label {
            item.image = LabelMark.image(label.color)
            // Colour is never the only sign.
            item.toolTip = label.name.string
            item.setAccessibilityLabel([name, changes, "label \(label.name.string)"].compactMap { $0 }.joined(separator: ", "))
        }
        item.representedObject = id
        chapterMenu.menu?.addItem(item)
        if id == section { chapterMenu.select(item) }
    }

    private func words(for chapter: ComparedVersion.Chapter?) -> String {
        guard let compared else {
            return versions.isEmpty ? "This is your project as it is now." : "This is your project as it is now. Choose a version to look back."
        }
        guard let chapter else { return "There is no chapter in this version." }
        var words: [String] = []
        if compared.contents.project.sections[chapter.id] == nil, compared.now.sections[chapter.id] == nil {
            words.append("This chapter can’t be read.")
        } else if isOnlyNow {
            words.append(compared.contents.damaged.contains(chapter.id)
                ? "This chapter can’t be read in this version. This is how it is now."
                : "This chapter was written since. It isn’t in this version.")
        } else if compared.now.sections[chapter.id] == nil {
            words.append("This chapter isn’t in the project any more. This is how it was.")
        } else if marked?.isMostlyRewritten == true {
            words.append(isMarking ? "This chapter was mostly rewritten." : "This chapter was mostly rewritten. This is how it was.")
        } else if let changes = chapter.changes {
            words.append("\(changes).")
        } else {
            words.append("Nothing changed in this chapter since.")
        }
        if let project = compared.difference.projectWords { words.append(project) }
        return words.joined(separator: " ")
    }

    // MARK: Moving around

    @objc private func pickChapter() {
        guard let id = chapterMenu.selectedItem?.representedObject as? SectionID, id != section else { return }
        guard let compared else {
            section = id
            return showSection()
        }
        run { [self] in
            let marked = await compared.marked(id)
            guard !Task.isCancelled else { return }
            section = id
            self.marked = marked
            showSection()
        }
    }

    @objc private func toggleMarks() {
        guard let section else { return }
        wantsMarks[section] = showsMarks.state == .on
        showSection()
    }

    @objc private func showEarlier() { if editor?.showChange(after: false) != true { NSSound.beep() } }
    @objc private func showLater() { if editor?.showChange(after: true) != true { NSSound.beep() } }

    /// Only the last thing asked for counts. The sign comes after a moment, so nothing flashes.
    private func run(_ body: @escaping () async -> Void) {
        work?.cancel()
        let sign = Task { [weak self] in
            try await Task.sleep(for: .milliseconds(700))
            self?.setBusySign(true)
        }
        work = Task { [weak self] in
            await body()
            sign.cancel()
            self?.setBusySign(false)
        }
    }

    private func setBusySign(_ isShown: Bool) {
        busySign.isHidden = !isShown
        if isShown { busySign.startAnimation(nil) } else { busySign.stopAnimation(nil) }
    }

    // MARK: Bringing back

    @objc private func bringBackChapter() {
        guard let compared, let section, let chapter = compared.chapter(section), chapter.canBeBroughtBack else { return }
        change(.bringingBack(chapter.name), done: "\(Quoted.name(chapter.name)) is back.") { [session] in
            try await session.restore(
                section, from: compared.contents, undoName: "Bring back chapter", keeping: "Before bringing back \(chapter.name)"
            )
        }
    }

    var canBringBackEverything: Bool { compared?.contents.isWhole == true && compared?.difference.isEmpty == false && session.isEditable && !isBusy }

    @objc func bringBackEverything(_ sender: Any?) {
        guard let compared, let name = version(chosen)?.shownName else { return }
        change(.bringingBack(nil), done: "The whole project is back as it was.") { [session] in
            try await session.restore(compared.contents, undoName: "Bring back version", keeping: "Before going back to \(name)")
        }
    }

    private func change(
        _ attempt: VersionFailure.Attempt, done: String, _ body: @escaping () async throws -> ProjectVersion?
    ) {
        guard !isBusy else { return }
        isBusy = true
        refreshHeader()
        changing = Task {
            do {
                let kept = try await body()
                isBusy = false
                await compareAgain()
                status.stringValue = "\(done) What was here is saved as \(Quoted.name(kept?.name.string ?? ""))."
                say(status.stringValue)
                refreshList()
            } catch {
                isBusy = false
                refreshHeader()
                let failure = VersionFailure(error)
                if failure != .cancelled { explain(failure.words(attempt, app: Product.name)) }
            }
        }
    }

    /// Something here changed, so the marks are other ones.
    private func compareAgain() async {
        guard let compared else { return showNow() }
        await show(session.compare(with: compared.contents))
    }

    @objc func undo(_ sender: Any?) { travel { session.undo() } }
    @objc func redo(_ sender: Any?) { travel { session.redo() } }

    private func travel(_ move: () -> Bool) {
        guard !isBusy, move() else { return NSSound.beep() }
        Task { await compareAgain() }
    }

    private func save() { NSApp.sendAction(#selector(ProjectWindowController.saveVersion(_:)), to: nil, from: self) }

    func leave(_ section: SectionID?) {
        work?.cancel()
        onLeave(section)
    }

    @objc func leaveVersions(_ sender: Any?) { leave(nil) }

    // MARK: Words

    private func explain(_ words: Explanation) {
        if let window = view.window { words.show(on: window) }
    }

    private func say(_ words: String) {
        NSAccessibility.post(element: view.window ?? NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: words, .priority: NSAccessibilityPriorityLevel.medium.rawValue,
        ])
    }
}

extension VersionsController: NSMenuItemValidation, NSToolbarItemValidation {
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(undo(_:)):
            item.title = UndoWords.title("Undo", session.undoName)
            return session.undoName != nil && !isBusy
        case #selector(redo(_:)):
            item.title = UndoWords.title("Redo", session.redoName)
            return session.redoName != nil && !isBusy
        case #selector(bringBackEverything(_:)): return canBringBackEverything
        default: return true
        }
    }

    func validateToolbarItem(_ item: NSToolbarItem) -> Bool {
        item.action == #selector(bringBackEverything(_:)) ? canBringBackEverything : true
    }
}

/// The colour of the page, and Escape to leave.
private final class VersionsBackView: NSView {
    var onCancel: () -> Void = {}
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = NSColor.textBackgroundColor.cgColor }
    override func cancelOperation(_ sender: Any?) { onCancel() }
}
