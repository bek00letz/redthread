import CoreGraphics
import Foundation
import Testing
@testable import BoardSurface


@Suite("Looking at the board")
struct CameraTests {
    let camera = Camera(viewport: BoardViewport(center: CGPoint(x: 300, y: -120), zoom: 0.8), size: CGSize(width: 1000, height: 600))

    private func plan(_ gap: CGFloat, _ more: [(id: BoardID, frame: CGRect)] = [], after old: Plan? = nil) -> Plan {
        let ends: [(id: BoardID, frame: CGRect)] = [("one", CGRect(x: 0, y: 0, width: 100, height: 50)), ("two", CGRect(x: 100 + gap, y: 0, width: 100, height: 50))]
        return Plan(things: ends + more, threads: [BoardThread("a", from: .thing("one"), to: .thing("two"), shape: .straight, label: "the same night")], after: old) { _ in 80 }
    }

    @Test("The words of a thread stand between the things around them, as many as there is room for, down to half of them")
    func labels() {
        func words(_ plan: Plan) -> [CGFloat]? { plan.words(0, zoom: 1).map { [$0.middle.x, $0.width, $0.strength] } }
        #expect(words(plan(300)) == [250, 80, 1])
        #expect(words(plan(60)) == [130, 44, 1])
        #expect(words(plan(54)) == nil && words(plan(30)) == nil)
        // Something beside the middle moves them, something on it hides them, something above it doesn't matter.
        #expect(words(plan(300, [("three", CGRect(x: 260, y: 10, width: 20, height: 30))])) == [212, 80, 1])
        #expect(words(plan(300, [("three", CGRect(x: 240, y: 10, width: 20, height: 30))])) == nil)
        #expect(words(plan(300, [("three", CGRect(x: 240, y: -40, width: 20, height: 30))])) == [250, 80, 1])
        // What comes near them is drawn again with them.
        var moving = plan(300, [("three", CGRect(x: 240, y: 200, width: 20, height: 30))])
        _ = moving.settleWords(zoom: 1, moves: false)
        #expect((moving.place(["three": CGVector(dx: 40, dy: -190)]) + moving.settleWords(zoom: 1, moves: false)).contains { $0.contains(CGPoint(x: 250, y: 25)) && $0.width > 80 })
    }

