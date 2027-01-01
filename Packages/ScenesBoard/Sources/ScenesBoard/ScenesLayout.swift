import CoreGraphics

/// Where the lines go: rows from top to bottom, stops from left to right. Whoever meets goes to the row of the one most people come
/// to, and back to their own after that. Knows nothing of a book.
struct ScenesLayout {
    struct Stop {
        var who: Set<Int>
        /// The story says something of them here, or nobody can tell. They are not away.
        var near: Set<Int> = []
        var chapter: Int
        var isLoose = false
    }

    /// A piece of somebody's line.
    struct Piece: Equatable {
        enum Kind: Equatable {
            case there
            /// So many stops without them.
            case away(Int)
        }
        var kind: Kind
        var points: [CGPoint]
        /// The stops at its ends.
        var from: Int, to: Int
        /// The book goes on without them.
        var ends = false
    }

    let step: CGFloat, pitch: CGFloat
    /// How much thinner lines and stops are than in a short book.
    let thin: CGFloat
    let showsTitles: Bool
    private(set) var x: [CGFloat] = []
    private(set) var pieces: [[Piece]] = []
    let firstRow: CGFloat
    private let stops: [Stop], count: Int, main: Int?, stays: Int

    static let cardSize = CGSize(width: 176, height: 48)
    /// From the edge of the cards to the first stop.
    private static let start: CGFloat = 54

    /// Over this it is said on the line: a fifth of the book, but never less than five nor more than ten.
    static func long(_ count: Int) -> Int { min(10, max(5, Int((Double(count) / 5).rounded(.up)))) }

    init(rows count: Int, main: Int?, stops: [Stop]) {
        (self.count, self.main, self.stops) = (count, main, stops)
        step = min(max(1180 / CGFloat(max(stops.count, 1)), 19), 112)
        thin = min(max(step / 40, 0.62), 1)
        showsTitles = step >= 66
        stays = showsTitles ? 0 : step >= 26 ? 2 : 3
        pitch = showsTitles ? 78 : step >= 26 ? 70 : 64
        firstRow = (showsTitles ? 98 : 34) + 50
        var at = Self.cardSize.width + Self.start
        let between: CGFloat = showsTitles ? 16 : step >= 26 ? 6 : 2
        for (index, stop) in stops.enumerated() {
            if index > 0, stop.isLoose, !stops[index - 1].isLoose { at += 34 } else if index > 0, stop.chapter != stops[index - 1].chapter { at += between }
            x.append(at)
            at += step
        }
        pieces = (0..<count).map(pieces(of:))
    }

    func home(_ row: Int) -> CGFloat { firstRow + CGFloat(row) * pitch }
    var slot: CGFloat { 11 * thin }

    /// Whose row they meet in: the red one's, or that of whoever is there most.
    private func host(_ stop: Stop) -> Int? {
        if let main, stop.who.contains(main) { return main }
        let counts = Dictionary(uniqueKeysWithValues: stop.who.map { one in (one, stops.count { $0.who.contains(one) }) })
        return stop.who.max { (counts[$0]!, $1) < (counts[$1]!, $0) }
    }

    /// Away for so short a while that the line stays beside the others, and doesn't go home and come back.
    private func stays(_ row: Int, _ index: Int) -> Bool {
        guard stays > 0, row != main, !stops[index].who.contains(row), !stops[index].isLoose else { return false }
        guard let before = stops[..<index].lastIndex(where: { $0.who.contains(row) }), let after = stops[index...].firstIndex(where: { $0.who.contains(row) && !$0.isLoose }) else { return false }
        return after - before - 1 <= stays && stops[before].who.count > 1 && stops[after].who.count > 1
    }

