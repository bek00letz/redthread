import CoreGraphics

/// The way a thread takes, in points of the board.
struct Route: Equatable {
    let path: CGPath
    /// The same way in short straight pieces.
    let points: [CGPoint]
    let bounds: CGRect

    /// One end: a thing, or a point without a size.
    struct End: Equatable {
        var rect: CGRect
        var side: BoardSide?
    }

    /// - Parameter way: the corners it goes round, if whoever shows it knows them.
    init(from start: End, to end: End, _ shape: BoardThread.Shape, way: [CGPoint] = []) {
        let path = CGMutablePath()
        switch shape {
        case _ where !way.isEmpty:
            func middle(_ end: End) -> CGPoint { CGPoint(x: end.rect.midX, y: end.rect.midY) }
            points = [middle(start)] + way + [middle(end)]
            path.addRound(points)
        case .straight, .curved:
            let a = Self.leave(start, towards: end), b = Self.leave(end, towards: start)
            path.move(to: a)
            if shape == .straight {
                path.addLine(to: b)
                points = [a, b]
            } else {
                // It hangs, so what goes straight down stays straight.
                let dip = min(abs(b.x - a.x) * 0.12, 48)
                let low = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 + 2 * dip)
                path.addQuadCurve(to: b, control: low)
                points = (0...16).map { step in
                    let t = CGFloat(step) / 16, s = 1 - t
                    return CGPoint(x: s * s * a.x + 2 * s * t * low.x + t * t * b.x, y: s * s * a.y + 2 * s * t * low.y + t * t * b.y)
                }
            }
        case .angled:
            points = Self.corners(start, end)
            path.addRound(points)
        }
        self.path = path
        middle = Self.middle(points, shape)
        let end = points[points.count - 1], before = points[points.count - 2], far = Self.length(before, end)
        if shape == .angled, points.count > 2, far > 0 {
            let part = min(Self.beforeEnd / far, 0.5)
            knot = CGPoint(x: end.x + (before.x - end.x) * part, y: end.y + (before.y - end.y) * part)
        } else {
            knot = middle
        }
        let xs = points.map(\.x), ys = points.map(\.y)
        bounds = CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
    }

    func distance(to place: CGPoint) -> CGFloat {
        zip(points, points.dropFirst()).map { a, b in
            let way = CGPoint(x: b.x - a.x, y: b.y - a.y), length = way.x * way.x + way.y * way.y
            let part = length == 0 ? 0 : min(max(((place.x - a.x) * way.x + (place.y - a.y) * way.y) / length, 0), 1)
            return hypot(place.x - a.x - way.x * part, place.y - a.y - way.y * part)
        }.min() ?? .infinity
    }

    /// Whether any of it lies in there. A long thread goes past much that it never touches.
    func crosses(_ rect: CGRect) -> Bool {
        // A line straight across has no height, and to Core Graphics nothing touches what is empty.
        guard bounds.maxX >= rect.minX, bounds.minX <= rect.maxX, bounds.maxY >= rect.minY, bounds.minY <= rect.maxY else { return false }
        return zip(points, points.dropFirst()).contains { a, b in
            var from: CGFloat = 0, to: CGFloat = 1
            for (start, way, low, high) in [(a.x, b.x - a.x, rect.minX, rect.maxX), (a.y, b.y - a.y, rect.minY, rect.maxY)] {
                if way == 0 {
                    if start < low || start > high { return false }
                } else {
                    let one = (low - start) / way, two = (high - start) / way
                    from = max(from, min(one, two))
                    to = min(to, max(one, two))
                }
            }
            return from <= to
        }
    }

    /// Where a label stands: halfway along, or in the middle of the longest piece where there are corners.
    let middle: CGPoint

    /// Where others hang from it: in its middle, and where it has corners, shortly before its end.
    let knot: CGPoint
    /// How far a knot is from the end of a thread with corners.
    static let beforeEnd: CGFloat = 46

    private static func middle(_ points: [CGPoint], _ shape: BoardThread.Shape) -> CGPoint {
        guard shape == .angled else {
            if points.count.isMultiple(of: 2) {
                let a = points[points.count / 2 - 1], b = points[points.count / 2]
                return CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            }
            return points[points.count / 2]
        }
        // Of two as long as each other, the first.
        var best = (points[0], points[0])
        for piece in zip(points, points.dropFirst()) where length(piece.0, piece.1) > length(best.0, best.1) + 0.01 { best = piece }
        return CGPoint(x: (best.0.x + best.1.x) / 2, y: (best.0.y + best.1.y) / 2)
    }

    private static func length(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(b.x - a.x, b.y - a.y) }

    private static func middle(of side: BoardSide, _ rect: CGRect) -> CGPoint {
        switch side {
        case .top: CGPoint(x: rect.midX, y: rect.minY)
        case .bottom: CGPoint(x: rect.midX, y: rect.maxY)
        case .left: CGPoint(x: rect.minX, y: rect.midY)
        case .right: CGPoint(x: rect.maxX, y: rect.midY)
        }
    }

    /// Where the line from middle to middle crosses the edge.
    private static func leave(_ end: End, towards other: End) -> CGPoint {
        if let side = end.side { return middle(of: side, end.rect) }
        let rect = end.rect, goal = other.side.map { middle(of: $0, other.rect) } ?? CGPoint(x: other.rect.midX, y: other.rect.midY)
        let way = CGPoint(x: goal.x - rect.midX, y: goal.y - rect.midY)
        guard way != .zero else { return CGPoint(x: rect.midX, y: rect.midY) }
        let part = min(way.x == 0 ? .infinity : rect.width / 2 / abs(way.x), way.y == 0 ? .infinity : rect.height / 2 / abs(way.y), 1)
        return CGPoint(x: rect.midX + way.x * part, y: rect.midY + way.y * part)
    }

    /// The side that faces the other end, across the wider gap.
    private static func facing(_ rect: CGRect, _ other: CGRect) -> BoardSide {
        let across = max(other.minX - rect.maxX, rect.minX - other.maxX), down = max(other.minY - rect.maxY, rect.minY - other.maxY)
        return down >= across ? (other.midY >= rect.midY ? .bottom : .top) : (other.midX >= rect.midX ? .right : .left)
    }

    private static func out(_ side: BoardSide) -> CGPoint {
        switch side {
        case .top: CGPoint(x: 0, y: -1)
        case .bottom: CGPoint(x: 0, y: 1)
        case .left: CGPoint(x: -1, y: 0)
        case .right: CGPoint(x: 1, y: 0)
        }
    }

    /// Across and down only. It leaves each thing straight out of its side and never runs back through it.
    private static func corners(_ start: End, _ end: End) -> [CGPoint] {
        let one = start.side ?? facing(start.rect, end.rect), two = end.side ?? facing(end.rect, start.rect)
        let a = middle(of: one, start.rect), b = middle(of: two, end.rect), stub: CGFloat = 20
        let outA = out(one), outB = out(two), isUpA = outA.x == 0, isUpB = outB.x == 0
        var points = [a]
        // How far the other end lies ahead of each side.
        let ahead = (b.x - a.x) * outA.x + (b.y - a.y) * outA.y, aheadB = (a.x - b.x) * outB.x + (a.y - b.y) * outB.y
        if isUpA == isUpB, outA != outB, ahead >= 0 {
            let half = isUpA ? (a.y + b.y) / 2 : (a.x + b.x) / 2
            points += isUpA ? [CGPoint(x: a.x, y: half), CGPoint(x: b.x, y: half)] : [CGPoint(x: half, y: a.y), CGPoint(x: half, y: b.y)]
        } else if isUpA != isUpB, ahead >= 0, aheadB >= 0 {
            points.append(isUpA ? CGPoint(x: a.x, y: b.y) : CGPoint(x: b.x, y: a.y))
        } else if outA == outB {
            // Out past both, across, and back in.
            if isUpA {
                let far = outA.y > 0 ? max(a.y, b.y) + stub : min(a.y, b.y) - stub
                points += [CGPoint(x: a.x, y: far), CGPoint(x: b.x, y: far)]
            } else {
                let far = outA.x > 0 ? max(a.x, b.x) + stub : min(a.x, b.x) - stub
                points += [CGPoint(x: far, y: a.y), CGPoint(x: far, y: b.y)]
            }
        } else {
            let c = CGPoint(x: a.x + outA.x * stub, y: a.y + outA.y * stub), d = CGPoint(x: b.x + outB.x * stub, y: b.y + outB.y * stub)
            points.append(c)
            if isUpA == isUpB {
                let half = isUpA ? (c.x + d.x) / 2 : (c.y + d.y) / 2
                points += isUpA ? [CGPoint(x: half, y: c.y), CGPoint(x: half, y: d.y)] : [CGPoint(x: c.x, y: half), CGPoint(x: d.x, y: half)]
            } else {
                points.append(isUpA ? CGPoint(x: d.x, y: c.y) : CGPoint(x: c.x, y: d.y))
            }
            points.append(d)
        }
        points.append(b)
        // Without the corners that aren't any.
        var clean: [CGPoint] = []
        for point in points where clean.last.map({ length($0, point) > 0.01 }) ?? true {
            if clean.count > 1 {
                let p = clean[clean.count - 2], q = clean[clean.count - 1]
                if (abs(p.x - q.x) < 0.01 && abs(q.x - point.x) < 0.01) || (abs(p.y - q.y) < 0.01 && abs(q.y - point.y) < 0.01) { clean.removeLast() }
            }
            clean.append(point)
        }
        return clean.count > 1 ? clean : [a, b]
    }
}

