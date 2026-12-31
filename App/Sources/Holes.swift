import AppKit
import ProjectEditor
import ProjectModel
import ProjectSession

/// What the author left open, in the book's order, each with its chapter. A click goes there and offers it for filling,
/// the arrow keys only look.
///
/// It says nothing by itself, counts nothing and reminds of nothing. Until the first hole there is no way here, and
/// while the author writes it stays as it is.
final class HolesPage: NSViewController {
    struct Row: Hashable, Identifiable {
        let hole: OpenHole
        let chapter: String
        var id: OpenHole.ID { hole.id }
    }

    var onGo: (OpenHole, _ isDone: Bool) -> Void = { _, _ in }
    /// The brackets are ordinary ones.
    var onOrdinary: (OpenHole) -> Void = { _ in }
    var onLeave: () -> Void = {}
    /// Whether anything can be said about them. Not in a book that is only looked at.
    var isEditable = true
    var textSize = PageLook.usualSize { didSet { if textSize != oldValue { list.refill() } } }

    let list = SteadyList<Row>("Holes", height: 52)
    private let heading = PanelHeading("Holes")
    private let nothing = NSTextField(wrappingLabelWithString: "Nothing is left open.")

    override func loadView() {
        list.name = { $0.hole.words }
        list.onGo = { [weak self] row, isDone in self?.onGo(row.hole, isDone) }
        list.menuItems = { [weak self] row in self?.menu(for: row) ?? [] }
        list.cell = { [weak self] row, old in self?.cell(row, old) ?? NSView() }
        list.table.onEscape = { [weak self] in self?.onLeave() }
        list.table.setAccessibilityIdentifier("Holes")
        nothing.font = .preferredFont(forTextStyle: .callout)
        nothing.textColor = RowLook.quiet
        nothing.isSelectable = false

        view = NSView()
        nothing.translatesAutoresizingMaskIntoConstraints = false
        for part in [heading, list.scroll, nothing] as [NSView] { view.addSubview(part) }
        let margin = PanelHeading.margin
        NSLayoutConstraint.activate([
            heading.topAnchor.constraint(equalTo: view.topAnchor, constant: 12),
            heading.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: margin),
            heading.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -margin),
            list.scroll.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 8),
            list.scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor), list.scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            list.scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            nothing.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 8),
            nothing.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: margin),
            nothing.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -margin),
        ])
    }

    func show(_ rows: [Row]) {
        loadViewIfNeeded()
        list.show(rows)
        nothing.isHidden = !rows.isEmpty
        list.scroll.isHidden = rows.isEmpty
    }

    func focus() { if !list.focus() { view.window?.makeFirstResponder(list.table) } }
    override func cancelOperation(_ sender: Any?) { onLeave() }

    private func menu(for row: Row) -> [NSMenuItem] {
        isEditable ? [.doing("Not a hole") { [weak self] in self?.onOrdinary(row.hole) }] : []
    }

    private func cell(_ row: Row, _ old: NSView?) -> NSView {
        let cell = old as? WordsCell ?? list.table.makeView(withIdentifier: WordsCell.id(.quote, textSize), owner: nil) as? WordsCell ?? WordsCell(.quote, textSize)
        cell.show(row.hole.words, row.chapter, tip: row.hole.words, menu: isEditable ? { [weak self] in self?.menu(for: row) ?? [] } : nil) { [weak self] in self?.onGo(row.hole, true) }
        return cell
    }
}

extension ProjectSplitController {
    func prepareHoles() {
        inspector.holes.isEditable = session.isEditable
        inspector.holes.onLeave = { [weak self] in self?.focusText() }
        inspector.holes.onGo = { [weak self] hole, isDone in self?.go(to: hole, isDone: isDone) }
        inspector.holes.onOrdinary = { [weak self] hole in
            self?.editor?.finishTyping()
            self?.sayOrdinary(hole)
        }
    }

    /// Brings the list up to date, and the way to it. Never while the author writes.
    func updateHoles() {
        guard session.attention.allows(.onApp) else { return }
        let project = session.project, holes = project.holes
        var names: [SectionID: String] = [:]
        for hole in holes where names[hole.section] == nil { names[hole.section] = contents.fullName(of: hole.section, in: project) }
        // Nobody is at a list that is closed, so an empty one doesn't wait there for the next time.
        if holes.isEmpty, !isInspectorShown, inspector.page == .holes { inspector.show(.scene) }
        inspector.show(holes.map { .init(hole: $0, chapter: names[$0.section] ?? "") })
    }

    /// The list, with the keyboard in it. Only offered once there is a hole.
    @objc func showHoles(_ sender: Any?) {
        editor?.finishTyping()
        session.attention.turned()
        updateHoles()
        inspector.show(.holes)
        if !isInspectorShown { toggle(.inspector) }
        inspector.holes.focus()
    }

    /// Before the book goes out, to a file or on paper: says once that something is still open, and goes ahead if the
    /// author wants. What has no place in the book yet stays home, and so do its holes.
    func afterHoles(_ verb: String, _ work: @escaping () -> Void) {
        let count = session.project.holesInBook.count
        guard count > 0, let window = view.window else { return work() }
        let alert = HoleWords.alert(verb, isOne: count == 1)
        alert.beginSheetModal(for: window) { [weak self] answer in
            // The next sheet can only come once this one is gone.
            alert.window.orderOut(nil)
            switch answer {
            case .alertFirstButtonReturn: work()
            case .alertSecondButtonReturn: self?.showHoles(nil)
            default: break
            }
        }
    }

    private func sayOrdinary(_ hole: OpenHole) {
        guard session.project.holes.contains(hole) else { return NSSound.beep() }
        do {
            try session.change("Not a hole", at: editor?.selection) { project, _ in
                try project.setHole(false, hole)
                return nil
            }
        } catch { NSSound.beep() }
        updateHoles()
    }

    private func go(to hole: OpenHole, isDone: Bool) {
        // They may have written since the list was made.
        guard session.project.holes.contains(hole) else {
            if isDone { NSSound.beep() }
            return updateHoles()
        }
        rememberPlace()
        showPage()
        guard isDone else { return editor?.look(at: hole) ?? () }
        guard editor?.offer(hole) == false else { return focusTextFromList() }
        // The footnote it is in has the keyboard. The list takes it once more after a click.
        DispatchQueue.main.async { [weak self] in self?.editor?.focusNote() }
    }
}

enum HoleWords {
    /// - Parameter verb: what the author is about to do, such as "Export".
    static func alert(_ verb: String, isOne: Bool) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = isOne ? "There is still a hole in the book" : "There are still holes in the book"
        alert.informativeText = isOne ? "It goes along as it stands on the page, in its brackets." : "They go along as they stand on the page, in their brackets."
        alert.addButton(withTitle: "\(verb) anyway")
        alert.addButton(withTitle: isOne ? "Show it" : "Show them")
        alert.addButton(withTitle: "Cancel")
        return alert
    }
}
