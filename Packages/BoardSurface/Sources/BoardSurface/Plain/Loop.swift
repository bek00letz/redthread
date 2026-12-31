import CoreGraphics
import Foundation

/// A curl in a thread, where its words have no room. The thread runs in, crosses itself once and runs on, like a string.
struct Loop: Equatable {
    /// Where the thread crosses itself.
    var foot: CGPoint
    /// Which way it stands from there, in radians. Up is a quarter turn back, because places on the board grow downwards.
    var angle: CGFloat

    // All in radii: how far the foot is off the thread, how high and wide the round part is, and how much of the thread runs
    // into it on each side.
    static let lift: CGFloat = 0.35, height: CGFloat = 1.7, width: CGFloat = 1.3, run: CGFloat = 1.6

    /// On the board. On the screen it is never smaller than can be made out.
    static func radius(zoom: CGFloat, textSize: CGFloat) -> CGFloat { 7.5 * max(zoom, textSize) / zoom }

    init(foot: CGPoint, angle: CGFloat) { (self.foot, self.angle) = (foot, angle) }

    init(at place: CGPoint, standing up: CGVector, lift: CGFloat) {
        foot = CGPoint(x: place.x + up.dx * lift, y: place.y + up.dy * lift)
        angle = atan2(up.dy, up.dx)
    }

    var up: CGVector { CGVector(dx: cos(angle), dy: sin(angle)) }

    func middle(_ radius: CGFloat) -> CGPoint {
        CGPoint(x: foot.x + up.dx * Self.height / 2 * radius, y: foot.y + up.dy * Self.height / 2 * radius)
    }

    /// Around the round part.
    func bounds(_ radius: CGFloat) -> CGRect {
        let middle = middle(radius), high = Self.height / 2 * radius, wide = Self.width / 2 * radius
        let x = abs(up.dx) * high + abs(up.dy) * wide, y = abs(up.dy) * high + abs(up.dx) * wide
        return CGRect(x: middle.x - x, y: middle.y - y, width: 2 * x, height: 2 * y)
    }
}

/// A number on a spring that settles without swinging. Where it goes may change at any moment, and it never jumps.
struct Springing: Equatable {
    var value: CGFloat
    private var speed: CGFloat = 0

    init(_ value: CGFloat) { self.value = value }

    mutating func advance(to goal: CGFloat, by step: TimeInterval) {
        let turn = 2 * Double.pi / Spring.duration, off = value - goal, push = speed + turn * off, left = exp(-turn * step)
        value = goal + (off + push * step) * left
        speed = (speed - turn * push * step) * left
    }

    func isNear(_ goal: CGFloat, _ reach: CGFloat) -> Bool { abs(value - goal) < reach && abs(speed) < reach * 20 }
}

/// A loop that is being made or undone, or on its way to a better place.
struct Curl: Equatable {
    /// 0 is a straight thread, and 1 the whole loop.
    private(set) var amount: Springing
    // From the middle of the thread, so that it goes where the thread goes.
    private var x: Springing, y: Springing, angle: Springing

    init(_ loop: Loop, amount: CGFloat, middle: CGPoint) {
        self.amount = Springing(amount)
        (x, y, angle) = (Springing(loop.foot.x - middle.x), Springing(loop.foot.y - middle.y), Springing(loop.angle))
    }

    func loop(_ middle: CGPoint) -> Loop { Loop(foot: CGPoint(x: middle.x + x.value, y: middle.y + y.value), angle: angle.value) }

    /// - Parameter loop: nil when the thread straightens where it is.
    /// - Returns: whether it has arrived.
    mutating func advance(to loop: Loop?, middle: CGPoint, by step: TimeInterval) -> Bool {
        let goal: CGFloat = loop == nil ? 0 : 1
        amount.advance(to: goal, by: step)
        guard let loop else { return amount.isNear(0, 0.01) }
        let there = (x: loop.foot.x - middle.x, y: loop.foot.y - middle.y)
        // The shorter way round.
        let turn = (loop.angle - angle.value).remainder(dividingBy: 2 * .pi) + angle.value
        x.advance(to: there.x, by: step)
        y.advance(to: there.y, by: step)
        angle.advance(to: turn, by: step)
        return amount.isNear(1, 0.01) && x.isNear(there.x, 0.2) && y.isNear(there.y, 0.2) && angle.isNear(turn, 0.02)
    }
}

/// A thread in straight pieces, measured along it from its start.
struct Way {
    private var pieces: [(from: CGPoint, to: CGPoint, at: CGFloat, length: CGFloat)] = []
    private(set) var length: CGFloat = 0
    let start: CGPoint

    init(_ points: [CGPoint]) {
        start = points.first ?? .zero
        for (a, b) in zip(points, points.dropFirst()) {
            let piece = hypot(b.x - a.x, b.y - a.y)
            guard piece > 0 else { continue }
            pieces.append((a, b, length, piece))
            length += piece
        }
    }

    init(_ path: CGPath) {
        var points: [CGPoint] = []
        path.flattened(threshold: 0.1).applyWithBlock { element in
            if [.moveToPoint, .addLineToPoint].contains(element.pointee.type) { points.append(element.pointee.points[0]) }
        }
        self.init(points)
    }