extension CGMutablePath {
    /// Straight from one to the next, with every corner rounded.
    fileprivate func addRound(_ points: [CGPoint]) {
        move(to: points[0])
        for index in points.indices.dropFirst().dropLast() {
            let before = points[index - 1], here = points[index], after = points[index + 1]
            let radius = min(14, hypot(here.x - before.x, here.y - before.y) / 2, hypot(after.x - here.x, after.y - here.y) / 2)
            addArc(tangent1End: here, tangent2End: after, radius: radius)
        }
        addLine(to: points[points.count - 1])
    }
}

extension Route {
    /// Which stretches of the way lie in any of these, measured along it from the start. In order, and never overlapping.
    /// - Parameter bent: the same thread with a loop in it.
    func stretches(in rects: [CGRect], of bent: CGPath? = nil) -> [ClosedRange<CGFloat>] {
        var found: [ClosedRange<CGFloat>] = [], passed: CGFloat = 0, here = CGPoint.zero
        (bent ?? path).flattened(threshold: 0.5).applyWithBlock { element in
            let next = element.pointee.points[0]
            defer { here = next }
            guard element.pointee.type == .addLineToPoint else { return }
            let length = hypot(next.x - here.x, next.y - here.y)
            for rect in rects {
                if let part = Self.part(from: here, to: next, in: rect) { found.append(passed + part.lowerBound * length...passed + part.upperBound * length) }
            }
            passed += length
        }
        var joined: [ClosedRange<CGFloat>] = []
        for part in found.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if let last = joined.last, part.lowerBound <= last.upperBound + 0.01 {
                joined[joined.count - 1] = last.lowerBound...max(last.upperBound, part.upperBound)
            } else {
                joined.append(part)
            }
        }
        return joined
    }

    /// Which part of a straight line is in there, where 0 is its start and 1 its end.
    private static func part(from a: CGPoint, to b: CGPoint, in rect: CGRect) -> ClosedRange<CGFloat>? {
        var low: CGFloat = 0, high: CGFloat = 1
        for (from, way, least, most) in [(a.x, b.x - a.x, rect.minX, rect.maxX), (a.y, b.y - a.y, rect.minY, rect.maxY)] {
            if way == 0 {
                if from < least || from > most { return nil }
                continue
            }
            let one = (least - from) / way, other = (most - from) / way
            low = max(low, min(one, other))
            high = min(high, max(one, other))
        }
        return low < high ? low...high : nil
    }
}

/// How a line is broken: drawn, left out, drawn, and so on.
struct Dashes: Equatable {
    private(set) var lengths: [CGFloat] = []

    /// - Parameter dash: how the line is broken anyway, drawn first. Empty for one that isn't.
    /// - Parameter length: of the line, or more. The pattern would start again after its end.
    init(leaving gaps: [ClosedRange<CGFloat>], dash: [CGFloat], length: CGFloat) {
        guard !gaps.isEmpty else { lengths = dash; return }
        var place: CGFloat = 0
        for gap in gaps {
            var drawn = max(gap.lowerBound - place, 0)
            if dash.count == 2 {
                // As many whole dashes as there is room for, and what is left becomes part of the gap.
                while drawn > dash[0] + dash[1] {
                    lengths += dash
                    drawn -= dash[0] + dash[1]
                }
                let last = min(drawn, dash[0])
                lengths += [last, drawn - last + gap.upperBound - gap.lowerBound]
            } else {
                lengths += [drawn, gap.upperBound - gap.lowerBound]
            }
            place = gap.upperBound
        }
        if dash.count == 2 {
            while place < length {
                lengths += dash
                place += dash[0] + dash[1]
            }
        } else {
            lengths += [max(length - place, 1), 0]
        }
    }
}
