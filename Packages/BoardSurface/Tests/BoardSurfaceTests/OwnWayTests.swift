import AppKit
import Testing
@testable import BoardSurface

/// Boards whose owner lays out the way of a thread and the order of the things, as on a subway map.
@MainActor
struct OwnWayTests {
    private func line(_ bar: Bool = false) -> BoardThread {
        BoardThread(
            "line", from: .loose(CGPoint(x: -100, y: 38)), to: .loose(CGPoint(x: 800, y: 300)), style: .mainLine,
            way: [CGPoint(x: 600, y: 38), CGPoint(x: 700, y: 300)], endsInBar: bar
        )
    }

    @Test func aThreadGoesTheWayItIsGiven() throws {
        let desk = Desk(BoardContents(things: Desk.four.things, threads: [line()])), route = try #require(desk.board.plan.route(of: "line"))
        #expect(route.points == [CGPoint(x: -100, y: 38), CGPoint(x: 600, y: 38), CGPoint(x: 700, y: 300), CGPoint(x: 800, y: 300)])
        #expect(route.bounds == CGRect(x: -100, y: 38, width: 900, height: 262))
        #expect(desk.board.plan.passed(byThread: 0).isEmpty, "It runs under what lies on it, without gaps")
        #expect(route.distance(to: CGPoint(x: 650, y: 169)) < 0.01)
    }

    /// The bar and the missing ring at the start are seen, so this looks at the picture.
    @Test func itStopsAtABarAndHasNoOpenEnd() throws {
        func dark(_ desk: Desk, _ place: CGPoint) throws -> Bool {
            let view = desk.board, map = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            for _ in 0..<3 { view.cacheDisplay(in: view.bounds, to: map) }
            let there = view.camera.toView(place), scale = CGFloat(map.pixelsWide) / view.bounds.width
            let color = try #require(map.colorAt(x: Int(there.x * scale), y: Int(there.y * scale))?.usingColorSpace(.sRGB))
            return color.greenComponent < 0.5
        }
        for bar in [true, false] {
            let desk = Desk(BoardContents(things: [Desk.four.things[3]], threads: [line(bar)]))
            desk.board.viewport = BoardViewport(center: CGPoint(x: 400, y: 170), zoom: 1)
            #expect(try dark(desk, CGPoint(x: 760, y: 300)))
            #expect(try dark(desk, CGPoint(x: 800, y: 294)) == bar && dark(desk, CGPoint(x: 800, y: 306)) == bar)
            #expect(try dark(desk, CGPoint(x: -98, y: 38)))
        }
    }

    @Test func arrowKeysFollowTheOrderOfTheOwner() {
        let desk = Desk()
        desk.owner.order = ["cy", "ada", "di"]
        for _ in 0..<2 { #expect(desk.board.take(desk.arrow(.down))) }
        #expect(desk.board.picked == ["ada"] && desk.owner.moves.isEmpty, "They move nothing there")
        #expect(desk.board.take(desk.arrow(.right)) && desk.board.picked == ["ada"])
        #expect(!desk.board.take(desk.arrow(.down, .option)), "Left to the owner")
    }

    @Test func aRowOnlyGoesUpAndDown() throws {
        var contents = Desk.four
        contents.things[0].staysInColumn = true
        let desk = Desk(contents)
        desk.drag(desk.middle("ada"), by: CGVector(dx: 90, dy: 60))
        #expect(desk.owner.moves == [BoardMove(things: ["ada"], by: CGVector(dx: 0, dy: 60))])
        #expect(desk.board.spoken("ada")?.accessibilityCustomActions()?.map(\.name) == ["Move up", "Move down"])
    }

    @Test func aSmallDrawingStaysWhatItIsFromFarAway() {
        var stop = BoardDrawing("Stop", icon: "circle", color: .red, version: 1) { rect in NSColor.blue.setFill(); rect.fill() }
        (stop.isAlwaysDrawn, stop.kind) = (true, "stop")
        let desk = Desk(BoardContents(things: [BoardThing("stop", frame: CGRect(x: 0, y: 0, width: 40, height: 40), .drawing(stop))]))
        #expect(desk.board.spoken("stop")?.accessibilityRoleDescription() == "stop")
        let drawing = FaceDrawing(look: desk.board.look, appearance: NSAppearance(named: .aqua)!, icons: Icons())
        let image = Faces().image(of: desk.board.contents.things[0], .sign, zoom: 0.2, Sheet(screen: 2, space: CGColorSpace(name: CGColorSpace.sRGB)!), drawing)
        let color = image.flatMap { NSBitmapImageRep(cgImage: $0).colorAt(x: 8, y: 8) }
        #expect(color.map { $0.blueComponent > 0.9 && $0.redComponent < 0.1 } == true)
    }

    @Test func aHeadingIsOnlyThereToBeSeen() {
        var heading = BoardDrawing("Chapter 1", icon: "book", color: .gray, version: 1) { _ in }
        (heading.isAlwaysDrawn, heading.isDecoration) = (true, true)
        let desk = Desk(BoardContents(things: Desk.four.things + [BoardThing("heading", frame: CGRect(x: 0, y: -80, width: 700, height: 40), .drawing(heading))]))
        desk.board.press(desk.middle("heading"))
        desk.board.release()
        #expect(desk.board.picked.isEmpty && desk.owner.clicked.isEmpty)
        desk.board.selectAll(nil)
        #expect(desk.board.picked == ["ada", "bo", "cy", "di"])
        #expect(desk.board.plan.readingOrder.count == 4)
    }

    @Test func aCardCarriesTheColourOfItsLine() throws {
        var card = BoardCard("Ada", kind: "Person", icon: "person", color: .systemPurple)
        card.mark = .own(.blue)
        let image = Faces().image(
            of: BoardThing("ada", frame: CGRect(x: 0, y: 0, width: 184, height: 58), .card(card)), .full, zoom: 1, Sheet(screen: 1, space: CGColorSpace(name: CGColorSpace.sRGB)!),
            FaceDrawing(look: BoardLook(), appearance: NSAppearance(named: .aqua)!, icons: Icons())
        )
        let color = try #require(image.flatMap { NSBitmapImageRep(cgImage: $0).colorAt(x: 173, y: 29) })
        #expect(color.blueComponent > 0.9 && color.redComponent < 0.1)
    }

    @Test func theOwnerHearsWhereTheAuthorLooks() {
        let desk = Desk(), before = desk.owner.looked
        desk.board.viewport = BoardViewport(center: CGPoint(x: 10, y: 10), zoom: 2)
        #expect(desk.owner.looked > before)
    }
}
