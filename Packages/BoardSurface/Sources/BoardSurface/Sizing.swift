import AppKit

/// Lets the author make a thing larger or smaller. Its proportions always stay.
public struct BoardSizing: Equatable {
    public var widths: ClosedRange<CGFloat>
    /// At the bottom, and always as high as it is, such as a line that says whom a picture belongs to.
    public var foot: CGFloat

    public init(widths: ClosedRange<CGFloat>, foot: CGFloat = 0) { (self.widths, self.foot) = (widths, foot) }

    /// The same thing at another width.
    /// - Parameter hold: which part of it stays where it is, from 0 at the left and the top to 1 at the right and the bottom.
    func frame(_ home: CGRect, width: CGFloat, hold: CGPoint) -> CGRect {
        guard home.width > 0, home.height > foot else { return home }
        // It may be out of bounds already, if another program chose its size. It can come back, and go no further out.
        let width = min(max(width, min(widths.lowerBound, home.width)), max(widths.upperBound, home.width))
        let size = CGSize(width: width, height: width * (home.height - foot) / home.width + foot)
        return CGRect(x: home.minX + (home.width - size.width) * hold.x, y: home.minY + (home.height - size.height) * hold.y, width: size.width, height: size.height)
    }
}

enum Corner: CaseIterable {
    case topLeft, topRight, bottomLeft, bottomRight

    var isLeft: Bool { self == .topLeft || self == .bottomLeft }
    var isTop: Bool { self == .topLeft || self == .topRight }
    /// The one across from it, which stays where it is.
    var hold: CGPoint { CGPoint(x: isLeft ? 1 : 0, y: isTop ? 1 : 0) }
    func place(_ rect: CGRect) -> CGPoint { CGPoint(x: isLeft ? rect.minX : rect.maxX, y: isTop ? rect.minY : rect.maxY) }

    @MainActor var cursor: NSCursor {
        let position: NSCursor.FrameResizePosition = switch self {
        case .topLeft: .topLeft
        case .topRight: .topRight
        case .bottomLeft: .bottomLeft
        case .bottomRight: .bottomRight
        }
        return .frameResize(position: position, directions: .all)
    }
}

extension Hand {
    struct Sizing {
        var id: BoardID
        /// Nil from the keyboard, where it grows around its middle.
        var corner: Corner?
        /// From the corner to where the hand took hold, on the board.
        var grip = CGVector.zero
        /// Before.
        var home: CGRect
        var now: CGRect
    }
}

extension BoardView {
    /// What is being made larger or smaller, and the room it takes at this moment.
    var sizing: (id: BoardID, frame: CGRect)? { if case .sizing(let sizing) = hand { (sizing.id, sizing.now) } else { nil } }

    private func rule(for id: BoardID) -> BoardSizing? { plan.index(of: id).flatMap { contents.things[$0].sizing } }

    /// The one thing that is picked, if it can be made larger or smaller.
    private var sizable: (id: BoardID, frame: CGRect)? {
        guard picks.count == 1, let id = picks.first, rule(for: id) != nil, nudge == nil, let frame = plan.frame(of: id) else { return nil }
        return (id, frame)
    }

    /// Small dots on the ring around what is picked, to take hold of. On something tiny they would cover it.
    var corners: [(corner: Corner, place: CGPoint)] {
        guard let sizable else { return [] }
        switch hand {
        case .free, .sizing: break
        default: return []
        }
        let shown = camera.toView(sizable.frame)
        guard min(shown.width, shown.height) >= 40 else { return [] }
        // On the ring itself, which is round at its corners.
        let gap = look.ringGap + look.ring / 2, radius = min(look.corner * camera.zoom, shown.height / 3, shown.width / 3) + gap, inward = radius * (1 - 0.5.squareRoot()) - gap
        return Corner.allCases.map { corner in
            let place = corner.place(shown)
            return (corner, CGPoint(x: place.x + (corner.isLeft ? inward : -inward), y: place.y + (corner.isTop ? inward : -inward)))
        }
    }

    func corner(at place: CGPoint) -> Corner? {
        func far(_ other: CGPoint) -> CGFloat { hypot(other.x - place.x, other.y - place.y) }
        guard let near = corners.min(by: { far($0.place) < far($1.place) }), far(near.place) <= 12 else { return nil }
        // The dot that starts a thread is close to one of them.
        if let handle, far(handle) < far(near.place) { return nil }
        return near.corner
    }

    func startSizing(_ corner: Corner, at place: CGPoint) {
        guard let sizable else { return }
        let there = camera.toBoard(place), from = corner.place(sizable.frame)
        settling = Settling()
        hand = .sizing(Hand.Sizing(id: sizable.id, corner: corner, grip: CGVector(dx: there.x - from.x, dy: there.y - from.y), home: sizable.frame, now: sizable.frame))
        corner.cursor.set()
        placeThings()
    }

    /// The corner follows the hand as closely as the proportions let it.
    func followSizing(_ sizing: Hand.Sizing) {
        guard let corner = sizing.corner, let rule = self.rule(for: sizing.id) else { return }
        var sizing = sizing
        let there = camera.toBoard(pointer), home = sizing.home, hold = CGPoint(x: home.minX + home.width * corner.hold.x, y: home.minY + home.height * corner.hold.y)
        let across = (there.x - sizing.grip.dx - hold.x) * (corner.isLeft ? -1 : 1), down = (there.y - sizing.grip.dy - hold.y) * (corner.isTop ? -1 : 1) - rule.foot
        let high = home.height - rule.foot, part = (across * home.width + down * high) / (home.width * home.width + high * high)
        sizing.now = rule.frame(home, width: home.width * part, hold: corner.hold)
        hand = .sizing(sizing)
        placeThings()
    }

    /// One step of the keyboard. A key held down is one step to undo, which ends when it is let go.
    func size(larger: Bool) -> Bool {
        var sizing: Hand.Sizing
        if case .sizing(let going) = hand, going.corner == nil { sizing = going } else {
            guard hand.isFree, let sizable else { return false }
            sizing = Hand.Sizing(id: sizable.id, home: sizable.frame, now: sizable.frame)
            settling = Settling()
        }
        guard let rule = self.rule(for: sizing.id) else { return false }
        sizing.now = rule.frame(sizing.home, width: sizing.now.width * (larger ? 1.05 : 1 / 1.05), hold: CGPoint(x: 0.5, y: 0.5))
        hand = .sizing(sizing)
        placeThings()
        reveal(sizing.id)
        return true
    }

    /// For a menu and for VoiceOver, where every step is one of its own and large enough to notice.
    @discardableResult
    public func resizePicked(larger: Bool) -> Bool {
        endNudge()
        for _ in 0..<4 where !size(larger: larger) { return false }
        endNudge()
        return true
    }

    /// One step to undo, however long it took.
    func finish(_ sizing: Hand.Sizing) {
        let last = edition
        if sizing.now != sizing.home {
            isTelling = true
            owner?.board(self, didSize: sizing.id, to: sizing.now)
            isTelling = false
        }
        hand = .free
        // Where the owner didn't take it, it is as it was.
        if edition == last { placeThings() }
        place(camera.viewport, keepsPlace: true)
    }
}
