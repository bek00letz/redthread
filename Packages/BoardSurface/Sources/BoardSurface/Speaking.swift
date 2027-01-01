import AppKit

/// AppKit asks these on the main thread, though its headers don't say so.
private func onMain<Answer>(_ ask: @MainActor () -> Answer) -> Answer {
    MainActor.assumeIsolated { Carried(answer: ask()) }.answer
}

private struct Carried<Answer>: @unchecked Sendable { let answer: Answer }

/// One thing or thread, for VoiceOver and everything else that reads the board without seeing it.
final class SpokenThing: NSAccessibilityElement {
    private let about: SpokenPart
    private let isThread: Bool

    init(_ id: BoardID, isThread: Bool, on board: BoardView) {
        about = SpokenPart(id: id, isThread: isThread, board: board)
        self.isThread = isThread
        super.init()
        // Something laid out by hand, which VoiceOver knows how to move.
        setAccessibilityRole(isThread ? .button : .layoutItem)
        setAccessibilityParent(board)
        setAccessibilityIdentifier(id.name)
    }

    var shown: CGRect { let about = about; return onMain { about.shown } }
    override func accessibilityLabel() -> String? { let about = about; return onMain { about.name } }
    override func accessibilityRoleDescription() -> String? { let about = about; return isThread ? "thread" : onMain { about.kind } }
    override func accessibilityFrame() -> NSRect { let about = about; return onMain { about.onScreen } }
    /// VoiceOver moves a thing by saying where it should be.
    override func setAccessibilityFrame(_ frame: NSRect) { let about = about; onMain { about.move(to: frame) } }
    override func isAccessibilitySelected() -> Bool { let about = about; return onMain { about.isPicked } }
    override func isAccessibilityFocused() -> Bool { let about = about; return onMain { about.hasKeyboard } }
    override func setAccessibilityFocused(_ isFocused: Bool) { let about = about; if isFocused { onMain { about.takeKeyboard() } } }
    override func accessibilityPerformPress() -> Bool { let about = about; return onMain { about.press() } }
    override func accessibilityPerformShowMenu() -> Bool { let about = about; return onMain { about.showMenu() } }
    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? { let about = about; return onMain { about.actions } }
}

/// What the element above answers, on the main thread.
@MainActor
private struct SpokenPart {
    let id: BoardID
    let isThread: Bool
    weak let board: BoardView?

    nonisolated init(id: BoardID, isThread: Bool, board: BoardView) { (self.id, self.isThread, self.board) = (id, isThread, board) }

    var name: String? {
        guard let board else { return nil }
        return isThread ? board.spokenName(ofThread: id) : board.plan.index(of: id).map { board.contents.things[$0].spokenName }
    }

    var kind: String {
        guard let board, let index = board.plan.index(of: id), case .drawing(let drawing) = board.contents.things[index].face else { return "card" }
        return drawing.kind
    }

    /// Never smaller than can be hit.
    var shown: CGRect {
        guard let board, let rect = board.plan.frame(of: id) ?? board.plan.route(of: id)?.bounds else { return .zero }
        let there = board.camera.toView(rect)
        return there.insetBy(dx: min(there.width - 44, 0) / 2, dy: min(there.height - 44, 0) / 2)
    }

    var onScreen: NSRect { board.map { NSAccessibility.screenRect(fromView: $0, rect: shown) } ?? .zero }
    var isPicked: Bool { board?.picks.contains(id) ?? false }
    var hasKeyboard: Bool { board?.lead == id && board?.window?.firstResponder === board }

    func move(to frame: NSRect) {
        guard let board, let window = board.window, !isThread else { return }
        let there = board.convert(window.convertFromScreen(frame), from: nil), here = shown
        _ = board.pushOnce(id, CGVector(dx: (there.midX - here.midX) / board.camera.zoom, dy: (there.midY - here.midY) / board.camera.zoom))
    }

    func takeKeyboard() {
        guard let board else { return }
        board.window?.makeFirstResponder(board)
        board.setPicked([id], lead: id, tells: true)
        board.reveal(id)
    }

    func press() -> Bool {
        guard let board else { return false }
        if board.picks == [id] {
            board.owner?.board(board, asksToOpen: id)
        } else {
            board.setPicked([id], lead: id, tells: true)
        }
        return true
    }

    func showMenu() -> Bool {
        guard let board else { return false }
        let place = CGPoint(x: shown.midX, y: shown.midY)
        board.setPicked([id], lead: id, tells: true)
        guard let menu = board.owner?.board(board, menuFor: [id], at: board.camera.toBoard(place)) else { return false }
        menu.popUp(positioning: nil, at: place, in: board)
        return true
    }

