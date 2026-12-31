import AppKit

// The whole board from the keyboard:
//
//   Tab, Shift-Tab          the next or the previous thing, row by row, and at the end on to the rest of the window
//   Arrow keys              move what is picked by 1 point, with Shift by 10; where nothing may move, go to the next thing
//   Option with an arrow    go to the next thing that way, also where things may move
//   Option-Tab              the next thread of what is picked, and Tab from a thread to the thing at its other end
//   Return, Delete, Escape  open, remove, and let go
//   Space                   held down, the pointer moves the board
extension BoardView {
    private func glideTo(_ id: BoardID) {
        setPicked([id], lead: id, tells: true)
        reveal(id)
        if let element = spoken(id) { NSAccessibility.post(element: element, notification: .focusedUIElementChanged) }
    }

    /// The board stays where it is at this moment, because the hand takes over.
    func glideStops() { if glide != nil { viewport = camera.viewport } }

    public override func keyDown(with event: NSEvent) {
        guard !take(event) else { return }
        super.keyDown(with: event)
    }

    public override func keyUp(with event: NSEvent) {
        if event.keyCode == Key.space, isHoldingSpace {
            isHoldingSpace = false
            if case .panning = hand { hand = .free }
            NSCursor.arrow.set()
        } else if Direction(event) != nil, nudge != nil {
            endNudge()
        } else {
            super.keyUp(with: event)
        }
    }

    private enum Key {
        static let tab: UInt16 = 48, space: UInt16 = 49, escape: UInt16 = 53, enter: UInt16 = 36, smallEnter: UInt16 = 76
        static let delete: UInt16 = 51, forwardDelete: UInt16 = 117
    }

