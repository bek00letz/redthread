import CoreGraphics

/// Where someone looks at a board, and how far in. The owner keeps it and gives it back the next time.
/// It holds for a window of any size.
public struct BoardViewport: Hashable, Codable, Sendable {
    /// The point of the board in the middle of the view.
    public var center: CGPoint
    /// 1 is actual size, with the usual size of text.
    public var zoom: CGFloat

    public init(center: CGPoint, zoom: CGFloat) {
        self.center = center
        self.zoom = zoom
    }

    /// Not from a damaged file.
    var isSound: Bool { center.x.isFinite && center.y.isFinite && zoom.isFinite && zoom > 0 }
}

/// How far in and out it goes.
struct ZoomLimits: Equatable {
    var lowest: CGFloat = 0.1
    /// Where words have the size the author chose for text. Larger text is seen from closer by, so cards, the room between
    /// them and the words on them grow together, and nothing is cut off or pushed aside.
    let actual: CGFloat
    var highest: CGFloat { 4 * actual }

    init(actual: CGFloat = 1) { self.actual = actual }

    static let steps: [CGFloat] = [0.1, 0.17, 0.25, 0.33, 0.5, 0.67, 0.8, 1, 1.25, 1.5, 2, 3, 4]

    func clamp(_ zoom: CGFloat) -> CGFloat { min(max(zoom, lowest), highest) }

    /// Past a limit it gives a little, and less and less.
    func soften(_ zoom: CGFloat) -> CGFloat {
        let limit = clamp(zoom)
        guard zoom != limit, zoom > 0 else { return limit }
        let past = log(zoom / limit), most: CGFloat = 0.25
        return limit * exp(past / (1 + abs(past) / most))
    }

    /// The next step from here, for the keyboard.
    func next(from zoom: CGFloat, isCloser: Bool) -> CGFloat {
        // From 99.9% the next step isn't 100%.
        let next = isCloser ? Self.steps.first { $0 * actual > zoom * 1.02 } : Self.steps.last { $0 * actual < zoom / 1.02 }
        return clamp(next.map { $0 * actual } ?? (isCloser ? highest : lowest))
    }
}

/// Room around the board that something else covers, such as a toolbar.
struct Margins: Equatable {
    var top: CGFloat = 0, left: CGFloat = 0, bottom: CGFloat = 0, right: CGFloat = 0
}

/// Turns places on the board into places in the view, and back.
struct Camera: Equatable {
    var viewport = BoardViewport(center: .zero, zoom: 1)
    var size = CGSize.zero

    var zoom: CGFloat { viewport.zoom }

    func toView(_ point: CGPoint) -> CGPoint {
        CGPoint(x: (point.x - viewport.center.x) * zoom + size.width / 2, y: (point.y - viewport.center.y) * zoom + size.height / 2)
    }

    func toView(_ rect: CGRect) -> CGRect {
        CGRect(origin: toView(rect.origin), size: CGSize(width: rect.width * zoom, height: rect.height * zoom))
    }

    func toBoard(_ point: CGPoint) -> CGPoint {
        CGPoint(x: (point.x - size.width / 2) / zoom + viewport.center.x, y: (point.y - size.height / 2) / zoom + viewport.center.y)
    }

    var visible: CGRect {
        CGRect(origin: toBoard(.zero), size: CGSize(width: size.width / zoom, height: size.height / zoom))
    }

    /// The part of the board that nothing else covers.
    func visibleFree(_ margins: Margins) -> CGRect {
        CGRect(origin: toBoard(CGPoint(x: margins.left, y: margins.top)), size: CGSize(
            width: max(size.width - margins.left - margins.right, 0) / zoom, height: max(size.height - margins.top - margins.bottom, 0) / zoom
        ))
    }

    /// Whether it has room between what covers the view, as large as it is seen now.
    func isRoomy(for rect: CGRect, _ margins: Margins, around: CGFloat = 24) -> Bool {
        let free = visibleFree(margins).size
        return rect.width + 2 * around / zoom <= free.width && rect.height + 2 * around / zoom <= free.height
    }

    /// Closer or further, with what is under the pointer staying there.
    func zoomed(to zoom: CGFloat, at place: CGPoint) -> BoardViewport {
        let still = toBoard(place)
        return BoardViewport(
            center: CGPoint(x: still.x - (place.x - size.width / 2) / zoom, y: still.y - (place.y - size.height / 2) / zoom), zoom: zoom
        )
    }

