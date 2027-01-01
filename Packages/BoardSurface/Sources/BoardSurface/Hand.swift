import AppKit

/// What the author's hand is doing on the board.
enum Hand {
    case free
    /// Down on something, and not moved yet.
    case pressed(Press)
    case moving(Moving)
    /// Drawing a frame around things.
    case framing(from: CGPoint, before: Set<BoardID>)
    case tying(from: BoardID, to: BoardID?)
    /// The same from the keyboard, where there is always something it would go to.
    case aiming(from: BoardID, to: BoardID)
    case panning(last: CGPoint)
    /// Making something larger or smaller, by a corner or from the keyboard.
    case sizing(Sizing)

    struct Press {
        var hit: Hit
        var place: CGPoint
        /// Several were picked and this is one of them. If nothing moves, it is the only one from now on.
        var isOneOfSeveral: Bool
        /// With Shift, a drag that starts anywhere draws a frame.
        var adds: Bool
    }

    struct Moving {
        var ids: Set<BoardID>
        /// All of them together, where they were.
        var home: CGRect
        /// Where the hand took hold, on the board.
        var grip: CGPoint
        var by = CGVector.zero
        var speed: CGFloat = 0
        var last: (place: CGPoint, time: TimeInterval)
        /// Who takes them if they are let go now.
        var goal: Goal?
    }

    enum Goal: Equatable {
        case thing(BoardID)
        /// Somebody outside the board, at a place in the window.
        case outside(CGPoint)
    }

    var isFree: Bool { if case .free = self { true } else { false } }

    var pullsAtEdges: Bool {
        switch self {
        case .moving(let move): move.goal == nil
        case .framing, .tying: true
        case .free, .pressed, .panning, .aiming, .sizing: false
        }
    }

    /// Something else changed the board meanwhile. What is gone is let go of.
    mutating func keep(only known: Set<BoardID>) {
        switch self {
        case .moving(var move):
            move.ids.formIntersection(known)
            if case .thing(let id) = move.goal, !known.contains(id) { move.goal = nil }
            self = move.ids.isEmpty ? .free : .moving(move)
        case .tying(let from, let to): self = known.contains(from) ? .tying(from: from, to: to.flatMap { known.contains($0) ? $0 : nil }) : .free
        case .aiming(let from, let to): if !known.contains(from) || !known.contains(to) { self = .free }
        case .pressed(let press):
            switch press.hit {
            case .thing(let id), .thread(let id): if !known.contains(id) { self = .free }
            case .ground: break
            }
        case .sizing(let sizing): if !known.contains(sizing.id) { self = .free }
        case .framing(let from, let before): self = .framing(from: from, before: before.intersection(known))
        case .free, .panning: break
        }
    }
}

// Everything here takes places in the view, so it is tested without a window or an event.
extension BoardView {
    /// The small dot at the corner of the one thing that is picked, to draw a thread from. Only where the owner allows one.
    var handle: CGPoint? {
        guard case .free = hand, picks.count == 1, let id = picks.first, let frame = plan.frame(of: id), nudge == nil,
              owner?.board(self, mayTie: id, to: nil) == true
        else { return nil }
        let shown = camera.toView(frame)
        // Threads leave from the sides, so a corner is free.
        return CGPoint(x: shown.maxX + 10, y: shown.maxY + 10)
    }

    /// The thread being drawn, and the thing it would go to.
    var tying: (path: CGPath, goal: BoardID?)? {
        let from: BoardID, to: BoardID?
        switch hand {
        case .tying(let start, let goal): (from, to) = (start, goal)
        case .aiming(let start, let goal): (from, to) = (start, goal)
        default: return nil
        }
        guard let start = plan.frame(of: from) else { return nil }
        let end = to.flatMap(plan.frame) ?? CGRect(origin: camera.toBoard(pointer), size: .zero)
        return (Route(from: Route.End(rect: start), to: Route.End(rect: end), .curved).path, to)
    }

    /// The frame being drawn, on the board.
    var framed: CGRect? {
        guard case .framing(let from, _) = hand else { return nil }
        let to = camera.toBoard(pointer)
        return CGRect(x: min(from.x, to.x), y: min(from.y, to.y), width: abs(to.x - from.x), height: abs(to.y - from.y))
    }