    /// Whether the board has a use for the key.
    func take(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.shift, .option, .command, .control])
        if let direction = Direction(event), flags.isSubset(of: [.shift, .option]) {
            if flags.contains(.option) { return step(direction) }
            return push(direction, by: flags.contains(.shift) ? 10 : 1) || step(direction)
        }
        endNudge()
        switch event.keyCode {
        case Key.tab where flags.isSubset(of: [.shift]): return tab(isBack: flags.contains(.shift))
        case Key.tab where flags.isSubset(of: [.shift, .option]): return tabThroughThreads(isBack: flags.contains(.shift))
        case Key.escape where flags.isEmpty: return escape()
        case Key.space where flags.isEmpty:
            if !event.isARepeat, hand.isFree {
                isHoldingSpace = true
                hover(nil)
                NSCursor.openHand.set()
            }
            return true
        case Key.enter where flags.isEmpty, Key.smallEnter where flags.isEmpty:
            guard picks.count == 1, let id = picks.first else { return false }
            owner?.board(self, asksToOpen: id)
            return true
        case Key.delete where flags.isEmpty, Key.forwardDelete where flags.isEmpty:
            guard !picks.isEmpty, hand.isFree else { return false }
            owner?.board(self, asksToRemove: picks)
            return true
        default: return false
        }
    }

    /// ⌘+, ⌘−, ⌘0 and ⌘9, while the keyboard is on the board.
    public override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if window?.firstResponder === self, zoom(for: event) { return true }
        return super.performKeyEquivalent(with: event)
    }

    func zoom(for event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.shift, .option, .command, .control])
        guard event.type == .keyDown, flags == .command || flags == [.command, .shift] else { return false }
        // On some keyboards + needs Shift, and on others it is the key with =.
        switch event.charactersIgnoringModifiers {
        case "+", "=": zoomIn(nil)
        case "-", "_": zoomOut(nil)
        case "0" where flags == .command: zoomToActualSize(nil)
        case "9" where flags == .command: zoomToFit(nil)
        default: return false
        }
        return true
    }

    /// Every thing. Threads go with the things they tie.
    public override func selectAll(_ sender: Any?) {
        endNudge()
        setPicked(Set(plan.ids), tells: true)
    }

    // MARK: Moving

    /// A key held down is one step to undo, which ends when it is let go.
    private func push(_ direction: Direction, by step: CGFloat) -> Bool {
        guard hand.isFree else { return true }
        let ids = nudge?.ids ?? movable(picks)
        guard !ids.isEmpty else { return false }
        let way = direction.way
        var by = nudge?.by ?? .zero
        by.dx += way.dx * step
        by.dy += way.dy * step
        if nudge == nil { canvas.renew(ids.compactMap(plan.room)) }
        nudge = (ids, by)
        settling = Settling()
        placeThings()
        if let lead = lead ?? ids.first { reveal(lead) }
        return true
    }

    func endNudge() { if let nudge { finish(nudge.ids, nudge.by) } }

    /// For VoiceOver, where every push is a step of its own.
    func pushOnce(_ id: BoardID, _ by: CGVector) -> Bool {
        endNudge()
        let ids = movable([id])
        guard !ids.isEmpty, hand.isFree, by != .zero else { return false }
        nudge = (ids, by)
        placeThings()
        endNudge()
        reveal(id)
        return true
    }

    // MARK: Going around

    private func step(_ direction: Direction) -> Bool {
        endNudge()
        guard let from = lead ?? picks.first(where: { plan.index(of: $0) != nil }), plan.index(of: from) != nil else {
            guard let id = plan.nearest(to: camera.viewport.center) else { return false }
            glideTo(id)
            return true
        }
        if let id = plan.neighbor(of: from, direction) { glideTo(id) }
        return true
    }

    private func tab(isBack: Bool) -> Bool {
        if let lead, let thread = plan.thread(lead) {
            if let id = isBack ? thread.from.thing : thread.to.thing { glideTo(id) }
            return true
        }
        let order = plan.readingOrder, here = lead.flatMap(order.firstIndex)
        let next = here.map { $0 + (isBack ? -1 : 1) } ?? (isBack ? order.count - 1 : 0)
        guard order.indices.contains(next) else {
            // Never a trap: after the last thing the keyboard goes on.
            guard let window else { return false }
            if isBack { window.selectKeyView(preceding: self) } else { window.selectKeyView(following: self) }
            return true
        }
        glideTo(order[next])
        return true
    }

    /// Where the threads were gone through from.
    private func tabThroughThreads(isBack: Bool) -> Bool {
        guard let lead else { return false }
        if let thread = plan.thread(lead) {
            guard let start = thread.from.thing ?? thread.to.thing else { return true }
            let around = plan.threads(at: threadsStart.flatMap { plan.threads(at: $0).contains(lead) ? $0 : nil } ?? start)
            guard let here = around.firstIndex(of: lead) else { return true }
            glideTo(around[(here + (isBack ? around.count - 1 : 1)) % around.count])
            return true
        }
        let around = plan.threads(at: lead)
        guard let id = isBack ? around.last : around.first else { return true }
        threadsStart = lead
        glideTo(id)
        return true
    }

    private func escape() -> Bool {
        if !hand.isFree || nudge != nil {
            letGo()
            return true
        }
        guard !picks.isEmpty else { return false }
        setPicked([], tells: true)
        return true
    }

    // MARK: The keyboard comes and goes

    public override var canBecomeKeyView: Bool { true }

    public override func becomeFirstResponder() -> Bool {
        // Reached with Tab, it has to show where the keyboard is. After a click the author knows.
        showsKeyboard = NSApp?.currentEvent?.type == .keyDown && picks.isEmpty
        canvas.needsDisplay = true
        return true
    }

    public override func resignFirstResponder() -> Bool {
        endNudge()
        isHoldingSpace = false
        showsKeyboard = false
        canvas.needsDisplay = true
        return true
    }
}

extension Direction {
    fileprivate init?(_ event: NSEvent) {
        switch event.specialKey {
        case .leftArrow: self = .left
        case .rightArrow: self = .right
        case .upArrow: self = .up
        case .downArrow: self = .down
        default: return nil
        }
    }
}
