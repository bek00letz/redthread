import CoreGraphics
import Foundation

/// The words of threads that never cut them off: where they stand at each zoom, once that was found out.
final class WholeWords {
    struct One: Equatable {
        /// On the board.
        var middle: CGPoint
        /// With the ground around them that keeps lines away.
        let size: CGSize
        /// How large they are on the screen, where 1 is actual size.
        let scale: CGFloat

        var rect: CGRect { CGRect(x: middle.x - size.width / 2, y: middle.y - size.height / 2, width: size.width, height: size.height) }
    }

    struct Line {
        let index: Int, route: Route
        /// Of its words at actual size. Nil when it has none, or they aren't said now.
        let width: CGFloat?
        /// It is seen only now and then, so it makes way for the others, and they don't move for it.
        let isAside: Bool
    }

    /// Words are never smaller than this on the screen, or they would be there and nobody could read them.
    static let least: CGFloat = 0.82
    /// Around words at actual size: beside them, and above and below together with their own height.
    static let edge: CGFloat = 5, height: CGFloat = 16.5

    private var sizes: [(zoom: CGFloat, words: [Int: One])] = []
    /// The middles of all threads when the places were found.
    private var homes: [CGPoint?] = []

    var zooms: [CGFloat] { sizes.map(\.zoom) }
    func known(_ zoom: CGFloat) -> [Int: One]? { sizes.first { $0.zoom == zoom }?.words }
    func all(_ index: Int) -> [One] { sizes.compactMap { $0.words[index] } }
    func home(_ index: Int) -> CGPoint? { homes.indices.contains(index) ? homes[index] : nil }
    func stand(_ middles: [CGPoint?]) { homes = middles }

    func keep(_ words: [Int: One], _ zoom: CGFloat) {
        if sizes.count == 3 { sizes.removeFirst() }
        sizes.append((zoom, words))
    }

    /// - Parameters:
    ///   - moved: gives every thread the number it has now.
    ///   - homes: in that order.
    func copy(_ moved: ([Int: One]) -> [Int: One], homes: [CGPoint?]) -> WholeWords {
        let new = WholeWords()
        new.homes = homes
        new.sizes = sizes.map { ($0.zoom, moved($0.words)) }
        return new
    }

    // MARK: Finding places

    /// On its own line, as near to the middle as there is room, and otherwise above or below it. Never on a card and never on
    /// other words. On another line only when everywhere else is farther away.
    static func places(for lines: [Line], among things: [CGRect], zoom: CGFloat, textSize: CGFloat) -> [Int: One] {
        let scale = max(zoom, least * textSize), large = scale / zoom, air = 3 * large
        var result: [Int: One] = [:], taken: [CGRect] = []
        for isAside in [false, true] {
            let others = lines.filter { isAside || !$0.isAside }
            for line in lines where line.isAside == isAside {
                guard let width = line.width else { continue }
                let size = CGSize(width: (width + 2 * edge) * large, height: height * large)
                let place = place(line, size, air, things, taken, others.filter { $0.index != line.index }.map(\.route))
                let one = One(middle: place, size: size, scale: scale)
                result[line.index] = one
                taken.append(one.rect)
            }
        }
        return result
    }

    private static func place(_ line: Line, _ size: CGSize, _ air: CGFloat, _ things: [CGRect], _ taken: [CGRect], _ lines: [Route]) -> CGPoint {
        let around = line.route.bounds.insetBy(dx: -size.width - 3 * size.height, dy: -8 * size.height)
        let walls = things.map { $0.insetBy(dx: -air, dy: -air) } + taken
        let near = walls.filter { $0.intersects(around) }, crossing = lines.filter { $0.bounds.insetBy(dx: -1, dy: -1).intersects(around) }
        func rect(_ middle: CGPoint) -> CGRect { CGRect(x: middle.x - size.width / 2, y: middle.y - size.height / 2, width: size.width, height: size.height) }
        var best: (place: CGPoint, cost: CGFloat)?
        func offer(_ place: CGPoint, _ cost: CGFloat) {
            guard cost < best?.cost ?? .infinity else { return }
            let rect = rect(place), all = cost + 2 * size.height * CGFloat(crossing.count { $0.crosses(rect) })
            if all < best?.cost ?? .infinity { best = (place, all) }
        }
        let way = Way(line.route.points)
        for at in way.places(from: line.route.middle, every: size.height / 2) {
            let base = way.place(at).at, far = hypot(base.x - line.route.middle.x, base.y - line.route.middle.y)
            if let best, far >= best.cost { break }
            let here = rect(base)
            guard near.contains(where: here.intersects) else { offer(base, far); continue }
            for isUp in [true, false] {
                var middle = CGPoint(x: base.x, y: base.y + (isUp ? -1 : 1) * (size.height / 2 + air))
                // Past one after the other. Each is passed once.
                for _ in 0...walls.count {
                    let there = rect(middle), all = around.contains(there) ? near : walls
                    guard let wall = all.first(where: there.intersects) else {
                        offer(middle, far + size.height + abs(middle.y - base.y))
                        break
                    }
                    middle.y = (isUp ? wall.minY - size.height / 2 : wall.maxY + size.height / 2) + (isUp ? -0.01 : 0.01)
                }
            }
        }
        return best?.place ?? line.route.middle
    }
}

/// Words on their way to where they stand now.
struct Slide: Equatable {
    private var x: Springing, y: Springing

    /// - Parameter old: they were on their way already, and go on without a jolt.
    init(_ away: CGVector, after old: Slide?) {
        (x, y) = (old?.x ?? Springing(away.dx), old?.y ?? Springing(away.dy))
        (x.value, y.value) = (away.dx, away.dy)
    }

    func place(_ home: CGPoint) -> CGPoint { CGPoint(x: home.x + x.value, y: home.y + y.value) }
    func place(_ home: CGRect) -> CGRect { home.offsetBy(dx: x.value, dy: y.value) }

    /// - Returns: whether they have arrived.
    mutating func advance(by step: TimeInterval) -> Bool {
        x.advance(to: 0, by: step)
        y.advance(to: 0, by: step)
        return x.isNear(0, 0.2) && y.isNear(0, 0.2)
    }
}
