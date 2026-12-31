import CoreGraphics

enum Direction: CaseIterable {
    case left, right, up, down

    var way: CGVector {
        switch self {
        case .left: CGVector(dx: -1, dy: 0)
        case .right: CGVector(dx: 1, dy: 0)
        case .up: CGVector(dx: 0, dy: -1)
        case .down: CGVector(dx: 0, dy: 1)
        }
    }
}

/// What is under the pointer.
enum Hit: Equatable {
    case thing(BoardID)
    case thread(BoardID)
    case ground
}

/// Where everything is at this moment, also while it moves, and what is where.
struct Plan {
    let ids: [BoardID]
    private let homes: [CGRect]
    private(set) var frames: [CGRect]
    let threads: [BoardThread]
    /// One for each thread, or nil where an end isn't there.
    private(set) var routes: [Route?]
    private let number: [BoardID: Int]
    private let threadNumber: [BoardID: Int]
    private let tied: [BoardID: [Int]]
    private var away: Set<BoardID> = []

    init(things: [(id: BoardID, frame: CGRect)] = [], threads: [BoardThread] = []) {
        ids = things.map(\.id)
        homes = things.map(\.frame.standardized)
        frames = homes
        self.threads = threads
        // Of two with the same identity the one in front counts.
        number = Dictionary(zip(ids, ids.indices), uniquingKeysWith: { $1 })
        threadNumber = Dictionary(zip(threads.map(\.id), threads.indices), uniquingKeysWith: { $1 })
        var tied: [BoardID: [Int]] = [:]
        for (index, thread) in threads.enumerated() {
            for id in Set([thread.from.thing, thread.to.thing].compactMap(\.self)) { tied[id, default: []].append(index) }
        }
        self.tied = tied
        routes = []
        routes = threads.map(route)
    }

    /// Puts some things a way off from where they belong, and everything else at home.
    /// - Returns: every part of the board that looks different now.
    @discardableResult
    mutating func place(_ now: [BoardID: CGVector]) -> [CGRect] {
        guard !(now.isEmpty && away.isEmpty) else { return [] }
        var changed: Set<Int> = [], parts: [CGRect] = []
        for id in away.union(now.keys) {
            guard let index = number[id] else { continue }
            let by = now[id] ?? .zero, frame = homes[index].offsetBy(dx: by.dx, dy: by.dy)
            guard frame != frames[index] else { continue }
            parts += [frames[index], frame]
            frames[index] = frame
            changed.formUnion(tied[id] ?? [])
        }
        away = Set(now.keys)
        for index in changed {
            parts += [room(ofThread: index)].compactMap(\.self)
            routes[index] = route(threads[index])
            parts += [room(ofThread: index)].compactMap(\.self)
        }
        // Words make room for whatever comes near them, and take it back.
        let labels = threads.indices.filter { !changed.contains($0) }.compactMap { index in routes[index].flatMap { roomForLabel(index, $0) } }
        return parts + labels.filter { label in parts.contains(where: label.intersects) }
    }

    /// Where a thread is drawn, with its width and its label.
    func room(ofThread index: Int) -> CGRect? {
        guard let route = routes[index] else { return nil }
        let thread = threads[index], around = thread.style.width + 8
        let line = route.bounds.insetBy(dx: -around, dy: -around)
        return roomForLabel(index, route).map(line.union) ?? line
    }

    private func roomForLabel(_ index: Int, _ route: Route) -> CGRect? {
        guard let label = threads[index].label, !label.isEmpty else { return nil }
        // Wider than any letters of that size, and twice that, because the words may stand beside the middle.
        let width = 2 * (CGFloat(label.count) * 12 + 16)
        return CGRect(x: route.middle.x - width / 2, y: route.middle.y - 12, width: width, height: 24)
    }

    /// Where the words of a thread stand between the things around them: in its middle, or as near to it as they fit. Where
    /// there is less room than they need, they get what there is.
    /// - Parameter width: what the words need.
    /// - Returns: nil where there is no room to say anything.
    func placeOfLabel(_ index: Int, width: CGFloat) -> (middle: CGFloat, width: CGFloat)? {
        guard let route = routes[index] else { return nil }
        let middle = route.middle, air: CGFloat = 8
        var low = -CGFloat.infinity, high = CGFloat.infinity
        for frame in frames where frame.minY < middle.y + 9 && frame.maxY > middle.y - 9 {
            if frame.maxX <= middle.x { low = max(low, frame.maxX) } else if frame.minX >= middle.x { high = min(high, frame.minX) } else { return nil }
        }
        let room = min(width, high - low - 2 * air)
        // Two letters and an ellipsis say less than nothing.
        guard room >= min(width, 24) else { return nil }
        return (min(max(middle.x, low + air + room / 2), high - air - room / 2), room)
    }

    /// Where a thing or a thread is drawn.
    func room(of id: BoardID) -> CGRect? { frame(of: id) ?? threadNumber[id].flatMap(room) }

    private func route(_ thread: BoardThread) -> Route? {
        func end(_ end: BoardThread.End) -> Route.End? {
            switch end {
            case .thing(let id, let side): number[id].map { Route.End(rect: frames[$0], side: side) }
            case .loose(let place): Route.End(rect: CGRect(origin: place, size: .zero))
            }
        }
        guard let from = end(thread.from), let to = end(thread.to) else { return nil }
        return Route(from: from, to: to, thread.shape)
    }

