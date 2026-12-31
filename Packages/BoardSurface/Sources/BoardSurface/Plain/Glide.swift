import CoreGraphics
import Foundation

/// A spring that settles without swinging, as everywhere in the app.
enum Spring {
    static let duration: TimeInterval = 0.32

    /// How much of the way is still to go: 1 at the start, 0 when it is there.
    static func remaining(after time: TimeInterval) -> CGFloat {
        guard time > 0 else { return 1 }
        let turn = 2 * Double.pi / duration * time
        let left = (1 + turn) * exp(-turn)
        return left < 0.0015 ? 0 : left
    }
}

/// The view on its way from one place to another. It can be left at any moment, and starts again from there.
struct ViewportGlide: Equatable {
    let from: BoardViewport
    let to: BoardViewport
    private(set) var time: TimeInterval = 0

    init(from: BoardViewport, to: BoardViewport) {
        self.from = from
        self.to = to
    }

    var isDone: Bool { Spring.remaining(after: time) == 0 }

    mutating func advance(by step: TimeInterval) { time += step }

    var now: BoardViewport {
        let left = Spring.remaining(after: time)
        if left == 0 { return to }
        let zoom = to.zoom * pow(from.zoom / to.zoom, left)
        // One point of the board stays still all the way, when there is one: the one under the pointer.
        let way = abs(from.zoom / to.zoom - 1) < 0.001 ? left : (1 / zoom - 1 / to.zoom) / (1 / from.zoom - 1 / to.zoom)
        return BoardViewport(center: CGPoint(
            x: to.center.x + (from.center.x - to.center.x) * way, y: to.center.y + (from.center.y - to.center.y) * way
        ), zoom: zoom)
    }
}

/// Things on their way to where they belong, and new ones becoming visible.
struct Settling: Equatable {
    private var start: [BoardID: CGVector] = [:]
    private(set) var fresh: Set<BoardID> = []
    private var time: TimeInterval = 0

    init() {}

    init(from start: [BoardID: CGVector], fresh: Set<BoardID> = []) {
        self.start = start.filter { abs($0.value.dx) > 0.01 || abs($0.value.dy) > 0.01 }
        self.fresh = fresh
    }

    var isDone: Bool { start.isEmpty && fresh.isEmpty }

    mutating func advance(by step: TimeInterval) {
        time += step
        if Spring.remaining(after: time) == 0 { self = Settling() }
    }

    /// How far each still is from its place.
    var away: [BoardID: CGVector] {
        let left = Spring.remaining(after: time)
        return start.mapValues { CGVector(dx: $0.dx * left, dy: $0.dy * left) }
    }

    /// All of them, when they go the same way.
    var together: (ids: Set<BoardID>, by: CGVector)? {
        guard fresh.isEmpty, let way = start.first?.value, start.values.allSatisfy({ abs($0.dx - way.dx) < 0.01 && abs($0.dy - way.dy) < 0.01 }) else { return nil }
        let left = Spring.remaining(after: time)
        return (Set(start.keys), CGVector(dx: way.dx * left, dy: way.dy * left))
    }

    /// How strongly a new thing is drawn.
    var strength: CGFloat { 1 - Spring.remaining(after: time) }
}
