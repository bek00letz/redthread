import CoreGraphics
import Foundation

typealias Direction = BoardWay

extension BoardWay {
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
    /// Headings and marks on the ground, which nobody can take hold of.
    let decorations: Set<Int>
    private let isInOrder: Bool
    private let homes: [CGRect]
    private(set) var frames: [CGRect]
    let threads: [BoardThread]
    /// One for each thread, or nil where an end isn't there.
    private(set) var routes: [Route?]
    private let number: [BoardID: Int]
    private let threadNumber: [BoardID: Int]
    private let tied: [BoardID: [Int]]
    private var away: Set<BoardID> = []

    /// How much room the words of each thread need at actual size.
    private let widths: [CGFloat]
    /// How large words are, where 1 is the usual size.
    var textSize: CGFloat { didSet { if textSize != oldValue { whole = WholeWords() } } }
    /// From here on dashes and small gaps in a thread can be made out.
    static let fine: CGFloat = 0.3
    /// From here on words on the board can be read.
    var readable: CGFloat { 0.62 * textSize }
    /// The threads whose words have no room.
    private(set) var isTight: [Bool]
    /// Threads that are curling up, straightening, or moving their loop.
    private(set) var curls: [Int: Curl] = [:]
    /// Where the loops stood when things last moved.
    private var stands: [Int: Stand] = [:]
    /// Threads that something moved near.
    private var unsettled: Set<Int> = []
    /// Those of them that take another way now.
    private var rerouted: Set<Int> = []
    /// The words as they were seen when things last moved.
    private var said: [Int: Words] = [:]
    private var found = FoundLoops()
    /// The words that are never cut off, and whether something moved since they found their places.
    private var whole = WholeWords(), isWholeOld = true
    /// Those of them that are on their way to another place, and how far off they are.
    private(set) var slides: [Int: Slide] = [:]
    /// Nothing on any thread is on its way.
    var isStill: Bool { curls.isEmpty && slides.isEmpty }

    struct Words: Equatable {
        let middle: CGPoint, width: CGFloat
    }

    private struct Stand {
        let loop: Loop, middle: CGPoint, zoom: CGFloat

        func moved(to new: CGPoint) -> Loop { Loop(foot: CGPoint(x: loop.foot.x + new.x - middle.x, y: loop.foot.y + new.y - middle.y), angle: loop.angle) }
        func isFar(from other: Loop, _ new: CGPoint) -> Bool {
            let here = moved(to: new).foot
            return hypot(here.x - other.foot.x, here.y - other.foot.y) > 4 || abs((loop.angle - other.angle).remainder(dividingBy: 2 * .pi)) > 0.2
        }
    }

    /// - Parameters:
    ///   - width: what the words of a thread need, in one line.
    ///   - old: what was shown until now. A thread that was there goes on from how it looked.
    init(
        things: [(id: BoardID, frame: CGRect)] = [], threads: [BoardThread] = [], decorations: Set<BoardID> = [], isInOrder: Bool = false, textSize: CGFloat = 1, after old: Plan? = nil,
        width: (String) -> CGFloat = { CGFloat($0.count) * 6 }
    ) {
        self.textSize = textSize
        widths = threads.map { $0.label.map(width) ?? 0 }
        isTight = threads.map { _ in false }
        ids = things.map(\.id)
        self.isInOrder = isInOrder
        self.decorations = decorations.isEmpty ? [] : Set(things.indices.filter { decorations.contains(things[$0].id) })
        homes = things.map(\.frame.standardized)
        frames = homes
        self.threads = threads
        // Of two with the same identity the one in front counts.
        number = Dictionary(zip(ids, ids.indices), uniquingKeysWith: { $1 })
        threadNumber = Dictionary(zip(threads.map(\.id), threads.indices), uniquingKeysWith: { $1 })
        var tied: [BoardID: [Int]] = [:]
        for (index, thread) in threads.enumerated() {
            for id in Set(thread.from.things + thread.to.things) { tied[id, default: []].append(index) }
        }
        self.tied = tied
        routes = []
        routes = threads.map(route)
        if let old, old.textSize == textSize {
            let last = threads.map { old.threadNumber[$0.id] }
            whole = old.whole.copy({ was in last.indices.reduce(into: [:]) { now, index in now[index] = last[index].flatMap { was[$0] } } }, homes: last.map { $0.flatMap(old.whole.home) })
            for index in threads.indices { slides[index] = last[index].flatMap { old.slides[$0] } }
        }
        guard let old, old.textSize == textSize else {
            for index in threads.indices where hasWords(index) {
                unsettled.insert(index)
                isTight[index] = lacksRoom(index, isTight: false)
            }
            return
        }
        // What nothing moved near is as it was, so it is neither looked for nor drawn again.
        let before = threads.map { old.threadNumber[$0.id] }
        found = old.found.copy { was in before.indices.reduce(into: [:]) { now, index in if let last = before[index], let one = was[last] { now[index] = one } } }
        for (index, last) in before.enumerated() where hasWords(index) {
            if let last, old.hasWords(last) {
                (isTight[index], stands[index], curls[index], said[index]) = (old.isTight[last], old.stands[last], old.curls[last], old.said[last])
                if old.unsettled.contains(last) || old.threads[last].label != threads[index].label { unsettled.insert(index) }
                if old.routes[last] != routes[index] { rerouted.insert(index) }
            } else {
                unsettled.insert(index)
                isTight[index] = lacksRoom(index, isTight: false)
            }
        }
        let gone = old.ids.indices.filter { number[old.ids[$0]] == nil }.map { old.frames[$0] }
        unsettle(near: gone + ids.indices.flatMap { index in
            guard let last = old.number[ids[index]] else { return [frames[index]] }
            return old.frames[last] == frames[index] ? [] : [old.frames[last], frames[index]]
        })
    }