    /// Everything in sight.
    /// - Parameter actual: never closer than this.
    func fitting(_ rect: CGRect, actual: CGFloat = 1, margins: Margins = Margins(), around: CGFloat = 40) -> BoardViewport {
        let width = max(size.width - margins.left - margins.right - 2 * around, 40)
        let height = max(size.height - margins.top - margins.bottom - 2 * around, 40)
        let zoom = min(actual, width / max(rect.width, 1), height / max(rect.height, 1))
        return BoardViewport(
            center: CGPoint(
                x: rect.midX + (margins.right - margins.left) / 2 / zoom, y: rect.midY + (margins.bottom - margins.top) / 2 / zoom
            ),
            zoom: zoom
        )
    }

    /// Everything in sight, unless it would be too small to read. Then the beginning of it, at the top and on the left.
    func beginning(_ rect: CGRect, least: CGFloat, actual: CGFloat = 1, margins: Margins = Margins(), around: CGFloat = 40) -> BoardViewport {
        var all = fitting(rect, actual: actual, margins: margins, around: around)
        guard all.zoom < least else { return all }
        let across = size.width - margins.left - margins.right - 2 * around, down = size.height - margins.top - margins.bottom - 2 * around
        all.center = CGPoint(x: rect.midX + (margins.right - margins.left) / 2 / least, y: rect.midY + (margins.bottom - margins.top) / 2 / least)
        if rect.width * least > across { all.center.x = rect.minX + (size.width / 2 - margins.left - around) / least }
        if rect.height * least > down { all.center.y = rect.minY + (size.height / 2 - margins.top - around) / least }
        all.zoom = least
        return all
    }

    /// The shortest way to bring something into sight. Where it is already, nothing moves.
    func revealing(_ rect: CGRect, margins: Margins = Margins(), around: CGFloat = 24) -> BoardViewport {
        let there = toView(rect)
        func way(_ low: CGFloat, _ high: CGFloat, _ from: CGFloat, _ to: CGFloat) -> CGFloat {
            if high - low > to - from { return (low + high) / 2 - (from + to) / 2 }
            return low < from ? low - from : high > to ? high - to : 0
        }
        var result = viewport
        result.center.x += way(there.minX, there.maxX, margins.left + around, size.width - margins.right - around) / zoom
        result.center.y += way(there.minY, there.maxY, margins.top + around, size.height - margins.bottom - around) / zoom
        return result
    }

    /// Never past the end of the board. What is smaller than the view stands in the middle of it.
    func held(in extent: CGRect) -> BoardViewport {
        func hold(_ center: CGFloat, _ shown: CGFloat, _ from: CGFloat, _ to: CGFloat) -> CGFloat {
            shown >= to - from ? (from + to) / 2 : min(max(center, from + shown / 2), to - shown / 2)
        }
        let shown = visible.size
        return BoardViewport(center: CGPoint(
            x: hold(viewport.center.x, shown.width, extent.minX, extent.maxX), y: hold(viewport.center.y, shown.height, extent.minY, extent.maxY)
        ), zoom: zoom)
    }

    /// How far the board goes: everything on it, with room to put more on every side.
    static func extent(of things: CGRect?, in size: CGSize) -> CGRect {
        let things = things ?? CGRect(x: 0, y: 0, width: 0, height: 0)
        return things.insetBy(dx: -max(size.width * 0.8, 200), dy: -max(size.height * 0.8, 200))
    }
}

/// Something dragged to the edge of the view pulls the board along, faster the closer it is.
enum EdgePull {
    static let zone: CGFloat = 40
    static let fastest: CGFloat = 900

    /// In points of the view for every second.
    static func speed(at place: CGPoint, in size: CGSize) -> CGVector {
        func pull(_ place: CGFloat, _ length: CGFloat) -> CGFloat {
            // In a tiny view the middle still rests.
            let zone = min(zone, length / 4)
            guard zone > 0 else { return 0 }
            let depth = place < zone ? (place - zone) / zone : place > length - zone ? (place - length + zone) / zone : 0
            let held = min(max(depth, -1), 1)
            return held * abs(held) * fastest
        }
        return CGVector(dx: pull(place.x, size.width), dy: pull(place.y, size.height))
    }
}
