import AppKit
import ProjectSession

/// Decides who answers Undo and Redo. Both menu items end here, so this holds in every window, sheet and popover.
///
/// While the keyboard is in a text field, they belong to the typing in that field, which AppKit keeps by itself. The
/// book is not touched from there: it could change out of sight. There are two exceptions, both something the author has
/// just done and the menu names. A change to the book made from inside the field takes its turn among the typing. And
/// a replacement can be taken back from any field, for as long as it is the latest change.
///
/// Everywhere else, whoever has the keyboard answers, as always on the Mac.
final class UndoDesk: NSObject, NSMenuItemValidation {
    static let shared = UndoDesk()

    private struct Followed {
        weak var session: ProjectSession?
        let window: () -> NSWindow?
    }

    private enum Direction { case back, forward }

    /// The window with the keyboard. Tests have no such window, so they say which it is.
    var keyWindow: () -> NSWindow? = { NSApp.keyWindow }
    private var followed: [Followed] = []
    /// Who would answer if there were no field. Tests look for them in their own window.
    var target: (Selector, Any?) -> Any? = { NSApp.target(forAction: $0, to: nil, from: $1) }
    /// Steps of a book that every field may take back or bring again while they are the latest.
    private var offered: Set<UUID> = []
    /// Steps made from inside one field, the last that made any. AppKit forgets them when the field is given other
    /// words, and a field that writes into the book at once has no undo of its own.
    private weak var maker: AnyObject?
    private var made: Set<UUID> = []
    /// The last step that took its turn. Letters added to it, or a row that goes on moving, are no new step.
    private var latest: UUID?

    func menuItems() -> [NSMenuItem] {
        let items = [
            MainMenu.item("Undo", #selector(undo(_:)), "z"), MainMenu.item("Redo", #selector(redo(_:)), "z", [.command, .shift]),
        ]
        for item in items { item.target = self }
        return items
    }

    // MARK: The books

    /// - Parameter window: where the project is shown now, if it is.
    func follow(_ session: ProjectSession, in window: @escaping () -> NSWindow?) {
        followed.removeAll { $0.session == nil }
        followed.append(Followed(session: session, window: window))
        session.observe(self) { [weak self, weak session] change in
            if let session, case .edit = change.cause { self?.bookChanged(session) }
        }
    }

    /// The latest change can be taken back from any field.
    func offer(_ session: ProjectSession) {
        if let step = session.history.past.last { offered.insert(step.id) }
    }

    private func bookChanged(_ session: ProjectSession) {
        guard let field, self.session(of: field.window) === session,
              let step = session.history.past.last, step.id != latest else { return }
        latest = step.id
        if field.delegate !== maker { made = [] }
        maker = field.delegate
        made.insert(step.id)
        guard let typing = field.undoManager else { return }
        field.breakUndoCoalescing()
        add(step.id, step.name, of: session, to: typing, .back)
    }

    private func add(_ id: UUID, _ name: String, of session: ProjectSession, to typing: UndoManager, _ direction: Direction) {
        typing.registerUndo(withTarget: session) { [weak self, weak typing] session in
            MainActor.assumeIsolated {
                guard let self, self.step(direction, in: session)?.id == id, self.go(direction, in: session) else { return NSSound.beep() }
                if let typing { self.add(id, name, of: session, to: typing, direction == .back ? .forward : .back) }
            }
        }
        typing.setActionName(name)
    }

    /// The project whose window this is, or whose sheet or popover.
    private func session(of window: NSWindow?) -> ProjectSession? {
        var window = window
        while let current = window {
            if let found = followed.last(where: { $0.session != nil && $0.window() === current }) { return found.session }
            window = current.sheetParent ?? current.parent
        }
        return nil
    }

    private func step(_ direction: Direction, in session: ProjectSession) -> (id: UUID, name: String)? {
        let step = direction == .back ? session.history.past.last : session.history.future.last
        return session.isEditable ? step.map { ($0.id, $0.name) } : nil
    }

    private func go(_ direction: Direction, in session: ProjectSession) -> Bool {
        direction == .back ? session.undo() : session.redo()
    }

    // MARK: Who answers

    private var field: NSTextView? {
        guard let text = keyWindow()?.firstResponder as? NSTextView, text.isFieldEditor else { return nil }
        return text
    }

    private enum Taker {
        case typing(NSTextView, UndoManager)
        case book(ProjectSession)
        case other(Any)
    }

    private func taker(_ direction: Direction, _ sender: Any?) -> Taker? {
        if let field {
            if let typing = field.undoManager, direction == .back ? typing.canUndo : typing.canRedo { return .typing(field, typing) }
            guard let session = session(of: field.window), let step = step(direction, in: session) else { return nil }
            let isFromHere = maker != nil && field.delegate === maker && made.contains(step.id)
            return isFromHere || offered.contains(step.id) ? .book(session) : nil
        }
        let action = direction == .back ? #selector(undo(_:)) : #selector(redo(_:))
        guard let target = target(action, sender) else { return nil }
        // Every window has an undo of its own, which knows nothing. It comes first in a sheet or popover where nothing
        // has the keyboard.
        if let window = target as? NSWindow, let session = session(of: window) { return .book(session) }
        return .other(target)
    }

    private func act(_ direction: Direction, _ sender: Any?) {
        switch taker(direction, sender) {
        case .typing(let field, let typing):
            let words = field.string
            if direction == .back { typing.undo() } else { typing.redo() }
            // AppKit changes the words without telling the field's owner, so a search would go on with the old ones.
            if field.string != words, self.field === field { field.didChangeText() }
        case .book(let session):
            if !go(direction, in: session) { NSSound.beep() }
        case .other(let target):
            NSApp.sendAction(direction == .back ? #selector(undo(_:)) : #selector(redo(_:)), to: target, from: sender)
        case nil: NSSound.beep()
        }
    }

    @objc func undo(_ sender: Any?) { act(.back, sender) }
    @objc func redo(_ sender: Any?) { act(.forward, sender) }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let direction = item.action == #selector(redo(_:)) ? Direction.forward : .back, verb = direction == .back ? "Undo" : "Redo"
        item.title = verb
        switch taker(direction, item) {
        case .typing(_, let typing):
            item.title = UndoWords.title(verb, direction == .back ? typing.undoActionName : typing.redoActionName)
            return true
        case .book(let session):
            let step = step(direction, in: session)
            item.title = UndoWords.title(verb, step?.name)
            return step != nil
        case .other(let target):
            return switch target {
            case let target as any NSMenuItemValidation: target.validateMenuItem(item)
            case let target as any NSUserInterfaceValidations: target.validateUserInterfaceItem(item)
            default: true
            }
        case nil: return false
        }
    }
}
