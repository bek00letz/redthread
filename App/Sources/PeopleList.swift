import AppKit
import ModelPages
import ProjectEditor
import StoryCards

/// Everybody and everywhere the background reading found, next to the page. It grows by itself while the book is read.
final class PeopleListPage: NSViewController {
    var onOpen: (CastList.Entry) -> Void = { _ in }
    var onLeave: () -> Void = {}
    /// What can be done with somebody besides opening their card.
    var entryMenu: (CastList.Entry) -> [NSMenuItem] = { _ in [] }
    /// Whether the first one can be dropped on the second, as the same person or place.
    var canJoin: (CastList.Entry, CastList.Entry) -> Bool = { _, _ in false }
    var onJoin: (CastList.Entry, CastList.Entry) -> Void = { _, _ in }
    /// What a row is while it is dragged, or nil if it can't be.
    var carried: (CastList.Entry) -> NSPasteboardItem? = { _ in nil }
    var onButton: (ReadingWords.Button) -> Void = { _ in }
    /// What can be done about an answer whose words are gone.
    var lostMenu: (LostWords) -> [NSMenuItem] = { _ in [] }
    var textSize = PageLook.usualSize { didSet { if textSize != oldValue { list.refill() } } }

    let list = SteadyList<CastList.Row>("People and places", height: 46)
    private let heading = PanelHeading("People and places"), button = FooterButton()
    private var words: ReadingWords?
    /// Who reads. It isn't even made before a model is added.
    private var strip: ModelStripView?
    private var belowHeading: NSLayoutConstraint?

    override func loadView() {
        list.canChoose = { $0.entry != nil }
        list.name = { $0.entry?.name }
        list.carried = { [weak self] row in row.entry.flatMap { self?.carried($0) } }
        list.onGo = { [weak self] row, isDone in if isDone, let entry = row.entry { self?.onOpen(entry) } }
        list.menuItems = { [weak self] row in
            switch row {
            case .lost(let words): self?.lostMenu(words) ?? []
            case .entry(let entry): [.doing("Open the card") { [weak self] in self?.onOpen(entry) }] + (self?.entryMenu(entry) ?? [])
            case .heading, .remark: []
            }
        }
        list.joining = { [weak self] one, other in
            guard let one = one.entry, let other = other.entry, self?.canJoin(one, other) == true else { return nil }
            return other.taking(one)
        }
        list.onJoin = { [weak self] one, other in if let one = one.entry, let other = other.entry { self?.onJoin(one, other) } }
        list.takeItsOwnRows()
        list.cell = { [weak self] row, old in self?.cell(row, old) ?? NSView() }
        list.table.onEscape = { [weak self] in self?.onLeave() }
        list.table.setAccessibilityIdentifier("PeopleAndPlaces")
        button.target = self
        button.action = #selector(press)
        button.isHidden = true
        heading.say("")

        view = NSView()
        button.translatesAutoresizingMaskIntoConstraints = false
        for part in [heading, button, list.scroll] as [NSView] { view.addSubview(part) }
        let belowHeading = list.scroll.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 4)
        self.belowHeading = belowHeading
        NSLayoutConstraint.activate([
            belowHeading,
            heading.topAnchor.constraint(equalTo: view.topAnchor, constant: 12),
            heading.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: PanelHeading.margin),
            heading.trailingAnchor.constraint(equalTo: button.leadingAnchor, constant: -4),
            button.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: FooterButton.padding - PanelHeading.margin),
            button.bottomAnchor.constraint(equalTo: heading.bottomAnchor, constant: 5),
            list.scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor), list.scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            list.scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    func show(_ new: CastList, _ words: ReadingWords) {
        loadViewIfNeeded()
        self.words = words
        list.show(new.rows)
        heading.say(words.line, tip: words.line)
        button.isHidden = words.button == nil
        switch words.button {
        case .pause: button.show("Pause")
        case .goOn: button.show("Go on")
        case nil: button.show("")
        }
        button.setAccessibilityLabel(words.button == .pause ? "Pause reading" : "Go on reading")
    }

    /// - Parameter content: nil takes the strip away.
    func show(_ content: ModelStrip.Content?, _ fill: (ModelStripView, ModelStrip.Content) -> Void) {
        loadViewIfNeeded()
        guard let content else {
            strip?.removeFromSuperview()
            strip = nil
            belowHeading?.isActive = true
            return
        }
        if strip == nil {
            let new = ModelStripView()
            view.addSubview(new, positioned: .below, relativeTo: list.scroll)
            belowHeading?.isActive = false
            NSLayoutConstraint.activate([
                new.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 4),
                new.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: PanelHeading.margin),
                new.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -PanelHeading.margin),
                list.scroll.topAnchor.constraint(equalTo: new.bottomAnchor, constant: 8),
            ])
            strip = new
        }
        strip.map { fill($0, content) }
    }

    func focus() { if !list.focus() { view.window?.makeFirstResponder(list.table) } }

    private func cell(_ row: CastList.Row, _ old: NSView?) -> NSView {
        switch row {
        case .entry(let entry):
            let cell = old as? WordsCell ?? list.table.makeView(withIdentifier: WordsCell.id(.name, textSize), owner: nil) as? WordsCell
                ?? WordsCell(.name, textSize)
            cell.show(entry.name, entry.line, menu: { [weak self] in self?.entryMenu(entry) ?? [] }) { [weak self] in self?.onOpen(entry) }
            return cell
        case .lost(let words):
            let cell = old as? WordsCell ?? list.table.makeView(withIdentifier: WordsCell.id(.quote, textSize), owner: nil) as? WordsCell
                ?? WordsCell(.quote, textSize)
            cell.show(words) { [weak self] in self?.lostMenu(words) ?? [] }
            return cell
        case .heading, .remark:
            let cell = old as? RemarkCell ?? RemarkCell(isHeading: row.heading != nil)
            if case .remark(let words) = row { cell.show(words) } else { cell.show(row.heading ?? "") }
            return cell
        }
    }

    @objc private func press() { if let button = words?.button { onButton(button) } }
    override func cancelOperation(_ sender: Any?) { onLeave() }
}