    func index(of id: BoardID) -> Int? { number[id] }
    func frame(of id: BoardID) -> CGRect? { number[id].map { frames[$0] } }
    func home(of id: BoardID) -> CGRect? { number[id].map { homes[$0] } }
    func thread(_ id: BoardID) -> BoardThread? { threadNumber[id].map { threads[$0] } }
    func route(of id: BoardID) -> Route? { threadNumber[id].flatMap { routes[$0] } }
    func threads(at id: BoardID) -> [BoardID] { (tied[id] ?? []).filter { routes[$0] != nil }.map { threads[$0].id } }

    /// Everything on the board, or nil when it is empty.
    var bounds: CGRect? {
        let all = frames + zip(threads, routes).compactMap { thread, route in thread.from.thing == nil || thread.to.thing == nil ? route?.bounds : nil }
        return all.first.map { all.dropFirst().reduce($0) { $0.union($1) } }
    }

    func things(touching rect: CGRect) -> [Int] { frames.indices.filter { frames[$0].intersects(rect) } }

    func threads(touching rect: CGRect) -> [Int] {
        routes.indices.filter { index in
            guard let route = routes[index] else { return false }
            return route.crosses(rect) || roomForLabel(index, route)?.intersects(rect) == true
        }
    }

    /// The things a thread runs behind without being tied to them.
    func passed(byThread index: Int) -> [Int] {
        guard let route = routes[index] else { return [] }
        let ends = [threads[index].from.thing, threads[index].to.thing], bounds = route.bounds.insetBy(dx: -1, dy: -1)
        return frames.indices.filter { frames[$0].intersects(bounds) && !ends.contains(ids[$0]) && route.crosses(frames[$0]) }
    }

    /// What is exactly there comes first. Then whatever has less than 44 points around it on the screen, however small it
    /// is drawn.
    func hit(_ place: CGPoint, _ camera: Camera) -> Hit {
        let there = camera.toBoard(place)
        if let index = frames.lastIndex(where: { $0.contains(there) }) { return .thing(ids[index]) }
        let room: CGFloat = 22, reach = room / camera.zoom
        var thread: (id: BoardID, far: CGFloat)?
        for index in threads(touching: CGRect(x: there.x, y: there.y, width: 0, height: 0).insetBy(dx: -reach, dy: -reach)) {
            let far = (routes[index]?.distance(to: there) ?? .infinity) * camera.zoom
            if far <= room, far <= thread?.far ?? .infinity { thread = (threads[index].id, far) }
        }
        if let thread, thread.far <= max(5, (self.thread(thread.id)?.style.width ?? 0) * camera.zoom / 2) { return .thread(thread.id) }
        var nearest: (index: Int, far: CGFloat)?
        for (index, frame) in frames.enumerated() {
            let shown = camera.toView(frame), far = hypot(shown.midX - place.x, shown.midY - place.y)
            let isNear = abs(shown.midX - place.x) <= max(shown.width / 2, room) && abs(shown.midY - place.y) <= max(shown.height / 2, room)
            if isNear, far <= nearest?.far ?? .infinity { nearest = (index, far) }
        }
        if let nearest { return .thing(ids[nearest.index]) }
        return thread.map { .thread($0.id) } ?? .ground
    }

    /// Row by row, the way one reads.
    var readingOrder: [BoardID] {
        var rows: [(low: CGFloat, things: [Int])] = []
        for index in frames.indices.sorted(by: { (frames[$0].minY, frames[$0].minX) < (frames[$1].minY, frames[$1].minX) }) {
            if let row = rows.last, frames[index].midY < row.low {
                rows[rows.count - 1].things.append(index)
            } else {
                rows.append((frames[index].maxY, [index]))
            }
        }
        return rows.flatMap { $0.things.sorted { frames[$0].minX < frames[$1].minX } }.map { ids[$0] }
    }

    /// The next thing that way: near, and more or less straight ahead.
    func neighbor(of id: BoardID, _ direction: Direction) -> BoardID? {
        guard let here = frame(of: id) else { return nil }
        var best: (id: BoardID, far: CGFloat)?
        for (other, frame) in zip(ids, frames) where other != id {
            let x = frame.midX - here.midX, y = frame.midY - here.midY, way = direction.way
            let ahead = x * way.dx + y * way.dy, aside = abs(x * way.dy) + abs(y * way.dx)
            guard ahead > 1, aside <= ahead * 2 else { continue }
            if ahead + 2 * aside < best?.far ?? .infinity { best = (other, ahead + 2 * aside) }
        }
        return best?.id
    }

    func nearest(to place: CGPoint) -> BoardID? {
        zip(ids, frames).min { hypot($0.1.midX - place.x, $0.1.midY - place.y) < hypot($1.1.midX - place.x, $1.1.midY - place.y) }?.0
    }
}

extension BoardThread.End {
    var thing: BoardID? {
        if case .thing(let id, _) = self { id } else { nil }
    }
}

extension BoardThread {
    private func ends(in ids: Set<BoardID>) -> Int { [from.thing, to.thing].count { $0.map(ids.contains) ?? false } }

    func isTied(to ids: Set<BoardID>) -> Bool { ends(in: ids) > 0 }

    /// Whether one end goes along when these move, and the other stays. Also when that one is loose.
    func isCrossing(_ ids: Set<BoardID>) -> Bool { ends(in: ids) == 1 }
}