    func press(_ place: CGPoint, adds: Bool = false) {
        endNudge()
        glideStops()
        pointer = place
        showsKeyboard = false
        if isHoldingSpace {
            hand = .panning(last: place)
            NSCursor.closedHand.set()
            return
        }
        if !adds, let corner = corner(at: place) { return startSizing(corner, at: place) }
        let hit = plan.hit(place, camera)
        // The dot has the same room as everything else, but what lies there exactly comes first.
        if !adds, let handle, let id = picks.first, hypot(place.x - handle.x, place.y - handle.y) <= 22,
           plan.things(touching: CGRect(origin: camera.toBoard(place), size: CGSize(width: 0.01, height: 0.01))).isEmpty {
            hand = .tying(from: id, to: nil)
            canvas.needsDisplay = true
            return
        }
        var isOneOfSeveral = false
        switch hit {
        case .thing(let id), .thread(let id):
            if adds {
                setPicked(picks.symmetricDifference([id]), lead: picks.contains(id) ? nil : id, tells: true)
            } else if picks.contains(id) {
                isOneOfSeveral = picks.count > 1
                lead = id
            } else {
                setPicked([id], lead: id, tells: true)
            }
        case .ground: if !adds { setPicked([], tells: true) }
        }
        hand = .pressed(Hand.Press(hit: hit, place: place, isOneOfSeveral: isOneOfSeveral, adds: adds))
        canvas.needsDisplay = true
    }

    /// - Parameter isFree: without help lining things up.
    func drag(to place: CGPoint, at time: TimeInterval, isFree: Bool = false) {
        pointer = place
        switch hand {
        case .free, .aiming: return
        case .panning(let last):
            var viewport = camera.viewport
            viewport.center.x -= (place.x - last.x) / camera.zoom
            viewport.center.y -= (place.y - last.y) / camera.zoom
            hand = .panning(last: place)
            handMoved(to: viewport)
        case .pressed(let press):
            // A hand that only clicks trembles a little.
            guard hypot(place.x - press.place.x, place.y - press.place.y) > 3 else { return }
            start(press, at: time)
            if case .pressed = hand { return }
            drag(to: place, at: time, isFree: isFree)
        case .moving(var move):
            let passed = max(time - move.last.time, 0.001), speed = hypot(place.x - move.last.place.x, place.y - move.last.place.y) / passed
            // Evened out, because single events come unevenly.
            move.speed += (speed - move.speed) * min(passed / 0.05, 1)
            move.last = (place, time)
            hand = .moving(move)
            followHand(isFree: isFree)
            run()
        case .framing, .tying, .sizing:
            followHand()
            run()
        }
    }

    private func start(_ press: Hand.Press, at time: TimeInterval) {
        let grip = camera.toBoard(press.place)
        guard case .thing(let id) = press.hit, !press.adds else {
            hand = .framing(from: grip, before: press.adds ? picks : [])
            return
        }
        let ids = movable(picks.contains(id) ? picks : [id])
        // What stays where it is doesn't follow, and neither does the rest through it.
        guard ids.contains(id), let home = bounds(of: ids) else { return }
        hovered = nil
        hand = .moving(Hand.Moving(ids: ids, home: home, grip: grip, last: (press.place, time)))
        canvas.lift(ids)
        NSCursor.closedHand.set()
    }

    /// Those that may move, or none when the owner says no.
    /// - Parameter asks: the owner too, who is only asked when the hand really starts.
    func movable(_ ids: Set<BoardID>, asks: Bool = true) -> Set<BoardID> {
        let ids = ids.filter { id in plan.index(of: id).map { !contents.things[$0].isFixed } ?? false }
        guard asks else { return ids }
        return ids.isEmpty || owner?.board(self, mayMove: ids) == false ? [] : ids
    }

    func staysInColumn(_ ids: Set<BoardID>) -> Bool { ids.contains { id in plan.index(of: id).map { contents.things[$0].staysInColumn } ?? false } }

    private func bounds(of ids: Set<BoardID>) -> CGRect? {
        let all = ids.compactMap(plan.home)
        return all.first.map { all.dropFirst().reduce($0) { $0.union($1) } }
    }

