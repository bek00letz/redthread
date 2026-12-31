import CoreGraphics
import Foundation
import Testing
@testable import BoardSurface

private func isNear(_ a: CGPoint, _ b: CGPoint, _ most: CGFloat = 0.01) -> Bool { hypot(a.x - b.x, a.y - b.y) <= most }
private func isNear(_ a: CGFloat, _ b: CGFloat, _ most: CGFloat = 0.01) -> Bool { abs(a - b) <= most }

@Suite("Looking at the board")
struct CameraTests {
    let camera = Camera(viewport: BoardViewport(center: CGPoint(x: 300, y: -120), zoom: 0.8), size: CGSize(width: 1000, height: 600))

    @Test("The words of a thread stay between the things around them, or say less")
    func labels() {
        func plan(_ gap: CGFloat, _ more: [(id: BoardID, frame: CGRect)] = []) -> Plan {
            let ends: [(id: BoardID, frame: CGRect)] = [("one", CGRect(x: 0, y: 0, width: 100, height: 50)), ("two", CGRect(x: 100 + gap, y: 0, width: 100, height: 50))]
            return Plan(things: ends + more, threads: [BoardThread("a", from: .thing("one"), to: .thing("two"), shape: .straight, label: "the same night")])
        }
        func place(_ plan: Plan) -> [CGFloat]? { plan.placeOfLabel(0, width: 80).map { [$0.middle, $0.width] } }
        #expect(place(plan(300)) == [250, 80])
        #expect(place(plan(60)) == [130, 44])
        #expect(place(plan(30)) == nil)
        // Something beside the middle moves them, something on it hides them, something above it doesn't matter.
        #expect(place(plan(300, [("three", CGRect(x: 260, y: 10, width: 20, height: 30))])) == [212, 80])
        #expect(place(plan(300, [("three", CGRect(x: 240, y: 10, width: 20, height: 30))])) == nil)
        #expect(place(plan(300, [("three", CGRect(x: 240, y: -40, width: 20, height: 30))])) == [250, 80])
        // What comes near them is drawn again with them.
        var moving = plan(300, [("three", CGRect(x: 240, y: 200, width: 20, height: 30))])
        #expect(moving.place(["three": CGVector(dx: 40, dy: -190)]).contains { $0.contains(CGPoint(x: 250, y: 25)) && $0.width > 160 })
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
