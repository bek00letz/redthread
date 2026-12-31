import CoreGraphics

/// Finds room for something new. Nothing that lies there already is moved for it.
public enum FreeSpot {
    public static let gap: CGFloat = 16

    /// - Parameters:
    ///   - wanted: where its middle would be best.
    ///   - sight: what the author sees. A spot out of sight is only taken if there is none in it.
    /// - Returns: its upper left corner.
    public static func corner(for size: CGSize, near wanted: CGPoint, among taken: [CGRect], in sight: CGRect? = nil) -> CGPoint {
        let first = CGPoint(x: wanted.x - size.width / 2, y: wanted.y - size.height / 2)
        func isFree(_ corner: CGPoint) -> Bool {
            let room = CGRect(origin: corner, size: size).insetBy(dx: -gap, dy: -gap)
            return !taken.contains { $0.intersects(room) }
        }
        func isInSight(_ corner: CGPoint) -> Bool { sight?.contains(CGRect(origin: corner, size: size)) ?? true }
        var outside: CGPoint?
        // Around the wanted spot, further and further away. It ends beyond everything that lies there, where it is always free.
        let step: CGFloat = 24, all = taken.reduce(CGRect(origin: first, size: size)) { $0.union($1) }
        let last = Int((all.width + all.height + size.width + size.height) / step) + 2
        for ring in 0...last {
            var best: CGPoint?, shortest = CGFloat.infinity
            func look(_ x: Int, _ y: Int) {
                let corner = CGPoint(x: first.x + CGFloat(x) * step, y: first.y + CGFloat(y) * step), way = hypot(CGFloat(x), CGFloat(y))
                guard way < shortest, isFree(corner) else { return }
                if isInSight(corner) { (best, shortest) = (corner, way) } else if outside == nil { outside = corner }
            }
            if ring == 0 { look(0, 0) } else {
                for side in -ring...ring { look(side, ring); look(ring, side); look(side, -ring); look(-ring, side) }
            }
            if let best { return best }
            // Everything further away is out of sight as well.
            if let sight, let outside, CGFloat(ring) * step > max(sight.width, sight.height) { return outside }
        }
        return outside ?? first
    }
}
