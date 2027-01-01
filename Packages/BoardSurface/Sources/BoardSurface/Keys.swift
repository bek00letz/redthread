import AppKit

// The whole board from the keyboard:
//
//   Tab, Shift-Tab          the next or the previous thing, row by row, and at the end on to the rest of the window
//   Arrow keys              move what is picked by 1 point, with Shift by 10; where nothing may move, go to the next thing
//   Option with an arrow    go to the next thing that way, also where things may move
//   Option-Tab              the next thread of what is picked, and Tab from a thread to the thing at its other end
//   Return, Delete, Escape  open, remove, and let go; Return with nothing picked asks for something new
//   + and -                 make a picked picture larger or smaller
//   T                       starts a thread at what is picked: Tab or an arrow chooses where it goes, Return ties it, and
//                           Escape lets go of it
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
        } else if Direction(event) != nil && nudge != nil || Self.isLarger(event) != nil && sizing != nil {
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
        if case .aiming(let from, let to) = hand { return aim(event, flags, from, to) }
        if let direction = Direction(event), flags.isSubset(of: [.shift, .option]) {
            if sizing != nil { endNudge() }
            if flags.isEmpty || flags == .option, let next = owner?.board(self, goesFrom: lead ?? picks.first, direction) {
                guard flags.isEmpty else { return false }
                if case .to(let id) = next { glideTo(id) }
                return true
            }
            if flags.contains(.option) { return step(direction) }
            return push(direction, by: flags.contains(.shift) ? 10 : 1) || step(direction)
        }
        // On some keyboards + needs Shift.
        if flags.isSubset(of: [.shift]), let larger = Self.isLarger(event) {
            if nudge != nil { endNudge() }
            return size(larger: larger)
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
            guard picks.count == 1, let id = picks.first else {
                guard picks.isEmpty, hand.isFree else { return false }
                owner?.board(self, asksForNewAt: camera.toBoard(middle))
                return true
            }
            owner?.board(self, asksToOpen: id)
            return true
        case Key.delete where flags.isEmpty, Key.forwardDelete where flags.isEmpty:
            guard !picks.isEmpty, hand.isFree else { return false }
            owner?.board(self, asksToRemove: picks)
            return true
        case _ where flags.isEmpty && Self.isT(event): return startThread()
        default: return false
        }
    }

    /// Nil for every other key.
    private static func isLarger(_ event: NSEvent) -> Bool? {
        switch event.charactersIgnoringModifiers {
        case "+", "=": true
        case "-", "_": false
        default: nil
        }
    }

    // MARK: Threads

    /// By its letter, and by its place on a keyboard without Latin letters.
    private static func isT(_ event: NSEvent) -> Bool {
        guard let letter = event.charactersIgnoringModifiers?.lowercased().unicodeScalars.first else { return false }
        return letter == "t" || event.keyCode == 17 && !letter.isASCII
    }

    /// For a menu that shows the key. Does nothing where the owner allows no thread.
    @objc public func startThread(_ sender: Any?) { _ = startThread() }

    private func startThread() -> Bool {
        endNudge()
        guard hand.isFree, picks.count == 1, let from = picks.first, let here = plan.frame(of: from), owner?.board(self, mayTie: from, to: nil) == true else { return false }
        // The nearest one is as good a guess as any.
        let goals = plan.ids.filter { mayTie(from, $0) }
        guard let goal = goals.min(by: { far($0, here) < far($1, here) }) else { return false }
        hover(nil)
        aim(from, at: goal)
        return true
    }

    private func far(_ id: BoardID, _ here: CGRect) -> CGFloat {
        plan.frame(of: id).map { hypot($0.midX - here.midX, $0.midY - here.midY) } ?? .infinity
    }

    private func mayTie(_ from: BoardID, _ to: BoardID) -> Bool { from != to && owner?.board(self, mayTie: from, to: to) == true }

    private func aim(_ from: BoardID, at goal: BoardID) {
        hand = .aiming(from: from, to: goal)
        reveal(goal)
        canvas.needsDisplay = true
        guard let window, let index = plan.index(of: goal) else { return }
        NSAccessibility.post(element: window, notification: .announcementRequested, userInfo: [
            .announcement: "Thread to \(contents.things[index].spokenName)", .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }

    private func aim(_ event: NSEvent, _ flags: NSEvent.ModifierFlags, _ from: BoardID, _ to: BoardID) -> Bool {
        if let direction = Direction(event) {
            var next = plan.neighbor(of: to, direction), seen: Set<BoardID> = [to]
            // Past those it can't go to.
            while let id = next, !mayTie(from, id), seen.insert(id).inserted { next = plan.neighbor(of: id, direction) }
            if let next, mayTie(from, next) { aim(from, at: next) }
            return true
        }
        switch event.keyCode {
        case Key.tab where flags.isSubset(of: [.shift]):
            let goals = plan.readingOrder.filter { mayTie(from, $0) }
            guard let here = goals.firstIndex(of: to) else { return true }
            aim(from, at: goals[(here + (flags.contains(.shift) ? goals.count - 1 : 1)) % goals.count])
        case Key.enter, Key.smallEnter:
            hand = .free
            canvas.needsDisplay = true
            owner?.board(self, didTie: from, to: to)
        case Key.escape: letGo()
        // ⌘S and the like still work. Everything else waits until the thread is tied or let go of.
        default: return flags.isDisjoint(with: [.command, .control])
        }
        return true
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
        setPicked(Set(plan.readingOrder), tells: true)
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
        if nudge == nil { canvas.lift(ids) }
        nudge = (ids, by)
        settling = Settling()
        placeThings()
        if let lead = lead ?? ids.first { reveal(lead) }
        return true
    }

    func endNudge() {
        if let nudge { finish(nudge.ids, nudge.by) }
        if case .sizing(let sizing) = hand, sizing.corner == nil { finish(sizing) }
    }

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
            guard let id = plan.nearest(to: camera.toBoard(middle)) else { return false }
            glideTo(id)
            return true
        }
        if let id = plan.neighbor(of: from, direction) { glideTo(id) }
        return true
    }

    private func tab(isBack: Bool) -> Bool {
        if let lead, let thread = plan.thread(lead) {
            if let id = (isBack ? thread.from : thread.to).things.first { glideTo(id) }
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
            guard let start = (thread.from.things + thread.to.things).first else { return true }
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
        if case .aiming = hand { hand = .free }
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