    /// A place on it, and which way it goes there.
    func place(_ at: CGFloat) -> (at: CGPoint, way: CGVector) {
        guard let piece = pieces.last(where: { $0.at <= at }) ?? pieces.first else { return (start, CGVector(dx: 1, dy: 0)) }
        let part = min(max((at - piece.at) / piece.length, 0), 1), way = CGVector(dx: piece.to.x - piece.from.x, dy: piece.to.y - piece.from.y)
        return (CGPoint(x: piece.from.x + way.dx * part, y: piece.from.y + way.dy * part), CGVector(dx: way.dx / piece.length, dy: way.dy / piece.length))
    }

    /// How far along it comes closest to a place.
    func nearest(to place: CGPoint) -> CGFloat {
        var best: (at: CGFloat, far: CGFloat) = (0, .infinity)
        for piece in pieces {
            let way = CGVector(dx: piece.to.x - piece.from.x, dy: piece.to.y - piece.from.y)
            let part = min(max(((place.x - piece.from.x) * way.dx + (place.y - piece.from.y) * way.dy) / (piece.length * piece.length), 0), 1)
            let far = hypot(piece.from.x + way.dx * part - place.x, piece.from.y + way.dy * part - place.y)
            if far < best.far { best = (piece.at + part * piece.length, far) }
        }
        return best.at
    }

    /// Places from the one nearest to the middle towards both ends.
    func places(from middle: CGPoint, every step: CGFloat) -> some Sequence<CGFloat> {
        // However long a thread is, this many are near enough to each other.
        let from = nearest(to: middle), step = max(step, length / 400)
        // One after the other, because the first ones usually do.
        return (0...2 * max(Int(length / step), 1)).lazy.map { from + CGFloat(($0 + 1) / 2) * ($0.isMultiple(of: 2) ? -step : step) }.filter { [length] in (0...length).contains($0) }
    }

    /// The corners strictly between two places.
    fileprivate func corners(_ range: Range<CGFloat>) -> [CGPoint] { pieces.dropFirst().filter { $0.at > range.lowerBound && $0.at < range.upperBound }.map(\.from) }
}

extension Route {
    /// The same thread with a loop in it, in one line.
    /// - Parameters:
    ///   - radius: of a whole loop, on the board.
    ///   - amount: from 0, where it is straight, to 1.
    /// - Returns: `over` is the short stretch that lies on top where it crosses itself.
    func looped(_ loop: Loop, radius: CGFloat, amount: CGFloat) -> (path: CGPath, over: CGPath) {
        let way = Way(self.path), at = way.nearest(to: loop.foot), base = way.place(at), radius = radius * amount
        let foot = CGPoint(x: base.at.x + (loop.foot.x - base.at.x) * amount, y: base.at.y + (loop.foot.y - base.at.y) * amount)
        let before = min(Loop.run * radius, at), after = min(Loop.run * radius, way.length - at)
        let a = way.place(at - before), b = way.place(at + after), up = loop.up
        // It is entered in the direction of the thread, so it never doubles back on itself.
        var side = CGVector(dx: -up.dy, dy: up.dx)
        if side.dx * base.way.dx + side.dy * base.way.dy < 0 { side = CGVector(dx: -side.dx, dy: -side.dy) }
        func from(_ place: CGPoint, _ across: CGFloat, _ high: CGFloat) -> CGPoint {
            CGPoint(x: place.x + (side.dx * across + up.dx * high) * radius, y: place.y + (side.dy * across + up.dy * high) * radius)
        }
        // A single curve that leaves its foot and comes back to it reaches three quarters as high as its handles, and its
        // width is 0.577 of how far they are to the side.
        let high = Loop.height / 0.75, wide = Loop.width / 0.577, soft: CGFloat = 0.35
        let into = Bend(a.at, CGPoint(x: a.at.x + a.way.dx * before * 0.6, y: a.at.y + a.way.dy * before * 0.6), from(foot, -soft, -soft), foot)
        let round = Bend(foot, from(foot, wide, high), from(foot, -wide, high), foot)
        let out = Bend(foot, from(foot, soft, -soft), CGPoint(x: b.at.x - b.way.dx * after * 0.6, y: b.at.y - b.way.dy * after * 0.6), b.at)
        let path = CGMutablePath()
        path.move(to: way.start)
        for corner in way.corners(0..<at - before) { path.addLine(to: corner) }
        path.addLine(to: a.at)
        for bend in [into, round, out] { path.addCurve(to: bend.d, control1: bend.b, control2: bend.c) }
        for corner in way.corners(min(at + after, way.length)..<way.length) { path.addLine(to: corner) }
        path.addLine(to: way.place(way.length).at)
        let over = CGMutablePath()
        // Only just past the crossing. Pulled out from between two cards both strands run close together, and this one would
        // wipe out the other.
        let last = Way(round.points), first = Way(out.points), reach = 0.5 * radius
        over.addLines(between: (0...4).map { last.place(last.length - reach * CGFloat(4 - $0) / 4).at } + (1...4).map { first.place(reach * CGFloat($0) / 4).at })
        return (path, over)
    }
}

/// One curve with its two handles.
private struct Bend {
    let a: CGPoint, b: CGPoint, c: CGPoint, d: CGPoint
    init(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint) { (self.a, self.b, self.c, self.d) = (a, b, c, d) }

    var points: [CGPoint] { (0...24).map { place(CGFloat($0) / 24) } }

    func place(_ t: CGFloat) -> CGPoint {
        let s = 1 - t, parts = [s * s * s, 3 * s * s * t, 3 * s * t * t, t * t * t]
        return CGPoint(x: parts[0] * a.x + parts[1] * b.x + parts[2] * c.x + parts[3] * d.x, y: parts[0] * a.y + parts[1] * b.y + parts[2] * c.y + parts[3] * d.y)
    }
}