    var actions: [NSAccessibilityCustomAction]? {
        guard let board, !isThread else { return nil }
        let id = id
        func action(_ name: String, _ act: @escaping @MainActor @Sendable (BoardView) -> Bool) -> NSAccessibilityCustomAction {
            NSAccessibilityCustomAction(name: name) { [weak board] in onMain { board.map(act) ?? false } }
        }
        var actions: [NSAccessibilityCustomAction] = []
        if !board.movable([id]).isEmpty {
            for (name, direction) in [("Move left", Direction.left), ("Move right", .right), ("Move up", .up), ("Move down", .down)] where direction.way.dx == 0 || !board.staysInColumn([id]) {
                let way = direction.way
                actions.append(action(name) { $0.pushOnce(id, CGVector(dx: way.dx * 40, dy: way.dy * 40)) })
            }
        }
        if board.plan.index(of: id).map({ board.contents.things[$0].sizing != nil }) == true {
            for (name, larger) in [("Make larger", true), ("Make smaller", false)] {
                actions.append(action(name) { board in
                    board.setPicked([id], lead: id, tells: true)
                    return board.resizePicked(larger: larger)
                })
            }
        }
        guard let owner = board.owner else { return actions }
        if let from = board.spokenThreadStart, from != id, owner.board(board, mayTie: from, to: id) {
            let name = board.plan.index(of: from).map { board.contents.things[$0].spokenName } ?? ""
            actions.append(action("Tie the thread from \(name) here") { board in
                board.spokenThreadStart = nil
                board.owner?.board(board, didTie: from, to: id)
                return true
            })
        }
        if owner.board(board, mayTie: id, to: nil) {
            actions.append(action("Start a thread here") { board in
                board.spokenThreadStart = id
                return true
            })
        }
        return actions
    }
}

extension BoardView {
    func spokenName(ofThread id: BoardID) -> String? {
        guard let thread = plan.thread(id) else { return nil }
        if let name = thread.name { return name }
        func name(_ end: BoardThread.End) -> String {
            let names = end.things.compactMap(plan.index).map { index in
                switch contents.things[index].face {
                case .card(let card): card.name
                case .drawing(let drawing): drawing.name
                }
            }
            return names.isEmpty ? "a loose end" : names.joined(separator: " and ")
        }
        return "\(name(thread.from)) to \(name(thread.to))" + (thread.label.map { ", \($0)" } ?? "")
    }

    /// The same one every time, so VoiceOver stays where it is.
    func spoken(_ id: BoardID) -> SpokenThing? {
        if let element = speaking[id] { return element }
        let isThread = plan.index(of: id) == nil
        guard !isThread || plan.route(of: id) != nil else { return nil }
        let element = SpokenThing(id, isThread: isThread, on: self)
        speaking[id] = element
        return element
    }

    /// Things in the order one reads, then the threads.
    var spokenThings: [SpokenThing] {
        plan.readingOrder.compactMap(spoken) + zip(plan.threads, plan.routes).compactMap { $1 == nil ? nil : spoken($0.id) }
    }

    public override func isAccessibilityElement() -> Bool { true }
    public override func accessibilityRole() -> NSAccessibility.Role? { .layoutArea }
    public override func accessibilityLabel() -> String? { super.accessibilityLabel() ?? "Board" }

    /// Asks its views nothing of accessibility by itself, only whether they are drawn. A question one of them doesn't support stays
    /// behind in AppKit as an error, and then the whole answer is thrown away. What only holds others together gives way to them.
    public override func accessibilityChildren() -> [Any]? {
        func inside(_ view: NSView?) -> [Any] { view.map { $0.isHidden ? [] : NSAccessibility.unignoredChildren(from: [$0]) } ?? [] }
        return inside(workView) + spokenThings + inside(emptyView)
    }

    public override func accessibilitySelectedChildren() -> [Any]? { picks.compactMap(spoken) }

    public override var accessibilityFocusedUIElement: Any? {
        onMain { window?.firstResponder === self ? lead.flatMap { spoken($0) } ?? self : super.accessibilityFocusedUIElement }
    }

    public override func accessibilityHitTest(_ point: NSPoint) -> Any? {
        onMain {
            guard let window else { return self }
            let place = convert(window.convertPoint(fromScreen: point), from: nil)
            if let workView, workView.convert(workView.bounds, to: self).contains(place) { return workView.accessibilityHitTest(point) }
            if let emptyView, !emptyView.isHidden, emptyView.frame.contains(place) { return emptyView.accessibilityHitTest(point) }
            switch plan.hit(place, camera) {
            case .thing(let id), .thread(let id): return spoken(id) ?? self
            case .ground: return self
            }
        }
    }
}