    @Test("Where the words have no room there is a loop, never under anything, however close things are")
    func loops() throws {
        #expect(plan(300).loop(0, zoom: 1) == nil && plan(60).loop(0, zoom: 1) == nil)
        let radius = Loop.radius(zoom: 1, textSize: 1)
        for gap: CGFloat in [50, 30, 16, 8, 2, 0, -20, -60] {
            let plan = plan(gap), loop = try #require(plan.loop(0, zoom: 1), "\(gap)")
            #expect(loop.amount == 1 && !plan.frames.contains { $0.intersects(loop.loop.bounds(radius)) }, "\(gap)")
        }
        // On the thread while it fits between them, and pulled out above or below when it doesn't.
        #expect(try #require(plan(50).loop(0, zoom: 1)).loop.foot.x == 125)
        let out = try #require(plan(4).loop(0, zoom: 1)).loop.bounds(radius)
        #expect(out.maxY <= 0 || out.minY >= 50)
        // From further away the words can't be read, until nobody could pick the thread either.
        #expect(plan(300).words(0, zoom: 0.5) == nil && plan(300).loop(0, zoom: 0.5) != nil && plan(300).loop(0, zoom: 0.1) == nil)
        #expect(Plan(things: [("one", CGRect(x: 0, y: 0, width: 100, height: 50))], threads: [BoardThread("a", from: .thing("one"), to: .loose(.zero))]).loop(0, zoom: 0.5) == nil, "Nothing is written there")
        // Easy to hit, and what lies there comes first.
        var camera = Camera()
        camera.size = CGSize(width: 600, height: 400)
        camera.viewport = BoardViewport(center: CGPoint(x: 125, y: 25), zoom: 1)
        let close = plan(50), middle = camera.toView(try #require(close.loop(0, zoom: 1)).loop.middle(radius))
        #expect(close.hit(middle, camera) == .thread("a") && close.hit(CGPoint(x: middle.x, y: middle.y - 18), camera) == .thread("a"))
        #expect(close.hit(CGPoint(x: middle.x - 40, y: middle.y), camera) == .thing("one"))
    }

    @Test("A loop is one line that goes on from where the thread was, and half of one is half as large")
    func bending() throws {
        let plan = plan(50), route = try #require(plan.routes[0]), loop = try #require(plan.loop(0, zoom: 1)).loop, radius = Loop.radius(zoom: 1, textSize: 1)
        let whole = route.looped(loop, radius: radius, amount: 1), half = route.looped(loop, radius: radius, amount: 0.5), none = route.looped(loop, radius: radius, amount: 0)
        var starts = 0
        whole.path.applyWithBlock { if $0.pointee.type == .moveToPoint { starts += 1 } }
        #expect(starts == 1)
        let way = Way(whole.path)
        #expect(way.start == route.points[0] && isNear(way.place(way.length).at.x, 150, 0.01) && way.length > Way(route.path).length + 2 * radius)
        let high = whole.path.boundingBoxOfPath.height, less = half.path.boundingBoxOfPath.height
        #expect(high > 1.8 * radius && high < 2.4 * radius && isNear(less, high / 2, 1) && none.path.boundingBoxOfPath.height < 0.01)
        #expect(hypot(whole.over.boundingBoxOfPath.midX - loop.foot.x, whole.over.boundingBoxOfPath.midY - loop.foot.y) < radius / 2)
    }

    @Test("A loop that was found is remembered, and never where something came near it")
    func remembered() {
        func things(_ moved: CGVector = .zero) -> [(id: BoardID, frame: CGRect)] {
            (0..<30).map { index in
                let home = CGRect(x: CGFloat(index % 6) * 230, y: CGFloat(index / 6) * 130 + CGFloat(index % 5) * 9, width: 160, height: 70)
                return (BoardID("\(index)"), index == 14 ? home.offsetBy(dx: moved.dx, dy: moved.dy) : home)
            }
        }
        let threads = (0..<30).map { BoardThread(BoardID("t\($0)"), from: .thing(BoardID("\($0)")), to: .thing(BoardID("\(($0 * 7 + 1) % 30)")), label: "the last summer") }
        let zooms: [CGFloat] = [0.45, 0.2]
        var plan = Plan(things: things(), threads: threads)
        _ = plan.settleWords(zoom: zooms[0], moves: false)
        var changes = 0
        for step in 0...40 {
            let before = zooms.map { zoom in threads.indices.map { plan.loop($0, zoom: zoom)?.loop } }
            let way = CGVector(dx: CGFloat(step) * 17 - 300, dy: CGFloat(step % 7) * 20 - 60)
            var parts = plan.place(["14": way])
            parts += plan.settleWords(zoom: zooms[0], moves: false)
            let fresh = Plan(things: things(way), threads: threads)
            for (zoom, before) in zip(zooms, before) {
                for index in threads.indices {
                    let loop = plan.loop(index, zoom: zoom)?.loop
                    #expect(loop == fresh.loop(index, zoom: zoom)?.loop)
                    guard loop != before[index] else { continue }
                    changes += 1
                    let radius = Loop.radius(zoom: zoom, textSize: 1)
                    for one in [loop, before[index]].compactMap(\.self) { #expect(parts.contains { $0.intersects(one.bounds(radius)) }, "It is drawn again") }
                }
            }
        }
        #expect(changes > 20)
    }

    @Test("Words that come back wait a little, curl up and straighten on a spring, and never flicker at the limit")
    func curling() {
        var plan = plan(60)
        _ = plan.settleWords(zoom: 1, moves: true)
        func close(by way: CGFloat, moves: Bool = true) { plan.place(["two": CGVector(dx: -way, dy: 0)]); _ = plan.settleWords(zoom: 1, moves: moves) }
        #expect(!plan.isTight[0] && plan.curls.isEmpty)
        close(by: 5)
        #expect(plan.isTight[0] && plan.curls.count == 1 && plan.loop(0, zoom: 1)?.amount == 0 && plan.words(0, zoom: 1)?.strength == 1)
        _ = plan.advanceCurls(by: 0.08)
        #expect((0.1..<0.95).contains(plan.loop(0, zoom: 1)?.amount ?? 0))
        // A hand that trembles around the limit changes nothing.
        for way: CGFloat in [3, 5, 2, 6] { close(by: way); #expect(plan.isTight[0]) }
        for _ in 0..<30 { _ = plan.advanceCurls(by: 0.05) }
        #expect(plan.curls.isEmpty && plan.loop(0, zoom: 1)?.amount == 1 && plan.words(0, zoom: 1) == nil)
        close(by: -10)
        #expect(!plan.isTight[0] && plan.loop(0, zoom: 1)?.amount == 1, "It starts from what is seen")
        for _ in 0..<30 { _ = plan.advanceCurls(by: 0.05) }
        #expect(plan.loop(0, zoom: 1) == nil && plan.words(0, zoom: 1)?.strength == 1)
        close(by: 5, moves: false)
        #expect(plan.curls.isEmpty && plan.loop(0, zoom: 1)?.amount == 1, "Without movement it is there at once")
        // What is shown again goes on from how it looked.
        #expect(self.plan(62, after: plan).isTight[0] && !self.plan(62).isTight[0])
    }

    @Test("Words that are never cut off stand on their line, or above or below it, at every zoom at which names can be read, and nowhere else")
    func wholeWords() throws {
        let labels: [String: CGFloat] = ["siblings": 44, "brother and sister": 92, "engaged, and sister or cousin?": 158], size = BoardCard.sizeWithoutKind
        func plan(_ gap: CGFloat, _ down: CGFloat, _ label: String, _ textSize: CGFloat, _ shape: BoardThread.Shape) -> Plan {
            // Two that are tied, with others all around them.
            var things: [(id: BoardID, frame: CGRect)] = [("one", CGRect(origin: .zero, size: size)), ("two", CGRect(origin: CGPoint(x: size.width + gap, y: down), size: size))]
            for (index, y) in [-100, 100, 200].enumerated() { for x in 0..<3 { things.append((BoardID("\(index) \(x)"), CGRect(origin: CGPoint(x: CGFloat(x) * 300, y: CGFloat(y) + max(down, 0) * (y > 0 ? 1 : 0)), size: size))) } }
            let threads = [
                BoardThread("a", from: .thing("one"), to: .thing("two"), shape: shape, style: .family, label: label, keepsWords: true),
                BoardThread("b", from: .thing("one"), to: .thing("0 1"), shape: .straight, style: .family, label: label, keepsWords: true),
            ]
            return Plan(things: things, threads: threads, textSize: textSize) { labels[$0]! }
        }
        var beside = 0
        for (label, width) in labels {
            for textSize: CGFloat in [1, 1.6] {
                for (gap, down): (CGFloat, CGFloat) in [(116, 0), (300, 0), (20, 0), (0, 0), (-60, 90), (116, 100)] {
                    for shape in [BoardThread.Shape.straight, .curved, .angled] {
                        let plan = plan(gap, down, label, textSize, shape)
                        for zoom in stride(from: 0.1, through: 2.2, by: 0.15) {
                            let isRead = Detail(zoom: zoom, shown: CGSize(width: size.width * zoom, height: size.height * zoom), textSize: textSize) != .sign
                            let all = plan.threads.indices.compactMap { plan.wholeWords($0, zoom: zoom) }
                            #expect(all.count == (isRead ? 2 : 0), "\(label), \(zoom)")
                            #expect(plan.words(0, zoom: zoom) == nil && plan.loop(0, zoom: zoom) == nil)
                            for words in all {
                                #expect(words.rect.width * zoom >= width * words.scale && words.scale >= max(zoom, 0.8 * textSize), "Whole, and large enough to read")
                                #expect(!plan.frames.contains { $0.intersects(words.rect) }, "\(label), \(gap), \(zoom)")
                                let far = try #require(plan.routes[0]).distance(to: words.middle), other = try #require(plan.routes[1]).distance(to: words.middle)
                                if min(far, other) > 1 { beside += 1 }
                                #expect(min(far, other) * zoom < 160 * max(textSize, zoom), "\(min(far, other) * zoom) from its line")
                            }
                            if all.count == 2 { #expect(!all[0].rect.intersects(all[1].rect)) }
                        }
                    }
                }
            }
        }
        #expect(beside > 50)
        // With room they are in the middle of their line, and a click on them is one on the line, also beside it.
        #expect(plan(116, 0, "siblings", 1, .straight).wholeWords(0, zoom: 1)?.middle == CGPoint(x: size.width + 58, y: 29))
        let tight = plan(20, 0, "siblings", 1, .straight), words = try #require(tight.wholeWords(0, zoom: 1))
        #expect((words.rect.maxY < 0 || words.rect.minY > size.height) && abs(words.middle.x - size.width - 10) < 20, "Close to it, above or below")
        let camera = Camera(viewport: BoardViewport(center: .zero, zoom: 1), size: CGSize(width: 900, height: 700))
        #expect(tight.hit(camera.toView(CGPoint(x: words.rect.minX + 3, y: words.middle.y)), camera) == .thread("a"))
    }

    @Test("Words that find another place slide there, and every place they were at is drawn again")
    func sliding() throws {
        func things(_ x: CGFloat) -> [(id: BoardID, frame: CGRect)] { [("one", CGRect(x: 0, y: 0, width: 184, height: 58)), ("two", CGRect(x: x, y: 0, width: 184, height: 58))] }
        let threads = [BoardThread("a", from: .thing("one"), to: .thing("two"), shape: .straight, label: "siblings", keepsWords: true)]
        var plan = Plan(things: things(300), threads: threads) { _ in 44 }
        let start = try #require(plan.wholeWords(0, zoom: 1))
        _ = plan.settleWords(zoom: 1, moves: true)
        // Along with its line it doesn't slide.
        _ = plan.place(["two": CGVector(dx: 20, dy: 0)])
        _ = plan.settleWords(zoom: 1, moves: true)
        #expect(plan.isStill && plan.wholeWords(0, zoom: 1)?.middle.x == start.middle.x + 10)
        var parts = plan.place(["two": CGVector(dx: -90, dy: 0)]) + plan.settleWords(zoom: 1, moves: true)
        let goal = try #require(Plan(things: things(210), threads: threads) { _ in 44 }.wholeWords(0, zoom: 1)), first = try #require(plan.wholeWords(0, zoom: 1))
        #expect(goal.rect.maxY < 0 && !plan.isStill && first.middle.y == 29, "It starts from what is seen")
        #expect(parts.contains { $0.contains(goal.rect) } && parts.contains { $0.contains(CGPoint(x: start.middle.x + 10, y: 29)) })
        parts = plan.advanceCurls(by: 0.08)
        let now = try #require(plan.wholeWords(0, zoom: 1))
        #expect(now.middle.y < 29 && now.middle.y > goal.middle.y && parts.contains { $0.intersects(now.rect) })
        // Shown again it goes on from there.
        var again = Plan(things: things(210), threads: threads, after: plan) { _ in 44 }
        _ = again.settleWords(zoom: 1, moves: true)
        #expect(again.wholeWords(0, zoom: 1) == now)
        for _ in 0..<30 { _ = again.advanceCurls(by: 0.05) }
        #expect(again.isStill && again.wholeWords(0, zoom: 1) == goal)
        _ = plan.place(["two": CGVector(dx: 0, dy: 0)])
        _ = plan.settleWords(zoom: 1, moves: false)
        #expect(plan.isStill && plan.wholeWords(0, zoom: 1) == start, "Without movement it is there at once")
    }

    @Test("What is made larger keeps its proportions, and the line below a picture its height")
    func sizing() {
        let home = CGRect(x: 100, y: 100, width: 200, height: 126), rule = BoardSizing(widths: 60...400, foot: 26)
        #expect(rule.frame(home, width: 300, hold: .zero) == CGRect(x: 100, y: 100, width: 300, height: 176))
        #expect(rule.frame(home, width: 100, hold: CGPoint(x: 1, y: 1)) == CGRect(x: 200, y: 150, width: 100, height: 76))
        #expect(rule.frame(home, width: 9_000, hold: .zero).width == 400 && rule.frame(home, width: 1, hold: .zero).width == 60)
        let small = CGRect(x: 0, y: 0, width: 40, height: 46)
        #expect(rule.frame(small, width: 10, hold: .zero) == small && rule.frame(small, width: 50, hold: .zero).width == 50)
    }

    @Test("A thread passes what lies on its way, and not its own ends or what is only near")
    func passing() {
        func thing(_ id: BoardID, _ x: CGFloat, _ y: CGFloat) -> (id: BoardID, frame: CGRect) { (id, CGRect(x: x, y: y, width: 100, height: 50)) }
        let plan = Plan(things: [thing("one", 0, 0), thing("between", 200, 0), thing("near", 200, 60), thing("two", 400, 0)], threads: [
            BoardThread("a", from: .thing("one"), to: .thing("two"), shape: .straight), BoardThread("b", from: .thing("one"), to: .thing("between"), shape: .straight),
        ])
        #expect(plan.passed(byThread: 0) == [1])
        #expect(plan.passed(byThread: 1).isEmpty)
        // From 100 to 400 across, past 200 to 300 with 7 on each side.
        let gaps = plan.routes[0]!.stretches(in: [plan.frames[1].insetBy(dx: -7, dy: -7)])
        #expect(gaps.count == 1 && isNear(gaps[0].lowerBound, 93, 0.01) && isNear(gaps[0].upperBound, 207, 0.01))
        #expect(Dashes(leaving: gaps, dash: [], length: 300).lengths.prefix(2).map { ($0 * 10).rounded() / 10 } == [93, 114])
        #expect(Dashes(leaving: [], dash: [5, 4], length: 300).lengths == [5, 4] && Dashes(leaving: [], dash: [], length: 300).lengths.isEmpty)
        // Dashes stop in time, and go on where the gap ends.
        let dashed = Dashes(leaving: [20...50], dash: [5, 4], length: 5_000).lengths
        #expect(dashed.reduce(0, +) >= 5_000 && dashed.allSatisfy { $0 <= 30 }, "However long it is, it stays dashed")
        #expect(Array(dashed.prefix(8)) == [5, 4, 5, 4, 2, 30, 5, 4])
        // One gap where two things overlap.
        #expect(plan.routes[0]!.stretches(in: [CGRect(x: 200, y: 0, width: 50, height: 50), CGRect(x: 240, y: 0, width: 50, height: 50)]).count == 1)
    }

    @Test("A place in the view is the same place on the board, there and back")
    func thereAndBack() {
        for place in [CGPoint.zero, CGPoint(x: 1000, y: 600), CGPoint(x: 123, y: 456)] { #expect(isNear(camera.toView(camera.toBoard(place)), place)) }
        #expect(isNear(camera.toView(CGPoint(x: 300, y: -120)), CGPoint(x: 500, y: 300)))
        #expect(camera.visible.width == 1250 && camera.visible.height == 750)
    }

    @Test("What is under the pointer stays there, at every zoom", arguments: [0.1, 0.5, 1, 2.7, 4])
    func pointer(zoom: CGFloat) {
        let place = CGPoint(x: 870, y: 66), still = camera.toBoard(place)
        var closer = camera
        closer.viewport = camera.zoomed(to: zoom, at: place)
        #expect(isNear(closer.toBoard(place), still))
    }

    @Test("Everything fits, also beside what covers the view, and a small board isn't blown up")
    func fits() {
        let all = CGRect(x: -2000, y: 100, width: 5000, height: 900), margins = Margins(top: 60, left: 200, bottom: 0, right: 0)
        var camera = camera
        camera.viewport = camera.fitting(all, margins: margins)
        let shown = camera.toView(all)
        #expect(shown.minX >= 200 && shown.maxX <= 1000 && shown.minY >= 60 && shown.maxY <= 600)
        #expect(isNear(shown.midX, 600) && isNear(shown.midY, 330))
        #expect(camera.fitting(CGRect(x: 0, y: 0, width: 100, height: 50)).zoom == 1)
        #expect(camera.fitting(.zero).zoom == 1)

        // The first look: all of it, or of a large one the beginning, large enough to read.
        #expect(camera.beginning(CGRect(x: 0, y: 0, width: 100, height: 50), least: 0.62, margins: margins) == camera.fitting(CGRect(x: 0, y: 0, width: 100, height: 50), margins: margins))
        for large in [CGRect(x: -50, y: 20, width: 9000, height: 9000), CGRect(x: 10, y: 20, width: 300, height: 9000), CGRect(x: 10, y: 20, width: 9000, height: 100)] {
            camera.viewport = camera.beginning(large, least: 0.62, margins: margins)
            let seen = camera.toView(large)
            #expect(camera.zoom == 0.62)
            if large.width == 9000 { #expect(isNear(seen.minX, margins.left + 40)) } else { #expect(isNear(seen.midX, (margins.left + camera.size.width - margins.right) / 2)) }
            if large.height == 9000 { #expect(isNear(seen.minY, margins.top + 40)) } else { #expect(isNear(seen.midY, (margins.top + camera.size.height - margins.bottom) / 2)) }
        }
    }

    @Test("Bringing something into sight goes the shortest way, and nowhere if it is there")
    func reveals() {
        #expect(camera.revealing(CGRect(x: 300, y: -120, width: 50, height: 50)) == camera.viewport)
        var moved = camera
        let far = CGRect(x: 2000, y: -120, width: 100, height: 50)
        moved.viewport = camera.revealing(far)
        #expect(isNear(moved.toView(far).maxX, 976) && isNear(moved.viewport.center.y, -120))
        let large = CGRect(x: 0, y: 0, width: 9000, height: 9000)
        moved.viewport = camera.revealing(large)
        #expect(isNear(moved.viewport.center, CGPoint(x: 4500, y: 4500)))
    }

    @Test("It never goes past the end of the board, and a small board stands in the middle")
    func held() {
        let extent = CGRect(x: 0, y: 0, width: 3000, height: 400)
        let held = camera.held(in: extent)
        #expect(held.center == CGPoint(x: 625, y: 200))
    }

    @Test("Past the last step it gives a little, less and less, and never jumps")
    func soft() {
        let limits = ZoomLimits()
        #expect(limits.soften(1.7) == 1.7)
        var last = limits.highest
        for raw in stride(from: 4.01, through: 40, by: 0.5) {
            let soft = limits.soften(raw)
            #expect(soft > last && soft < 4 * 1.3)
            last = soft
        }
        #expect(isNear(limits.soften(4.001), 4.001, 0.001))
        #expect(limits.soften(0.01) < 0.1 && limits.soften(0.01) > 0.07)
    }

    @Test("The keyboard goes from step to step and stops at the ends")
    func steps() {
        var limits = ZoomLimits()
        limits.lowest = 0.06
        #expect(limits.next(from: 1, isCloser: true) == 1.25 && limits.next(from: 1, isCloser: false) == 0.8)
        #expect(limits.next(from: 0.999, isCloser: true) == 1.25)
        #expect(limits.next(from: 4, isCloser: true) == 4)
        #expect(limits.next(from: 0.1, isCloser: false) == 0.06)
    }

    @Test("Only something at the edge pulls, and harder the closer it is")
    func edges() {
        let size = CGSize(width: 1000, height: 600)
        #expect(EdgePull.speed(at: CGPoint(x: 500, y: 300), in: size) == .zero)
        let near = EdgePull.speed(at: CGPoint(x: 990, y: 300), in: size), out = EdgePull.speed(at: CGPoint(x: 1100, y: 300), in: size)
        #expect(near.dx > 0 && near.dy == 0 && out.dx > near.dx && out.dx == EdgePull.fastest)
        #expect(EdgePull.speed(at: CGPoint(x: 5, y: 5), in: size).dx < 0)
        #expect(EdgePull.speed(at: CGPoint(x: 20, y: 20), in: CGSize(width: 40, height: 40)) == .zero)
        #expect(EdgePull.speed(at: .zero, in: .zero) == .zero)
    }

    @Test("The view is stored as it was, and nonsense from a damaged file is seen")
    func stored() throws {
        let viewport = BoardViewport(center: CGPoint(x: 12.5, y: -900), zoom: 0.33)
        #expect(try JSONDecoder().decode(BoardViewport.self, from: JSONEncoder().encode(viewport)) == viewport)
        #expect(!BoardViewport(center: .zero, zoom: 0).isSound && !BoardViewport(center: CGPoint(x: CGFloat.nan, y: 0), zoom: 1).isSound)
    }
}

@Suite("Gliding")
struct GlideTests {
    @Test("It starts at once, never swings past, and arrives within half a second")
    func spring() {
        let times = stride(from: 0.0, through: 0.6, by: 1.0 / 120).map(Spring.remaining)
        #expect(times.first == 1 && times.last == 0)
        #expect(zip(times, times.dropFirst()).allSatisfy { $0 >= $1 } && times.allSatisfy { $0 >= 0 })
        #expect(Spring.remaining(after: 0.5) == 0 && Spring.remaining(after: 0.1) < 0.5)
    }

    @Test("While the zoom glides, what is under the pointer stays there")
    func still() {
        var camera = Camera(viewport: BoardViewport(center: CGPoint(x: 50, y: 80), zoom: 0.4), size: CGSize(width: 800, height: 600))
        let place = CGPoint(x: 700, y: 100), still = camera.toBoard(place)
        var glide = ViewportGlide(from: camera.viewport, to: camera.zoomed(to: 2, at: place))
        while !glide.isDone {
            glide.advance(by: 1.0 / 60)
            camera.viewport = glide.now
            #expect(isNear(camera.toBoard(place), still, 0.05))
        }
        #expect(glide.now == glide.to)
    }

    @Test("Things end exactly where they belong")
    func settles() {
        var settling = Settling(from: ["a": CGVector(dx: 100, dy: 0), "b": .zero], fresh: ["c"])
        #expect(settling.away == ["a": CGVector(dx: 100, dy: 0)] && settling.strength == 0)
        settling.advance(by: 0.1)
        #expect((1..<100).contains(settling.away["a"]!.dx) && settling.strength > 0)
        settling.advance(by: 1)
        #expect(settling.isDone && settling.away.isEmpty)
    }
}

@Suite("Lining up")
struct AlignmentTests {
    let other = CGRect(x: 100, y: 100, width: 80, height: 40)

    @Test("Near a line it falls into it and shows it. Further off nothing happens.")
    func near() {
        let help = Alignment.help(CGRect(x: 103, y: 300, width: 120, height: 60), among: [other], reach: 5)
        #expect(help.shift == CGVector(dx: -3, dy: 0))
        #expect(help.guides == [Guide(isUpright: true, position: 100, from: 100, to: 360)])
        #expect(Alignment.help(CGRect(x: 106, y: 300, width: 120, height: 60), among: [other], reach: 5) == Alignment())
    }

    @Test("Of two lines the nearer one wins, and cards of one size show a single line")
    func best() {
        let two = [other, CGRect(x: 104, y: 500, width: 80, height: 40)]
        let help = Alignment.help(CGRect(x: 103, y: 300, width: 80, height: 40), among: two, reach: 5)
        #expect(help.shift.dx == 1 && help.guides.count == 1 && help.guides[0].position == 104)
    }

    @Test("It never moves anything further than it reaches", arguments: 0..<200)
    func bounded(seed: Int) {
        let others = (0..<12).map { CGRect(x: ($0 * 83 + seed * 7) % 900, y: ($0 * 57 + seed * 13) % 600, width: 60 + $0 * 9, height: 40 + $0 * 5) }
        let help = Alignment.help(CGRect(x: seed * 4, y: seed * 3, width: 150, height: 70), among: others, reach: 6)
        #expect(abs(help.shift.dx) <= 6 && abs(help.shift.dy) <= 6)
        #expect(help.shift == .zero || !help.guides.isEmpty)
    }

    @Test("A hand on its way isn't held, and from far away it reaches as far on the screen")
    func reach() {
        #expect(Alignment.reach(zoom: 1, speed: 0) == 5 && Alignment.reach(zoom: 0.5, speed: 0) == 10)
        #expect(Alignment.reach(zoom: 1, speed: 600) == 0)
        #expect(Alignment.reach(zoom: 1, speed: 300) < 5)
        #expect(Alignment.help(other, among: [other], reach: 0) == Alignment())
    }
}

@Suite("Threads")
struct RouteTests {
    static let start = CGRect(x: 0, y: 0, width: 100, height: 50)
    static let places = [(300, 0), (-300, 10), (0, 200), (10, -200), (300, 300), (-250, -260), (40, 20), (0, 0), (110, 52)]
        .map { CGRect(x: $0.0, y: $0.1, width: 80, height: 60) }

    @Test("Every way starts and ends at the edge of its things, wherever they are", arguments: BoardThread.Shape.allCases, places)
    func ends(shape: BoardThread.Shape, other: CGRect) {
        for sides in [(nil, nil), (BoardSide.top, nil), (nil, .left), (.right, .right), (.bottom, .top), (.top, .bottom), (.left, .top)] as [(BoardSide?, BoardSide?)] {
            let route = Route(from: Route.End(rect: Self.start, side: sides.0), to: Route.End(rect: other, side: sides.1), shape)
            for (point, rect) in [(route.points.first!, Self.start), (route.points.last!, other)] {
                #expect(rect.insetBy(dx: -0.01, dy: -0.01).contains(point))
            }
            #expect(route.points.allSatisfy { $0.x.isFinite && $0.y.isFinite })
            #expect(route.bounds.insetBy(dx: -0.01, dy: -0.01).contains(route.middle))
            if shape == .angled {
                #expect(zip(route.points, route.points.dropFirst()).allSatisfy { isNear($0.x, $1.x) || isNear($0.y, $1.y) || route.points.count == 2 })
            }
        }
    }

    @Test("From a parent down to a child it goes down, across and down")
    func tree() {
        let route = Route(from: Route.End(rect: Self.start), to: Route.End(rect: CGRect(x: 200, y: 150, width: 100, height: 50)), .angled)
        #expect(route.points == [CGPoint(x: 50, y: 50), CGPoint(x: 50, y: 100), CGPoint(x: 250, y: 100), CGPoint(x: 250, y: 150)])
    }

    @Test("Out of the same side it goes around and not through")
    func around() {
        let other = CGRect(x: 0, y: 100, width: 60, height: 50)
        let route = Route(from: Route.End(rect: Self.start, side: .right), to: Route.End(rect: other, side: .right), .angled)
        #expect(route.points.map(\.x).max() == 120)
    }

    @Test("Thread hangs a little between two things side by side, and is straight between one above the other")
    func hangs() {
        let across = Route(from: Route.End(rect: Self.start), to: Route.End(rect: CGRect(x: 400, y: 0, width: 100, height: 50)), .curved)
        #expect(across.middle.y > 25 && across.middle.y < 25 + 49)
        let down = Route(from: Route.End(rect: Self.start), to: Route.End(rect: CGRect(x: 0, y: 400, width: 100, height: 50)), .curved)
        #expect(down.points.allSatisfy { isNear($0.x, 50) })
    }

    @Test("It is known how far something is from a thread, and what it only goes past")
    func distance() {
        let route = Route(from: Route.End(rect: .zero), to: Route.End(rect: CGRect(x: 100, y: 100, width: 0, height: 0)), .straight)
        #expect(isNear(route.distance(to: CGPoint(x: 100, y: 0)), 70.71))
        #expect(route.crosses(CGRect(x: 40, y: 40, width: 20, height: 20)))
        #expect(!route.crosses(CGRect(x: 70, y: 0, width: 20, height: 20)))
        let level = Route(from: Route.End(rect: .zero), to: Route.End(rect: CGRect(x: 100, y: 0, width: 0, height: 0)), .straight)
        #expect(level.crosses(CGRect(x: 40, y: -5, width: 5, height: 10)) && level.middle == CGPoint(x: 50, y: 0))
    }
}

@Suite("What is where")
struct PlanTests {
    static let size = CGSize(width: 100, height: 50)
    static func plan() -> Plan {
        func at(_ x: CGFloat, _ y: CGFloat) -> CGRect { CGRect(origin: CGPoint(x: x, y: y), size: size) }
        return Plan(things: [("one", at(0, 0)), ("two", at(300, 12)), ("three", at(10, 300)), ("over", at(340, 30))], threads: [
            BoardThread("red", from: .thing("one"), to: .thing("three"), shape: .straight),
            BoardThread("loose", from: .thing("two"), to: .loose(CGPoint(x: 600, y: 37)), shape: .straight),
            BoardThread("nowhere", from: .thing("one"), to: .thing("gone")),
        ])
    }

    private func camera(_ zoom: CGFloat) -> Camera { Camera(viewport: BoardViewport(center: CGPoint(x: 200, y: 200), zoom: zoom), size: CGSize(width: 1000, height: 800)) }

    @Test("The one in front is hit, then a thread, then the ground")
    func hits() {
        let plan = Self.plan(), camera = camera(1)
        func hit(_ x: CGFloat, _ y: CGFloat) -> Hit { plan.hit(camera.toView(CGPoint(x: x, y: y)), camera) }
        #expect(hit(350, 40) == .thing("over") && hit(310, 20) == .thing("two"))
        #expect(hit(56, 175) == .thread("red"))
        #expect(hit(200, 200) == .ground)
        #expect(hit(500, 38) == .thread("loose"))
    }

    @Test("A child hangs from the line between its parents, wherever any of the three is moved")
    func knots() throws {
        func plan(_ shape: BoardThread.Shape, twoAt: CGPoint) -> Plan {
            Plan(things: [("one", CGRect(origin: .zero, size: Self.size)), ("two", CGRect(origin: twoAt, size: Self.size)), ("child", CGRect(origin: CGPoint(x: 200, y: 400), size: Self.size))], threads: [
                BoardThread("child-line", from: .knot(in: "both", between: "one", "two"), to: .thing("child", side: .left), shape: .angled),
                BoardThread("both", from: .thing("one", side: shape == .angled ? .bottom : .right), to: .thing("two", side: .left), shape: shape),
            ])
        }
        var level = plan(.straight, twoAt: CGPoint(x: 200, y: 0))
        #expect(level.route(of: "child-line")?.points.first == CGPoint(x: 150, y: 25))
        for id in ["one", "two", "child"] as [BoardID] {
            level.place([id: CGVector(dx: 40, dy: 10)])
            #expect(level.route(of: "child-line")?.points.first == level.route(of: "both")?.knot, "With \(id) in the hand")
        }
        // Below the first one: the knot is on the last piece, before the second.
        #expect(plan(.angled, twoAt: CGPoint(x: 200, y: 200)).route(of: "child-line")?.points.first == CGPoint(x: 154, y: 225))
        let line = try #require(level.thread("child-line"))
        #expect(line.isCrossing(["one"]) && line.isCrossing(["child"]) && line.isCrossing(["one", "two"]) && !line.isCrossing(["one", "two", "child"]) && !line.isTied(to: ["else"]))
        #expect(Set(level.threads(at: "one")) == ["child-line", "both"])
        // Without the line there is nothing to hang from.
        #expect(Plan(things: [("child", .zero)], threads: [BoardThread("x", from: .knot(in: "gone", between: "a", "b"), to: .thing("child"))]).routes == [nil])
    }

    @Test("Everything has 44 points to hit, however far away it is", arguments: [0.05, 0.1, 0.3, 1, 3])
    func targets(zoom: CGFloat) {
        let plan = Plan(things: [("one", CGRect(origin: .zero, size: Self.size))]), camera = camera(zoom)
        let middle = camera.toView(CGPoint(x: 50, y: 25))
        for (x, y) in [(-21, -21), (21, -21), (21, 21), (0, 0)] as [(CGFloat, CGFloat)] {
            #expect(plan.hit(CGPoint(x: middle.x + x, y: middle.y + y), camera) == .thing("one"))
        }
    }

    @Test("A thread has them too, but what is exactly there comes first")
    func threadTargets() {
        let plan = Self.plan(), camera = camera(1)
        func hit(_ x: CGFloat, _ y: CGFloat) -> Hit { plan.hit(camera.toView(CGPoint(x: x, y: y)), camera) }
        #expect(hit(74, 175) == .thread("red") && hit(90, 175) == .ground)
        #expect(hit(98, 48) == .thing("one"))
    }

    @Test("A thread to something that isn't there isn't there either")
    func missing() {
        let plan = Self.plan()
        #expect(plan.route(of: "nowhere") == nil && plan.threads(at: "one") == ["red"])
        #expect(plan.bounds == CGRect(x: 0, y: 0, width: 600, height: 350))
        #expect(Plan().bounds == nil)
    }

    @Test("Threads follow what moves, and everything finds back home")
    func moves() {
        var plan = Self.plan()
        let before = plan.route(of: "red")
        let changed = plan.place(["three": CGVector(dx: 500, dy: 0)])
        #expect(plan.frame(of: "three")?.minX == 510 && plan.home(of: "three")?.minX == 10)
        #expect(plan.route(of: "red") != before)
        #expect(changed.contains { $0.contains(plan.frame(of: "three")!) })
        plan.place([:])
        #expect(plan.route(of: "red") == before && plan.place([:]).isEmpty)
    }

    @Test("The order is the one of reading, also in rows that aren't quite straight")
    func order() { #expect(Self.plan().readingOrder == ["one", "two", "over", "three"]) }

    @Test("The arrows go to what lies that way")
    func neighbors() {
        let plan = Self.plan()
        #expect(plan.neighbor(of: "one", .right) == "two" && plan.neighbor(of: "one", .down) == "three")
        #expect(plan.neighbor(of: "one", .left) == nil && plan.neighbor(of: "two", .left) == "one")
    }
}