    func y(_ row: Int, _ index: Int) -> CGFloat {
        let stop = stops[index]
        if stays(row, index), let host = host(stop) {
            let isAbove = row < host, side = stop.who.count { isAbove ? $0 < host : $0 > host }
            let others = (0..<count).count { stays($0, index) && (isAbove ? $0 < host && $0 >= row : $0 > host && $0 <= row) }
            return home(host) + (isAbove ? -1 : 1) * (CGFloat(side + others) * slot + 5 * thin)
        }
        guard stop.who.contains(row), stop.who.count > 1, let host = host(stop) else { return home(row) }
        return home(host) + CGFloat(stop.who.count { $0 < row } - stop.who.count { $0 < host }) * slot
    }

    /// What is drawn for a stop: around all who are there. Nil where nobody is.
    func frame(of index: Int) -> CGRect? {
        let all = stops[index].who.map { y($0, index) }
        guard let low = all.min(), let high = all.max() else { return nil }
        // With room for the edge.
        let radius = (all.count > 1 ? 8 : 5.5) * thin + 1.25
        return CGRect(x: x[index] - radius, y: low - radius, width: 2 * radius, height: high - low + 2 * radius)
    }

    /// Straight on, then over to the other row in the middle between two stops.
    private func bend(_ points: inout [CGPoint], to: CGPoint) {
        let from = points[points.count - 1], high = abs(to.y - from.y)
        if high > 0.5 {
            let middle = (from.x + to.x) / 2, wide = min(high / 2, max((to.x - from.x) / 2 - 13 * thin, 1))
            points += [CGPoint(x: middle - wide, y: from.y), CGPoint(x: middle + wide, y: to.y)]
        }
        points.append(to)
    }

    private func pieces(of row: Int) -> [Piece] {
        let placed = stops.indices.filter { !stops[$0].isLoose }, here = placed.filter { stops[$0].who.contains(row) }
        var all: [Piece] = []
        if let first = here.first, let last = here.last {
            let there = placed.filter { (first...last).contains($0) && (stops[$0].who.contains(row) || stops[$0].near.contains(row)) }
            var now = Piece(kind: .there, points: [CGPoint(x: x[first], y: y(row, first))], from: first, to: first)
            for (a, b) in zip(there, there.dropFirst()) {
                let to = CGPoint(x: x[b], y: y(row, b))
                if b == a + 1 { bend(&now.points, to: to); now.to = b; continue }
                if (a + 1..<b).allSatisfy({ stays(row, $0) }) {
                    for index in a + 1...b { bend(&now.points, to: CGPoint(x: x[index], y: y(row, index))) }
                    now.to = b
                    continue
                }
                let away = CGPoint(x: x[a + 1], y: home(row)), back = CGPoint(x: x[b - 1], y: home(row))
                bend(&now.points, to: away)
                if b - a - 1 >= Self.long(placed.count) {
                    all.append(now)
                    all.append(Piece(kind: .away(b - a - 1), points: [away, back], from: a, to: b))
                    now = Piece(kind: .there, points: [back], from: b, to: b)
                } else if back != away {
                    now.points.append(back)
                }
                bend(&now.points, to: to)
                now.to = b
            }
            // Named once more after that, it goes on. Where nothing more is said, it stops, unless the book ends there as well.
            let isOver = placed.last.map { stops[last].chapter < stops[$0].chapter } ?? false
            now.ends = isOver && !placed.contains { $0 > last && stops[$0].near.contains(row) }
            if now.ends { now.points.append(CGPoint(x: x[last] + step * 0.42, y: now.points[now.points.count - 1].y)) }
            if now.points.count == 1 { now.points = [CGPoint(x: now.points[0].x - 14, y: now.points[0].y), CGPoint(x: now.points[0].x + 14, y: now.points[0].y)] }
            all.append(now)
        }
        let reach = min(step * 0.32, 24)
        for index in stops.indices where stops[index].isLoose && stops[index].who.contains(row) {
            all.append(Piece(kind: .there, points: [CGPoint(x: x[index] - reach, y: y(row, index)), CGPoint(x: x[index] + reach, y: y(row, index))], from: index, to: index))
        }
        return all
    }
}