    /// Words and loops make room for whatever comes near them, and take it back. Which of them look different is found out
    /// when they settle.
    private mutating func unsettle(near moved: [CGRect]) {
        unsettled.formUnion(rerouted)
        guard !moved.isEmpty else { return }
        let far = 2 * found.widest + 8
        for index in threads.indices where hasWords(index) && !unsettled.contains(index) {
            guard let near = routes[index].flatMap({ roomForLabel(index, $0) })?.insetBy(dx: -far, dy: -far) else { continue }
            if moved.contains(where: near.intersects) { unsettled.insert(index) }
        }
    }

    /// Puts some things a way off from where they belong, and everything else at home.
    /// - Parameter sized: the one that is being made larger or smaller, and the room it has now.
    /// - Returns: every part of the board that looks different now.
    @discardableResult
    mutating func place(_ now: [BoardID: CGVector], sized: (id: BoardID, frame: CGRect)? = nil) -> [CGRect] {
        let there = Set(now.keys).union(sized.map { [$0.id] } ?? [])
        guard !(there.isEmpty && away.isEmpty) else { return [] }
        var changed: Set<Int> = [], moved: [CGRect] = []
        for id in away.union(there) {
            guard let index = number[id] else { continue }
            let by = now[id] ?? .zero, own = sized.flatMap { $0.id == id ? $0.frame : nil }, frame = own ?? homes[index].offsetBy(dx: by.dx, dy: by.dy)
            guard frame != frames[index] else { continue }
            moved += [frames[index], frame]
            frames[index] = frame
            changed.formUnion(tied[id] ?? [])
        }
        away = there
        guard !moved.isEmpty else { return [] }
        isWholeOld = true
        var parts = moved
        for index in changed {
            parts += line(index) + spots(index)
            routes[index] = route(threads[index])
            parts += line(index)
        }
        rerouted.formUnion(changed.filter(hasWords))
        unsettle(near: moved)
        return parts
    }