    /// The pointer moved over the board, or the board under the pointer.
    func followHand(isFree: Bool = false) {
        let there = camera.toBoard(pointer)
        switch hand {
        case .moving(var move):
            let isInColumn = staysInColumn(move.ids)
            let by = CGVector(dx: isInColumn ? 0 : there.x - move.grip.x, dy: there.y - move.grip.y)
            let goal = goal(for: move)
            if case .thing = goal, goal != move.goal { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .drawCompleted) }
            move.goal = goal
            if goal != nil {
                // What is about to go back needs no place, so nothing helps it find one.
                move.by = by
                guides = []
                hand = .moving(move)
                return placeThings()
            }
            let others = plan.things(touching: camera.visible).filter { !move.ids.contains(plan.ids[$0]) }.map { plan.frames[$0] }
            let help = Alignment.help(
                move.home.offsetBy(dx: by.dx, dy: by.dy), among: others, reach: isFree || isInColumn ? 0 : Alignment.reach(zoom: camera.zoom, speed: move.speed)
            )
            move.by = CGVector(dx: by.dx + help.shift.dx, dy: by.dy + help.shift.dy)
            // Felt under the finger once, when it falls into line.
            if !help.guides.isEmpty, guides.isEmpty { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .drawCompleted) }
            guides = help.guides
            hand = .moving(move)
            placeThings()
        case .framing(_, let before):
            guard let framed else { return }
            // Threads are picked by clicking them. A frame would nearly always have a few in it.
            setPicked(before.union(plan.things(touching: framed).filter { !plan.decorations.contains($0) }.map { plan.ids[$0] }), tells: true)
            canvas.needsDisplay = true
        case .tying(let from, _):
            var goal: BoardID?
            if case .thing(let id) = plan.hit(pointer, camera), id != from, owner?.board(self, mayTie: from, to: id) == true { goal = id }
            hand = .tying(from: from, to: goal)
            canvas.needsDisplay = true
        case .sizing(let sizing): followSizing(sizing)
        case .free, .pressed, .panning, .aiming: break
        }
    }

    /// Who would take what the hand holds.
    private func goal(for move: Hand.Moving) -> Hand.Goal? {
        guard let owner else { return nil }
        let isOutside = !bounds.contains(pointer), place = convert(pointer, to: nil)
        // It is told every time, so that whoever answered out there can stop.
        if owner.board(self, holds: move.ids, outsideAt: isOutside ? place : nil), isOutside { return .outside(place) }
        guard !isOutside, let id = thing(under: pointer, besides: move.ids), owner.board(self, mayGive: move.ids, to: id) else { return nil }
        return .thing(id)
    }

    /// The front one of the others that the pointer is on. Nothing is given to somebody who is only near.
    func thing(under place: CGPoint, besides held: Set<BoardID> = []) -> BoardID? {
        plan.things(touching: CGRect(origin: camera.toBoard(place), size: CGSize(width: 0.01, height: 0.01))).last { !held.contains(plan.ids[$0]) }.map { plan.ids[$0] }
    }

    /// The thing that answers, and that takes what is let go now.
    var answering: BoardID? {
        if case .moving(let move) = hand, case .thing(let id) = move.goal { return id }
        return takingOn
    }

    func release(clicks: Int = 1) {
        let hand = self.hand
        switch hand {
        case .moving(let move) where move.goal != nil:
            letGo()
            switch move.goal {
            case .thing(let id): owner?.board(self, didGive: move.ids, to: id)
            case .outside(let place): owner?.board(self, didGive: move.ids, outsideAt: place)
            case nil: break
            }
        case .moving(let move): finish(move.ids, move.by)
        case .pressed(let press):
            self.hand = .free
            guard !press.adds else { break }
            switch press.hit {
            case .thing(let id), .thread(let id):
                if press.isOneOfSeveral { setPicked([id], lead: id, tells: true) }
                if clicks == 2 { owner?.board(self, asksToOpen: id) } else { owner?.board(self, didClick: id) }
            case .ground: if clicks == 2 { owner?.board(self, asksForNewAt: camera.toBoard(press.place)) }
            }
        case .tying(let from, let to):
            self.hand = .free
            if let to { owner?.board(self, didTie: from, to: to) }
        case .sizing(let sizing): finish(sizing)
        case .framing, .panning, .free: self.hand = .free
        case .aiming: return
        }
        guides = []
        canvas.needsDisplay = true
        if isHoldingSpace { NSCursor.openHand.set() } else if case .moving = hand { NSCursor.arrow.set() }
    }

    /// One step, however it was moved. Afterwards everything is where the owner says.
    func finish(_ ids: Set<BoardID>, _ by: CGVector) {
        let before = seen, last = edition
        if by != .zero {
            // Still in the hand while the owner decides, so what it shows is compared with what is seen.
            isTelling = true
            owner?.board(self, didMove: BoardMove(things: ids, by: by))
            isTelling = false
        }
        hand = .free
        nudge = nil
        guides = []
        canvas.lift(ids)
        if edition == last {
            glideHome(from: before)
        } else {
            // It was held until now, and goes from here to where the owner put it.
            var there = seen
            for id in ids { there[id] = before[id] }
            glideHome(from: there, fresh: settling.fresh)
        }
        place(camera.viewport, keepsPlace: true)
    }

    /// Escape, or the board goes away: nothing happened.
    func letGo() {
        var before = seen
        // It is as large as it was at once, and there too.
        if let sizing { before[sizing.id] = nil }
        if case .moving = hand { _ = owner?.board(self, holds: [], outsideAt: nil) }
        canvas.lift(held)
        hand = .free
        nudge = nil
        guides = []
        isHoldingSpace = false
        glideHome(from: before)
    }

    // MARK: Events

    public override var acceptsFirstResponder: Bool { true }

    private func place(of event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }

    public override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        guard !event.modifierFlags.contains(.control) else { return rightMouseDown(with: event) }
        press(place(of: event), adds: !event.modifierFlags.isDisjoint(with: [.shift, .command]))
    }

    public override func mouseDragged(with event: NSEvent) {
        drag(to: place(of: event), at: event.timestamp, isFree: event.modifierFlags.contains(.command))
    }

    public override func mouseUp(with event: NSEvent) { release(clicks: event.clickCount) }

    public override func mouseMoved(with event: NSEvent) { hover(place(of: event)) }
    public override func mouseExited(with event: NSEvent) { hover(nil) }

    func hover(_ place: CGPoint?) {
        var new: BoardID?
        let corner = place.flatMap { hand.isFree && !isHoldingSpace ? self.corner(at: $0) : nil }
        if corner != overCorner {
            overCorner = corner
            (corner?.cursor ?? .arrow).set()
        }
        if let place, corner == nil, hand.isFree, !isHoldingSpace, case .thing(let id) = plan.hit(place, camera) { new = id }
        point(at: place.flatMap { corner == nil && hand.isFree && !isHoldingSpace ? plan.threadWithLoop(at: $0, camera) : nil })
        guard new != hovered else { return }
        hovered = new
        canvas.needsDisplay = true
    }

    /// The pointer is on the loop of a thread. Once it rests there for a moment, all the words show. On its way to somewhere
    /// else it makes nothing flash.
    private func point(at id: BoardID?) {
        guard id != pointedLoop else { return }
        pointedLoop = id
        if saidThread != nil { saidThread = nil; canvas.needsDisplay = true }
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(pointerRests), object: nil)
        if id != nil { perform(#selector(pointerRests), with: nil, afterDelay: 0.15, inModes: [.common]) }
    }

    @objc func pointerRests() {
        saidThread = pointedLoop
        canvas.needsDisplay = true
    }

    public override func cursorUpdate(with event: NSEvent) { (isHoldingSpace ? NSCursor.openHand : overCorner?.cursor ?? .arrow).set() }

    public override func menu(for event: NSEvent) -> NSMenu? { menu(at: place(of: event)) }

    public override func rightMouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        if let menu = menu(for: event) { NSMenu.popUpContextMenu(menu, with: event, for: self) } else { super.rightMouseDown(with: event) }
    }

    /// For what is there. If it is one of several that are picked, for all of them.
    func menu(at place: CGPoint) -> NSMenu? {
        switch plan.hit(place, camera) {
        case .thing(let id), .thread(let id): if !picks.contains(id) { setPicked([id], lead: id, tells: true) }
        case .ground: setPicked([], tells: true)
        }
        // AppKit shows a menu with nothing in it as a small white dot.
        return owner?.board(self, menuFor: picks, at: camera.toBoard(place)).flatMap { $0.items.isEmpty ? nil : $0 }
    }
}
