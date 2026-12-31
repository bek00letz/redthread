import CoreGraphics

/// A line that shows what something lines up with.
struct Guide: Equatable {
    /// Upright: `position` is across, and it runs down from `from` to `to`.
    var isUpright: Bool
    var position: CGFloat
    var from: CGFloat
    var to: CGFloat
}

/// A little help with lining things up: edges with the same edges, middles with middles.
struct Alignment: Equatable {
    var shift = CGVector.zero
    var guides: [Guide] = []

    /// How close it has to be before it helps, in points of the board. A hand that is on its way somewhere isn't held.
    /// - Parameter speed: of the hand, in points of the view for every second.
    static func reach(zoom: CGFloat, speed: CGFloat) -> CGFloat {
        let slow: CGFloat = 120, fast: CGFloat = 480
        return 5 / zoom * min(max((fast - speed) / (fast - slow), 0), 1)
    }

    static func help(_ moving: CGRect, among others: [CGRect], reach: CGFloat) -> Alignment {
        guard reach > 0, !others.isEmpty else { return Alignment() }
        var result = Alignment()
        result.shift.dx = shift(lines(moving.minX, moving.maxX), others.map { lines($0.minX, $0.maxX) }, reach)
        result.shift.dy = shift(lines(moving.minY, moving.maxY), others.map { lines($0.minY, $0.maxY) }, reach)
        result.guides = guides(moving.offsetBy(dx: result.shift.dx, dy: result.shift.dy), others)
        return result
    }

    private static func lines(_ low: CGFloat, _ high: CGFloat) -> [CGFloat] { [low, (low + high) / 2, high] }

    private static func shift(_ own: [CGFloat], _ others: [[CGFloat]], _ reach: CGFloat) -> CGFloat {
        var best: CGFloat?
        for other in others {
            for (mine, its) in zip(own, other) where abs(its - mine) <= min(reach, abs(best ?? reach)) { best = its - mine }
        }
        return best ?? 0
    }

    /// One line for each edge that lines up, as long as everything on it.
    private static func guides(_ moving: CGRect, _ others: [CGRect]) -> [Guide] {
        var found: [Guide] = []
        for isUpright in [true, false] {
            func across(_ rect: CGRect) -> [CGFloat] { isUpright ? lines(rect.minX, rect.maxX) : lines(rect.minY, rect.maxY) }
            func along(_ rect: CGRect) -> (CGFloat, CGFloat) { isUpright ? (rect.minY, rect.maxY) : (rect.minX, rect.maxX) }
            let own = across(moving), length = along(moving)
            var here: [Guide] = []
            for line in 0..<3 {
                var guide = Guide(isUpright: isUpright, position: own[line], from: length.0, to: length.1), isShared = false
                for other in others where abs(across(other)[line] - own[line]) < 0.01 {
                    isShared = true
                    guide.from = min(guide.from, along(other).0)
                    guide.to = max(guide.to, along(other).1)
                }
                if isShared { here.append(guide) }
            }
            // Between cards of one size all three line up. One line says the same with less, and at the edge it doesn't run
            // through their words.
            if here.count == 3 { here = [here[0]] }
            found += here
        }
        return found
    }
}