    /// Where the line of a thread is, in short pieces. The room around all of a long one is mostly empty.
    private func line(_ index: Int) -> [CGRect] {
        guard let route = routes[index] else { return [] }
        let around = threads[index].style.width + 8, pieces = max(min(Int(max(route.bounds.width, route.bounds.height) / 400), 8), 1)
        guard pieces > 1 else { return [route.bounds.insetBy(dx: -around, dy: -around)] }
        let way = Way(route.points)
        return (0..<pieces).map { piece in
            // Between two places of a line that hangs or goes round a corner it can reach further than both.
            let places = (0...8).map { way.place(way.length * (CGFloat(piece) + CGFloat($0) / 8) / CGFloat(pieces)).at }
            let xs = places.map(\.x), ys = places.map(\.y), out = around + (threads[index].shape == .angled ? way.length / CGFloat(pieces * 16) : 4)
            return CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!).insetBy(dx: -out, dy: -out)
        }
    }

    /// Where a thread looks different with other words, or with its loop in another place. The rest of its line stays.
    private func spots(_ index: Int) -> [CGRect] {
        spots(index, said[index], found.known(index).compactMap { one in one.one.map { ($0.loop, one.radius) } })
    }

    private func spots(_ index: Int, _ words: Words?, _ loops: [(loop: Loop, radius: CGFloat)]) -> [CGRect] {
        guard let route = routes[index] else { return [] }
        // A picked thread says all its words, larger than the others and beside its loop.
        let wide = widths[index] * 0.85 + 24, least = Loop.radius(zoom: readable, textSize: textSize) * 1.001
        var result = words.map { [CGRect(origin: $0.middle, size: .zero).insetBy(dx: -$0.width / 2 - 16, dy: -24)] } ?? []
        // Dashes, and the gaps where it passes a card, are counted from the start. So after a loop they move a little.
        if !loops.isEmpty || curls[index] != nil, curls[index] != nil || loops.contains(where: { $0.radius < Loop.radius(zoom: Self.fine, textSize: textSize) }) {
            result += threads[index].style.isDashed ? line(index) : passed(byThread: index).map { frames[$0].insetBy(dx: -12, dy: -12) }
        }
        for (loop, radius) in loops + (curls[index].map { [($0.loop(route.middle), least)] } ?? []) {
            let way = Way(route.points), run = (Loop.run + 1) * radius
            let all = CGRect(origin: way.place(way.nearest(to: loop.foot)).at, size: .zero).insetBy(dx: -run, dy: -run).union(loop.bounds(radius))
            result.append(radius <= least ? all.insetBy(dx: -wide, dy: -48) : all.insetBy(dx: -16, dy: -16))
        }
        return result
    }

    /// Where a thread is drawn, with its width and its label.
    func room(ofThread index: Int) -> CGRect? {
        guard let route = routes[index] else { return nil }
        let thread = threads[index], around = thread.style.width + 8
        let line = whole.all(index).reduce(route.bounds.insetBy(dx: -around, dy: -around)) { $0.union($1.rect) }
        return roomForLabel(index, route).map(line.union) ?? line
    }

    /// Everywhere the words of a thread or its loop can be.
    private func roomForLabel(_ index: Int, _ route: Route) -> CGRect? {
        guard hasWords(index) else { return nil }
        return around(index, route).insetBy(dx: -max(widths[index] / 2, widths[index] - 160) - 16, dy: -24)
    }

    /// A thread and what it ties, with room for a loop beside them.
    private func around(_ index: Int, _ route: Route) -> CGRect {
        [threads[index].from, threads[index].to].compactMap { $0.thing.flatMap(frame) }.reduce(route.bounds) { $0.union($1) }.insetBy(dx: -160, dy: -160)
    }

    // MARK: Words on a thread, and the loop where they have no room

    func hasWords(_ index: Int) -> Bool { !threads[index].keepsWords && threads[index].label?.isEmpty == false }

    /// The words of a thread that never cuts them off, and where they are seen at this moment. Nil while the names of those it
    /// ties can't be read either.
    func wholeWords(_ index: Int, zoom: CGFloat) -> WholeWords.One? {
        guard threads[index].keepsWords, var words = wholeWords(zoom)[index] else { return nil }
        if let slide = slides[index] { words.middle = slide.place(words.middle) }
        return words
    }

    private func wholeWords(_ zoom: CGFloat) -> [Int: WholeWords.One] {
        if let known = whole.known(zoom) { return known }
        let found = placeWholeWords(zoom)
        whole.keep(found, zoom)
        return found
    }

    private func placeWholeWords(_ zoom: CGFloat) -> [Int: WholeWords.One] {
        guard threads.contains(where: \.keepsWords) else { return [:] }
        func isRead(_ id: BoardID) -> Bool { frame(of: id).map { Detail(zoom: zoom, shown: CGSize(width: $0.width * zoom, height: $0.height * zoom), textSize: textSize) != .sign } ?? true }
        var lines: [WholeWords.Line] = []
        for (index, thread) in threads.enumerated() where thread.keepsWords {
            guard let route = routes[index] else { continue }
            let isSaid = thread.label?.isEmpty == false && (thread.from.things + thread.to.things).allSatisfy(isRead)
            lines.append(.init(index: index, route: route, width: isSaid ? widths[index] : nil, isAside: thread.style.isDashed))
        }
        return WholeWords.places(for: lines, among: frames, zoom: zoom, textSize: textSize)
    }

    /// Finds their places again after something moved.
    private mutating func settleWholeWords(_ zoom: CGFloat, moves: Bool) -> [CGRect] {
        guard isWholeOld else { return [] }
        isWholeOld = false
        var parts: [CGRect] = []
        let before = whole
        whole = WholeWords()
        // At every size that is still in some picture.
        for size in before.zooms {
            let old = before.known(size) ?? [:], new = placeWholeWords(size)
            whole.keep(new, size)
            for index in Set(old.keys).union(new.keys) where old[index] != new[index] {
                parts += [old[index], new[index]].compactMap { $0?.rect }
                guard moves, size == zoom, let from = old[index], let to = new[index], let was = before.home(index), let route = routes[index] else { continue }
                // It goes along with its line, and only slides to where it stands differently on it.
                let seen = slides[index]?.place(from.middle) ?? from.middle, away = CGVector(dx: seen.x + route.middle.x - was.x - to.middle.x, dy: seen.y + route.middle.y - was.y - to.middle.y)
                if slides[index] != nil || hypot(away.dx, away.dy) * zoom > 6 { slides[index] = Slide(away, after: slides[index]) }
            }
        }
        for index in slides.keys where !moves || whole.known(zoom)?[index] == nil { slides[index] = nil }
        whole.stand(routes.map { $0?.middle })
        return parts
    }

    /// The free stretch between the things on both sides of a thread's middle. Nil where one lies on it.
    private func gap(_ index: Int) -> (low: CGFloat, high: CGFloat)? {
        guard let middle = routes[index]?.middle else { return nil }
        let air: CGFloat = 8
        var low = -CGFloat.infinity, high = CGFloat.infinity
        for frame in frames where frame.minY < middle.y + 9 && frame.maxY > middle.y - 9 {
            if frame.maxX <= middle.x { low = max(low, frame.maxX) } else if frame.minX >= middle.x { high = min(high, frame.minX) } else { return nil }
        }
        return (low + air, high - air)
    }

    /// Whether there is too little room for the words of a thread. Less than half of them says nothing, and neither do two
    /// letters and an ellipsis.
    /// - Parameter isTight: it was so until now. Then they come back a little later than they went, so that nothing flickers
    ///   while a card is moved around the limit.
    private func lacksRoom(_ index: Int, isTight: Bool) -> Bool {
        guard let gap = gap(index) else { return true }
        return gap.high - gap.low < max(widths[index] / 2, min(widths[index], 24)) + (isTight ? 12 : 0)
    }

    /// The words of a thread as they are seen: in its middle, or as near to it as they fit. Where there is less room than they
    /// need, they are cut off at the end.
    /// - Returns: nil where a loop stands for them, or nothing.
    func words(_ index: Int, zoom: CGFloat) -> (middle: CGPoint, width: CGFloat, strength: CGFloat)? {
        guard hasWords(index), zoom >= readable, let words = words(index) else { return nil }
        // They fade while the thread curls up, and come back while it straightens.
        let strength = curls[index].map { max(1 - 2 * $0.amount.value, 0) } ?? (isTight[index] ? 0 : 1)
        return strength > 0 ? (words.middle, words.width, strength) : nil
    }

    private func words(_ index: Int) -> Words? {
        guard let middle = routes[index]?.middle, let gap = gap(index) else { return nil }
        let room = min(widths[index], gap.high - gap.low)
        guard room > 0 else { return nil }
        return Words(middle: CGPoint(x: min(max(middle.x, gap.low + room / 2), gap.high - room / 2), y: middle.y), width: room)
    }

    /// The loop in a thread, and how much of it there is, from 0 to 1.
    /// - Returns: nil for a straight one. Also for one so small, with all it ties, that nobody could pick it.
    func loop(_ index: Int, zoom: CGFloat) -> (loop: Loop, amount: CGFloat)? {
        guard hasWords(index), let route = routes[index] else { return nil }
        if zoom >= readable, let curl = curls[index] { return (curl.loop(route.middle), curl.amount.value) }
        return hasLoop(index, route, zoom) ? foundLoop(index, route, Loop.radius(zoom: zoom, textSize: textSize)).map { ($0.loop, 1) } : nil
    }

    /// The same thread with its loop in it, or nil for a straight one.
    func looped(_ index: Int, zoom: CGFloat) -> (path: CGPath, over: CGPath)? {
        guard hasWords(index), let route = routes[index] else { return nil }
        let radius = Loop.radius(zoom: zoom, textSize: textSize)
        if zoom >= readable, let curl = curls[index] { return route.looped(curl.loop(route.middle), radius: radius, amount: min(max(curl.amount.value, 0), 1)) }
        return hasLoop(index, route, zoom) ? foundLoop(index, route, radius)?.bent : nil
    }

    private func hasLoop(_ index: Int, _ route: Route, _ zoom: CGFloat) -> Bool {
        guard zoom < readable || isTight[index] else { return false }
        let longest = [threads[index].from, threads[index].to].compactMap { $0.thing.flatMap(frame) }.map { max($0.width, $0.height) }.max() ?? 0
        return max(longest, hypot(route.bounds.width, route.bounds.height)) * zoom >= 44
    }

    /// Looking for a free place takes a while, so it is done once, until something moves near it.
    private func foundLoop(_ index: Int, _ route: Route, _ radius: CGFloat) -> FoundLoops.One? {
        let isSettled = !unsettled.contains(index)
        if isSettled, let known = found.known(index, radius) { return known.one }
        let one = placeOfLoop(index, route, radius).map { FoundLoops.One(loop: $0, bent: route.looped($0, radius: radius, amount: 1)) }
        if isSettled { found.keep(one, index, radius) }
        return one
    }

    /// On the thread, as near to its middle as there is room. Where things are too close together, or lie on each other, it is
    /// pulled out from between them, to where nothing covers it.
    private func placeOfLoop(_ index: Int, _ route: Route, _ radius: CGFloat) -> Loop? {
        let around = around(index, route), ends = [threads[index].from.thing, threads[index].to.thing].map { $0.flatMap { number[$0] } }
        // A thread stops short of what it only passes, and so does its loop.
        let wide = around.insetBy(dx: -2 * radius, dy: -2 * radius), near = frames.indices.filter { frames[$0].intersects(wide) }.map { index in
            let air: CGFloat = ends.contains(index) ? -2 : -8
            return frames[index].insetBy(dx: air, dy: air)
        }
        func inTheWay(_ loop: Loop) -> CGRect? {
            let bounds = loop.bounds(radius)
            return near.first { $0.minX < bounds.maxX && $0.maxX > bounds.minX && $0.minY < bounds.maxY && $0.maxY > bounds.minY }
        }
        let way = Way(route.points)
        for at in way.places(from: route.middle, every: max(radius / 2, 2)) {
            let base = way.place(at)
            // Upwards if it can, and to the right of a thread that hangs straight down.
            var up = CGVector(dx: base.way.dy, dy: -base.way.dx)
            if up.dy > 0.01 || abs(up.dy) <= 0.01 && up.dx < 0 { up = CGVector(dx: -up.dx, dy: -up.dy) }
            for up in [up, CGVector(dx: -up.dx, dy: -up.dy)] {
                let loop = Loop(at: base.at, standing: up, lift: Loop.lift * radius)
                if inTheWay(loop) == nil { return loop }
            }
        }
        var best: (loop: Loop, lift: CGFloat)?
        for up in [CGVector(dx: 0, dy: -1), CGVector(dx: 0, dy: 1), CGVector(dx: 1, dy: 0), CGVector(dx: -1, dy: 0)] {
            var lift = Loop.lift * radius
            // Past one thing after the other. Each is passed once.
            for _ in 0...near.count {
                let loop = Loop(at: route.middle, standing: up, lift: lift)
                guard let thing = inTheWay(loop) else {
                    if lift < best?.lift ?? .infinity, around.contains(loop.foot) { best = (loop, lift) }
                    break
                }
                let bounds = loop.bounds(radius)
                lift += 0.01 + (up.dy < 0 ? bounds.maxY - thing.minY : up.dy > 0 ? thing.maxY - bounds.minY : up.dx > 0 ? thing.maxX - bounds.minX : bounds.maxX - thing.minX)
            }
        }
        return best?.loop
    }

    /// Finds out again which words have room, after things moved.
    /// - Parameter moves: whether threads may take a moment to curl up and straighten.
    /// - Returns: every part of the board that looks different now.
    mutating func settleWords(zoom: CGFloat, moves: Bool) -> [CGRect] {
        var parts = settleWholeWords(zoom, moves: moves)
        guard !unsettled.isEmpty else { return parts }
        let moves = moves && zoom >= readable, radius = Loop.radius(zoom: zoom, textSize: textSize), all = unsettled, other = rerouted
        (unsettled, rerouted) = ([], [])
        // A board that was shown before goes on from what it looked like then.
        if !isKnownUniquelyReferenced(&found) { found = found.copy() }
        for index in all {
            guard hasWords(index), let route = routes[index] else { continue }
            let before = said[index], after = words(index), loops = found.forget(index)
            said[index] = after
            let isOther = other.contains(index)
            var changed: [(loop: Loop, radius: CGFloat)] = []
            // At every size that is still in some picture.
            for old in loops {
                let new = foundLoop(index, route, old.radius)?.loop
                if isOther || new != old.one?.loop { changed += [isOther ? nil : old.one?.loop, new].compactMap { $0.map { ($0, old.radius) } } }
            }
            if before != after || isOther { parts += spots(index, before, []) + spots(index, after, []) }
            parts += spots(index, nil, changed)
            let was = isTight[index], old = stands[index]
            isTight[index] = lacksRoom(index, isTight: was)
            let now = isTight[index] && zoom >= readable ? foundLoop(index, route, radius)?.loop : nil
            stands[index] = now.map { Stand(loop: $0, middle: route.middle, zoom: zoom) }
            if was != isTight[index] { parts += spots(index, after, [now, old?.moved(to: route.middle)].compactMap { $0.map { ($0, radius) } }) }
            guard moves else { curls[index] = nil; continue }
            // Many at once are seen as a whole, and nobody follows a single one.
            guard curls[index] == nil, curls.count < 40 else { continue }
            if let old, old.zoom == zoom {
                // It went away, or has to go somewhere else than where the thread takes it.
                if now.map({ old.isFar(from: $0, route.middle) }) ?? true { curls[index] = Curl(old.moved(to: route.middle), amount: 1, middle: route.middle) }
            } else if let now, !was {
                curls[index] = Curl(now, amount: 0, middle: route.middle)
            }
        }
        return parts
    }

    /// - Returns: every part of the board that looks different now.
    mutating func advanceCurls(by step: TimeInterval) -> [CGRect] {
        var parts = seenSliding()
        for index in slides.keys { if slides[index]!.advance(by: step) { slides[index] = nil } }
        parts += seenSliding()
        for (index, curl) in curls {
            parts += spots(index)
            var curl = curl
            let hasArrived = routes[index].map { curl.advance(to: isTight[index] ? stands[index]?.loop : nil, middle: $0.middle, by: step) } ?? true
            curls[index] = hasArrived ? nil : curl
            parts += spots(index)
        }
        return parts
    }

    /// Where words on their way are seen at this moment.
    private func seenSliding() -> [CGRect] {
        slides.flatMap { index, slide in whole.all(index).map { slide.place($0.rect) } }
    }

    /// Everything on its way is there at once.
    mutating func endCurls() -> [CGRect] {
        defer { (curls, slides) = ([:], [:]) }
        return seenSliding() + whole.zooms.flatMap { zoom in slides.keys.compactMap { whole.known(zoom)?[$0]?.rect } } + curls.keys.flatMap { index in spots(index) + spots(index, nil, stands[index].map { [($0.loop, Loop.radius(zoom: $0.zoom, textSize: textSize))] } ?? []) }
    }

    /// The thread whose loop is under the pointer. It is easier to hit than it looks, but what lies there exactly comes first.
    func threadWithLoop(at place: CGPoint, _ camera: Camera) -> BoardID? {
        let there = camera.toBoard(place), radius = Loop.radius(zoom: camera.zoom, textSize: textSize), size = Loop.height / 2 * radius * camera.zoom + 2
        let reach = max(22, size), past = (reach + 4 * size) / camera.zoom
        var best: (id: BoardID, far: CGFloat)?
        for index in threads.indices where hasWords(index) {
            guard let route = routes[index], roomForLabel(index, route)?.insetBy(dx: -past, dy: -past).contains(there) == true,
                  let loop = loop(index, zoom: camera.zoom), loop.amount > 0.5 else { continue }
            let middle = loop.loop.middle(radius), far = hypot(middle.x - there.x, middle.y - there.y) * camera.zoom
            if far <= reach, far < best?.far ?? .infinity { best = (threads[index].id, far) }
        }
        guard let best, best.far <= size || !frames.contains(where: { $0.contains(there) }) else { return nil }
        return best.id
    }

    /// Where a thing or a thread is drawn.
    func room(of id: BoardID) -> CGRect? { frame(of: id) ?? threadNumber[id].flatMap(room) }

    private func route(_ thread: BoardThread) -> Route? {
        func end(_ end: BoardThread.End) -> Route.End? {
            switch end {
            case .thing(let id, let side): number[id].map { Route.End(rect: frames[$0], side: side) }
            case .loose(let place): Route.End(rect: CGRect(origin: place, size: .zero))
            case .knot(let id, _, _):
                // A thread that hangs from one that hangs itself would have no beginning.
                threadNumber[id].map { threads[$0] }.flatMap { $0.hangs ? nil : route($0) }.map { Route.End(rect: CGRect(origin: $0.knot, size: .zero)) }
            }
        }
        guard let from = end(thread.from), let to = end(thread.to) else { return nil }
        return Route(from: from, to: to, thread.shape, way: thread.way)
    }

    func index(of id: BoardID) -> Int? { number[id] }
    func frame(of id: BoardID) -> CGRect? { number[id].map { frames[$0] } }
    func home(of id: BoardID) -> CGRect? { number[id].map { homes[$0] } }
    func thread(_ id: BoardID) -> BoardThread? { threadNumber[id].map { threads[$0] } }
    func number(ofThread id: BoardID) -> Int? { threadNumber[id] }
    func route(of id: BoardID) -> Route? { threadNumber[id].flatMap { routes[$0] } }
    func threads(at id: BoardID) -> [BoardID] { (tied[id] ?? []).filter { routes[$0] != nil }.map { threads[$0].id } }

    /// Everything on the board, or nil when it is empty.
    var bounds: CGRect? {
        let all = frames + zip(threads, routes).compactMap { thread, route in thread.from.thing == nil || thread.to.thing == nil ? route?.bounds : nil }
        return all.first.map { all.dropFirst().reduce($0) { $0.union($1) } }
    }

    /// The same once everything has arrived where it belongs.
    var homeBounds: CGRect? {
        let loose = threads.flatMap { [$0.from, $0.to] }.compactMap { end in if case .loose(let place) = end { CGRect(origin: place, size: .zero) } else { nil } }
        let all = homes + loose
        return all.first.map { all.dropFirst().reduce($0) { $0.union($1) } }
    }

    /// Whether everybody belongs where they did before.
    func standsAs(_ other: Plan) -> Bool { ids == other.ids && homes == other.homes }

    func things(touching rect: CGRect) -> [Int] { frames.indices.filter { frames[$0].intersects(rect) } }

    func threads(touching rect: CGRect) -> [Int] {
        routes.indices.filter { index in
            guard let route = routes[index] else { return false }
            return route.crosses(rect) || roomForLabel(index, route)?.intersects(rect) == true || whole.all(index).contains { $0.rect.intersects(rect) }
        }
    }

    /// Those that have to be drawn in a part of a picture. Their words and loops can be some way off the line.
    func threads(drawnIn rect: CGRect, zoom: CGFloat) -> [Int] {
        routes.indices.filter { index in
            guard let route = routes[index] else { return false }
            if route.crosses(rect) || wholeWords(index, zoom: zoom)?.rect.intersects(rect) == true { return true }
            guard roomForLabel(index, route)?.intersects(rect) == true else { return false }
            let loop = loop(index, zoom: zoom).map { [($0.loop, Loop.radius(zoom: zoom, textSize: textSize))] } ?? []
            let all = CGRect(origin: route.middle, size: .zero).insetBy(dx: -widths[index] * 0.85 - 24, dy: -48)
            return zoom >= readable && all.intersects(rect) || spots(index, words(index), loop).contains { $0.intersects(rect) }
        }
    }

    /// The things a thread runs behind without being tied to them.
    func passed(byThread index: Int) -> [Int] {
        guard let route = routes[index], threads[index].way.isEmpty else { return [] }
        let ends = [threads[index].from.thing, threads[index].to.thing], bounds = route.bounds.insetBy(dx: -1, dy: -1)
        return frames.indices.filter { frames[$0].intersects(bounds) && !ends.contains(ids[$0]) && route.crosses(frames[$0]) }
    }

    /// What is exactly there comes first. Then whatever has less than 44 points around it on the screen, however small it
    /// is drawn.
    func hit(_ place: CGPoint, _ camera: Camera) -> Hit {
        if let id = threadWithLoop(at: place, camera) { return .thread(id) }
        let there = camera.toBoard(place)
        if let index = frames.indices.last(where: { frames[$0].contains(there) && !decorations.contains($0) }) { return .thing(ids[index]) }
        // Beside its line a word is still the line's.
        if let index = threads.indices.last(where: { wholeWords($0, zoom: camera.zoom)?.rect.contains(there) == true }) { return .thread(threads[index].id) }
        let room: CGFloat = 22, reach = room / camera.zoom
        var thread: (id: BoardID, far: CGFloat)?
        for index in threads(touching: CGRect(x: there.x, y: there.y, width: 0, height: 0).insetBy(dx: -reach, dy: -reach)) {
            let far = (routes[index]?.distance(to: there) ?? .infinity) * camera.zoom
            if far <= room, far <= thread?.far ?? .infinity { thread = (threads[index].id, far) }
        }
        if let thread, thread.far <= max(5, (self.thread(thread.id)?.style.width ?? 0) * camera.zoom / 2) { return .thread(thread.id) }
        var nearest: (index: Int, far: CGFloat)?
        for (index, frame) in frames.enumerated() where !decorations.contains(index) {
            let shown = camera.toView(frame), far = hypot(shown.midX - place.x, shown.midY - place.y)
            let isNear = abs(shown.midX - place.x) <= max(shown.width / 2, room) && abs(shown.midY - place.y) <= max(shown.height / 2, room)
            if isNear, far <= nearest?.far ?? .infinity { nearest = (index, far) }
        }
        if let nearest { return .thing(ids[nearest.index]) }
        return thread.map { .thread($0.id) } ?? .ground
    }

    /// Row by row, the way one reads.
    var readingOrder: [BoardID] {
        if isInOrder { return ids.indices.filter { !decorations.contains($0) }.map { ids[$0] } }
        var rows: [(low: CGFloat, things: [Int])] = []
        for index in frames.indices.filter({ !decorations.contains($0) }).sorted(by: { (frames[$0].minY, frames[$0].minX) < (frames[$1].minY, frames[$1].minX) }) {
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

    /// Everything it moves with.
    public var things: [BoardID] {
        switch self {
        case .thing(let id, _): [id]
        case .knot(_, let one, let two): [one, two]
        case .loose: []
        }
    }
}

extension BoardThread {
    /// Whether it hangs from another thread.
    var hangs: Bool { [from, to].contains { if case .knot = $0 { true } else { false } } }

    func isTied(to ids: Set<BoardID>) -> Bool { (from.things + to.things).contains(where: ids.contains) }

    /// Whether a part of it goes along when these move, and another stays. A loose end always does.
    func isCrossing(_ ids: Set<BoardID>) -> Bool {
        isTied(to: ids) && (from.things.isEmpty || to.things.isEmpty || !(from.things + to.things).allSatisfy(ids.contains))
    }
}

/// The loops that were looked for already, by how large they are on the board. A picture of the whole board is kept beside the
/// one in sight, so there is more than one size.
private final class FoundLoops {
    struct One {
        let loop: Loop, bent: (path: CGPath, over: CGPath)
    }
    /// Nil where there is no room for any.
    typealias Known = (radius: CGFloat, one: One?)

    private var sizes: [(radius: CGFloat, loops: [Int: Known])] = []

    /// The largest of them, on the board.
    var widest: CGFloat { sizes.map(\.radius).max() ?? 0 }

    func known(_ index: Int, _ radius: CGFloat) -> Known? { sizes.firstIndex { $0.radius == radius }.flatMap { sizes[$0].loops[index] } }

    func keep(_ one: One?, _ index: Int, _ radius: CGFloat) {
        if let size = sizes.firstIndex(where: { $0.radius == radius }) { return sizes[size].loops[index] = (radius, one) }
        if sizes.count == 3 { sizes.removeFirst() }
        sizes.append((radius, [index: (radius, one)]))
    }

    /// What is known about this thread, at every size.
    func known(_ index: Int) -> [Known] { sizes.indices.compactMap { sizes[$0].loops[index] } }

    /// - Returns: what was known.
    func forget(_ index: Int) -> [Known] { sizes.indices.compactMap { sizes[$0].loops.removeValue(forKey: index) } }

    /// - Parameter moved: gives every thread the number it has now.
    func copy(_ moved: ([Int: Known]) -> [Int: Known] = { $0 }) -> FoundLoops {
        let new = FoundLoops()
        new.sizes = sizes.map { ($0.radius, moved($0.loops)) }
        return new
    }
}
