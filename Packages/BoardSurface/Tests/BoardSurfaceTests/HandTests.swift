import AppKit
import Testing
@testable import BoardSurface

@Suite("The hand on the board") @MainActor
struct HandTests {
    @Test("The keyboard alone starts a thread, chooses where it goes, and ties it or lets go")
    func threadByKeys() {
        let desk = Desk(), board = desk.board
        board.picked = ["ada"]
        #expect(!board.take(desk.key(17, "t")), "Where no thread may start, the key does nothing")
        desk.owner.ties = true
        board.picked = ["ada", "bo"]
        #expect(!board.take(desk.key(17, "t")), "Nor with several picked")
        board.picked = ["ada"]
        #expect(board.take(desk.key(17, "t")))
        #expect(board.tying?.goal == "di", "The nearest")
        #expect(board.take(desk.key(48, "\t")) && board.tying?.goal == "bo")
        #expect(board.take(desk.arrow(.right)) && board.tying?.goal == "cy")
        #expect(board.take(desk.arrow(.right)) && board.tying?.goal == "cy", "Nothing further that way")
        #expect(board.take(desk.key(48, "\t", .shift)) && board.tying?.goal == "bo")
        #expect(board.take(desk.arrow(.left)) && board.tying?.goal == "bo", "Never to itself")
        // Nothing else happens meanwhile.
        #expect(board.take(desk.key(51, "\u{7F}")) && desk.owner.removed.isEmpty && board.picked == ["ada"])
        #expect(board.take(desk.key(36, "\r")))
        #expect(desk.owner.tied == [["ada", "bo"]] && desk.owner.opened.isEmpty && desk.owner.moves.isEmpty && board.tying == nil)
        // From a keyboard without Latin letters.
        #expect(board.take(desk.key(17, "\u{0442}")) && board.tying != nil)
        #expect(board.take(desk.key(53, "\u{1B}")) && board.tying == nil && board.picked == ["ada"] && desk.owner.tied.count == 1)
        // What it would go to is taken away, or the keyboard goes elsewhere.
        #expect(board.take(desk.key(17, "t")) && board.tying?.goal == "di")
        desk.owner.contents.things.removeAll { $0.id == "di" }
        board.show(desk.owner.contents)
        #expect(board.tying == nil && board.hand.isFree)
        #expect(board.take(desk.key(17, "t")))
        _ = board.resignFirstResponder()
        #expect(board.tying == nil && board.hand.isFree)
    }

    @Test("A click picks one, Shift adds and takes away, and a click on the ground lets go")
    func picks() {
        let desk = Desk(), board = desk.board
        board.press(desk.middle("ada")); board.release()
        #expect(board.picked == ["ada"])
        board.press(desk.middle("bo"), adds: true); board.release()
        #expect(board.picked == ["ada", "bo"])
        board.press(desk.middle("ada"), adds: true); board.release()
        #expect(board.picked == ["bo"])
        board.press(CGPoint(x: 5, y: 5)); board.release()
        #expect(board.picked.isEmpty)
        #expect(desk.owner.picked == [["ada"], ["ada", "bo"], ["bo"], []] && desk.owner.moves.isEmpty)
    }

    @Test("A click on one of several leaves only that one, and only when nothing was moved")
    func oneOfSeveral() {
        let desk = Desk(), board = desk.board
        board.selectAll(nil)
        #expect(board.picked == ["ada", "bo", "cy", "di"])
        board.press(desk.middle("bo"))
        #expect(board.picked.count == 4)
        board.release()
        #expect(board.picked == ["bo"])
        board.selectAll(nil)
        desk.drag(desk.middle("bo"), by: CGVector(dx: 30, dy: 0))
        #expect(board.picked.count == 4 && desk.owner.moves.count == 1 && desk.owner.moves[0].things.count == 4)
    }

    @Test("A frame picks what it touches, with Shift also what was picked before, and never threads")
    func frame() {
        let desk = Desk(), board = desk.board
        let first = board.camera.toView(board.plan.frame(of: "ada")!), second = board.camera.toView(board.plan.frame(of: "bo")!)
        desk.drag(CGPoint(x: first.minX - 40, y: first.minY - 40), by: CGVector(dx: second.minX - first.minX + 60, dy: 60), releases: false)
        #expect(board.framed != nil && board.picked == ["ada", "bo"])
        board.release()
        #expect(board.framed == nil && board.picked == ["ada", "bo"])
        board.press(desk.middle("cy"), adds: true)
        board.drag(to: CGPoint(x: desk.middle("cy").x + 9, y: desk.middle("cy").y), at: 1)
        #expect(board.framed != nil)
        board.release()
        #expect(board.picked == ["ada", "bo", "cy"] && desk.owner.moves.isEmpty)
    }

    @Test("A finished move is one step, with threads following on the way")
    func moves() {
        let desk = Desk(), board = desk.board, before = board.plan.route(of: "ada-bo")
        desk.drag(desk.middle("ada"), by: CGVector(dx: 60, dy: 90), releases: false)
        #expect(board.plan.frame(of: "ada")?.origin == CGPoint(x: 60, y: 90) && board.plan.route(of: "ada-bo") != before)
        #expect(desk.owner.moves.isEmpty)
        board.release()
        #expect(desk.owner.moves == [BoardMove(things: ["ada"], by: CGVector(dx: 60, dy: 90))])
        #expect(board.plan.home(of: "ada")?.origin == CGPoint(x: 60, y: 90) && board.plan.frame(of: "ada")?.origin == CGPoint(x: 60, y: 90))
    }

    private func withPicture() -> Desk {
        var contents = Desk.four
        contents.things[0] = BoardThing("ada", frame: CGRect(x: 0, y: 0, width: 200, height: 126), contents.things[0].face, sizing: BoardSizing(widths: 60...400, foot: 26))
        return Desk(contents)
    }

    @Test("A corner makes a picture larger or smaller, the one across from it stays, and it is one step")
    func sizes() throws {
        let desk = withPicture(), board = desk.board
        #expect(board.corners.isEmpty)
        board.picked = ["ada"]
        let corner = try #require(board.corners.first { $0.corner == .bottomRight }).place
        #expect(board.corners.count == 4 && board.corner(at: corner) == .bottomRight)
        desk.drag(corner, by: CGVector(dx: 100, dy: 50), releases: false)
        let grown = try #require(board.plan.frame(of: "ada"))
        #expect(grown.origin == .zero && isNear(grown.width, 300, 0.5) && isNear(grown.height, 176, 0.5) && desk.owner.sizes.isEmpty)
        #expect(board.plan.route(of: "ada-bo")?.points.first?.x != 200, "Threads follow")
        board.release()
        #expect(desk.owner.sizes.count == 1 && desk.owner.sizes[0].frame == grown && desk.owner.moves.isEmpty && board.plan.home(of: "ada") == grown && board.hand.isFree)
        // From the top left the bottom right stays. Escape, and nothing happened.
        let other = try #require(board.corners.first { $0.corner == .topLeft }).place
        desk.drag(other, by: CGVector(dx: 60, dy: 30), releases: false)
        let less = try #require(board.plan.frame(of: "ada"))
        #expect(less.width < grown.width && isNear(less.maxX, grown.maxX, 0.01) && isNear(less.maxY, grown.maxY, 0.01))
        board.letGo()
        #expect(board.plan.frame(of: "ada") == grown && desk.owner.sizes.count == 1)
        // What may not change its size has no corners to take hold of, and neither have several at once.
        board.picked = ["bo"]
        #expect(board.corners.isEmpty)
        board.picked = ["ada", "bo"]
        #expect(board.corners.isEmpty)
    }

    @Test("A size the owner doesn't take goes back to what it was")
    func refusedSize() throws {
        let desk = withPicture(), board = desk.board
        desk.owner.accepts = false
        board.picked = ["ada"]
        desk.drag(try #require(board.corners.first { $0.corner == .bottomRight }).place, by: CGVector(dx: 80, dy: 40))
        #expect(desk.owner.sizes.count == 1 && board.plan.frame(of: "ada") == CGRect(x: 0, y: 0, width: 200, height: 126))
    }

    @Test("Plus and minus do the same around the middle, and a key held down is one step")
    func sizesByKeys() throws {
        let desk = withPicture(), board = desk.board
        #expect(!board.take(desk.key(24, "+")), "Nothing is picked")
        board.picked = ["ada"]
        for _ in 0..<3 { #expect(board.take(desk.key(24, "+", .shift))) }
        #expect(desk.owner.sizes.isEmpty)
        board.keyUp(with: desk.key(24, "+", .shift, isDown: false))
        let grown = try #require(board.plan.home(of: "ada"))
        #expect(desk.owner.sizes.count == 1 && grown.width > 230 && isNear(grown.midX, 100, 0.01) && isNear(grown.midY, 63, 0.01))
        #expect(board.take(desk.key(27, "-")) && board.take(desk.arrow(.right)))
        #expect(desk.owner.sizes.count == 2, "Another key ends it")
        board.endNudge()
        #expect(board.resizePicked(larger: false) && desk.owner.sizes.count == 3)
        board.picked = ["bo"]
        #expect(!board.take(desk.key(24, "=")) && !board.resizePicked(larger: true) && desk.owner.sizes.count == 3)
    }

    @Test("Resting on the loop of a thread says all its words, and passing over it says nothing")
    func saying() throws {
        var contents = Desk.four
        contents.things[1].frame.origin.x = 194
        let desk = Desk(contents), board = desk.board, index = try #require(board.plan.threads.firstIndex { $0.id == "ada-bo" })
        let loop = try #require(board.plan.loop(index, zoom: board.camera.zoom)).loop
        let place = board.camera.toView(loop.middle(Loop.radius(zoom: board.camera.zoom, textSize: board.textSize)))
        board.hover(place)
        #expect(board.pointedLoop == "ada-bo" && !board.isSaid("ada-bo"))
        board.hover(CGPoint(x: 3, y: 3))
        board.pointerRests()
        #expect(!board.isSaid("ada-bo"))
        board.hover(place)
        board.pointerRests()
        #expect(board.isSaid("ada-bo"))
        board.press(place)
        board.release()
        #expect(board.picked == ["ada-bo"])
        #expect(board.spokenName(ofThread: "ada-bo") == "Ada to Bo, sister")
    }

    @Test("A click tells which one, and a drag, a second click or one with Shift doesn't")
    func clicks() {
        let desk = Desk(), bo = desk.middle("bo")
        desk.board.press(bo)
        #expect(desk.owner.clicked.isEmpty, "Not before the hand is off it")
        desk.board.release()
        #expect(desk.owner.clicked == ["bo"])
        desk.board.press(bo)
        desk.board.release(clicks: 2)
        desk.board.press(desk.middle("ada"), adds: true)
        desk.board.release()
        desk.drag(bo, by: CGVector(dx: 30, dy: 30))
        #expect(desk.owner.clicked == ["bo"])
    }

    @Test("A trembling click moves nothing")
    func trembles() {
        let desk = Desk()
        desk.drag(desk.middle("ada"), by: CGVector(dx: 2, dy: 2))
        #expect(desk.owner.moves.isEmpty && desk.owner.asked == 0)
    }

    @Test("Where the owner says no, nothing follows the hand and nothing is reported")
    func refuses() {
        let desk = Desk()
        desk.owner.movesAnything = false
        desk.drag(desk.middle("ada"), by: CGVector(dx: 80, dy: 0), releases: false)
        #expect(desk.board.plan.frame(of: "ada")?.origin == .zero && desk.board.held.isEmpty)
        desk.board.release()
        #expect(desk.owner.moves.isEmpty && desk.board.picked == ["ada"])
    }

    @Test("What is fixed stays when the others move, and can't be taken hold of")
    func fixed() {
        var contents = Desk.four
        contents.things[1].isFixed = true
        let desk = Desk(contents)
        desk.board.selectAll(nil)
        desk.drag(desk.middle("ada"), by: CGVector(dx: 50, dy: 0))
        #expect(desk.owner.moves.first?.things == ["ada", "cy", "di"])
        desk.drag(desk.middle("bo"), by: CGVector(dx: 50, dy: 0))
        #expect(desk.owner.moves.count == 1)
    }

    @Test("A move that wasn't taken glides back, from where it was let go to where it was")
    func glidesBack() {
        let desk = Desk(moves: true), board = desk.board
        desk.owner.accepts = false
        desk.drag(desk.middle("ada"), by: CGVector(dx: 100, dy: 0))
        #expect(board.plan.frame(of: "ada")?.minX == 100)
        board.advance(by: 0.05)
        #expect((1..<100).contains(board.plan.frame(of: "ada")!.minX))
        board.advance(by: 1)
        #expect(board.plan.frame(of: "ada")?.minX == 0 && board.settling.isDone)
    }

    @Test("Where the owner puts something else, it glides there from the hand and doesn't jump")
    func correctedMove() {
        final class Grid: BoardOwner {
            func board(_ board: BoardView, didMove move: BoardMove) {
                var contents = board.contents
                contents.things[0].frame.origin = CGPoint(x: 96, y: 0)
                board.show(contents)
            }
        }
        let desk = Desk(moves: true), grid = Grid()
        desk.board.owner = grid
        desk.drag(desk.middle("ada"), by: CGVector(dx: 100, dy: 0))
        #expect(abs(desk.board.plan.frame(of: "ada")!.minX - 100) < 0.01)
        desk.board.advance(by: 1)
        #expect(desk.board.plan.frame(of: "ada")?.minX == 96)
    }

    @Test("Escape in the middle of a move means it never happened")
    func escape() {
        let desk = Desk(), board = desk.board
        desk.drag(desk.middle("ada"), by: CGVector(dx: 100, dy: 0), releases: false)
        #expect(board.take(desk.key(53, "\u{1B}")))
        board.release()
        #expect(board.plan.frame(of: "ada")?.origin == .zero && desk.owner.moves.isEmpty && board.picked == ["ada"])
        #expect(board.take(desk.key(53, "\u{1B}")) && board.picked.isEmpty)
        // With nothing left to let go of, Escape belongs to whoever is around the board.
        #expect(!board.take(desk.key(53, "\u{1B}")))
    }

    @Test("A slow hand falls into line, and with Command it doesn't")
    func aligns() {
        let desk = Desk(), start = desk.middle("di")
        desk.drag(start, by: CGVector(dx: -34, dy: 0), isFree: false, releases: false)
        #expect(desk.board.plan.frame(of: "di")?.minX == 0 && !desk.board.guides.isEmpty)
        desk.board.letGo()
        desk.drag(start, by: CGVector(dx: -34, dy: 0), isFree: true)
        #expect(desk.owner.moves.last?.by == CGVector(dx: -34, dy: 0) && desk.board.guides.isEmpty)
    }

    @Test("At the edge the board follows, and what is held stays under the pointer")
    func edges() {
        let desk = Desk(moves: true), board = desk.board, grip = desk.middle("cy")
        board.press(grip)
        board.drag(to: CGPoint(x: 995, y: grip.y), at: 1, isFree: true)
        let before = board.camera.viewport.center.x, place = board.plan.frame(of: "cy")!.midX
        for _ in 0..<120 { board.advance(by: 1.0 / 60) }
        #expect(board.camera.viewport.center.x > before + 500)
        #expect(board.plan.frame(of: "cy")!.midX > place + 500)
        #expect(abs(desk.middle("cy").x - 995) < 6)
        board.release()
        #expect(desk.owner.moves.count == 1)
        #expect(abs(desk.middle("cy").x - 995) < 6)
    }

    @Test("A double click asks to open, and the board opens nothing")
    func opens() {
        let desk = Desk()
        desk.board.press(desk.middle("bo")); desk.board.release(clicks: 1)
        desk.board.press(desk.middle("bo")); desk.board.release(clicks: 2)
        #expect(desk.owner.opened == ["bo"] && desk.owner.moves.isEmpty)
    }

    @Test("A thread is drawn from the dot below a card, only where the owner allows it")
    func ties() throws {
        let desk = Desk(), board = desk.board
        board.picked = ["ada"]
        #expect(board.handle == nil)
        desk.owner.ties = true
        let handle = try #require(board.handle)
        board.press(handle)
        board.drag(to: CGPoint(x: handle.x + 300, y: handle.y + 80), at: 1)
        #expect(board.tying?.goal == nil && board.tying != nil)
        board.release()
        #expect(desk.owner.tied.isEmpty)
        board.press(handle)
        board.drag(to: desk.middle("cy"), at: 2)
        #expect(board.tying?.goal == "cy")
        board.release()
        #expect(desk.owner.tied == [["ada", "cy"]] && desk.owner.moves.isEmpty && board.tying == nil)
    }

    @Test("A click in the view that lies on top reaches the board")
    func events() throws {
        let desk = Desk(), board = desk.board, place = board.convert(desk.middle("bo"), to: nil)
        func event(_ type: NSEvent.EventType, _ x: CGFloat) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(with: type, location: CGPoint(x: place.x + x, y: place.y), modifierFlags: .command, timestamp: 1, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }
        let hit = try #require(board.hitTest(desk.middle("bo")))
        #expect(hit !== board)
        hit.mouseDown(with: try event(.leftMouseDown, 0))
        hit.mouseUp(with: try event(.leftMouseUp, 0))
        #expect(board.picked == ["bo"])
    }

    @Test("With Space held down the hand moves the board and nothing on it")
    func pans() {
        let desk = Desk(), board = desk.board, before = board.camera.viewport.center
        #expect(board.take(desk.key(49, " ")))
        desk.drag(desk.middle("ada"), by: CGVector(dx: 120, dy: 40))
        #expect(abs(board.camera.viewport.center.x - before.x + 120) < 0.01 && abs(board.camera.viewport.center.y - before.y + 40) < 0.01)
        #expect(desk.owner.moves.isEmpty && board.picked.isEmpty)
        board.keyUp(with: desk.key(49, " ", isDown: false))
        #expect(!board.isHoldingSpace)
    }

    @Test("If what is held goes away meanwhile, the hand is empty")
    func vanishes() {
        let desk = Desk(), board = desk.board
        desk.drag(desk.middle("ada"), by: CGVector(dx: 100, dy: 0), releases: false)
        var contents = Desk.four
        contents.things.removeFirst()
        board.show(contents)
        #expect(board.held.isEmpty && board.picked.isEmpty)
        board.release()
        #expect(desk.owner.moves.isEmpty)
    }

    @Test("Something else changes while one is held: it stays in the hand")
    func changesMeanwhile() {
        let desk = Desk(), board = desk.board
        desk.drag(desk.middle("ada"), by: CGVector(dx: 100, dy: 0), releases: false)
        var contents = Desk.four
        contents.things[3].frame.origin.x += 40
        board.show(contents)
        #expect(board.plan.frame(of: "ada")?.minX == 100 && board.plan.frame(of: "di")?.minX == 77)
    }
}

@Suite("Looking around") @MainActor
struct LookingTests {
    @Test("At first everything is in sight, and a remembered place comes back in a window of any size")
    func remembers() {
        let desk = Desk()
        #expect(desk.board.camera.visible.contains(desk.board.plan.bounds!))
        let place = BoardViewport(center: CGPoint(x: 300, y: 120), zoom: 1.7)
        desk.board.viewport = place
        #expect(desk.board.viewport == place)
        for size in [CGSize(width: 400, height: 300), CGSize(width: 1900, height: 1000)] {
            let other = BoardView(frame: CGRect(origin: .zero, size: size))
            // Before it has anything to show, as when a window opens.
            other.viewport = place
            other.show(Desk.four)
            other.layoutSubtreeIfNeeded()
            #expect(other.viewport == place)
        }
        desk.board.viewport = BoardViewport(center: CGPoint(x: CGFloat.nan, y: 0), zoom: 1)
        #expect(desk.board.viewport == place)
    }

    @Test("Looking somewhere else leaves the board as it is when the window changes size")
    func resizes() {
        let desk = Desk()
        desk.board.viewport = BoardViewport(center: CGPoint(x: 200, y: 100), zoom: 1)
        desk.board.setFrameSize(CGSize(width: 620, height: 480))
        desk.board.layoutSubtreeIfNeeded()
        #expect(desk.board.viewport.center == CGPoint(x: 200, y: 100) && desk.board.canvas.frame.size == CGSize(width: 620, height: 480))
    }

    @Test("Pinching keeps what is under the pointer, gives past the limit and comes back")
    func pinches() {
        let desk = Desk(moves: true), board = desk.board, place = desk.middle("bo"), still = board.camera.toBoard(place)
        board.pinch(by: 0.2, at: place, .begins)
        board.pinch(by: 0.2, at: place, .goesOn)
        #expect(abs(board.camera.zoom - 1.44) < 0.001)
        #expect(hypot(board.camera.toBoard(place).x - still.x, board.camera.toBoard(place).y - still.y) < 0.01)
        for _ in 0..<20 { board.pinch(by: 0.3, at: place, .goesOn) }
        #expect(board.camera.zoom > 4 && board.camera.zoom < 5.2)
        board.pinch(by: 0, at: place, .ends)
        board.advance(by: 0.05)
        #expect(board.camera.zoom > 4)
        board.advance(by: 1)
        #expect(board.camera.zoom == 4 && !board.isZooming)
    }

    @Test("The keyboard zooms in steps, two at once also while the first is on its way")
    func steps() {
        let desk = Desk(moves: true), board = desk.board
        #expect(board.zoom(for: desk.key(24, "=", .command)))
        #expect(board.viewport.zoom == 1.25 && board.camera.zoom == 1)
        board.advance(by: 0.02)
        #expect(board.zoom(for: desk.key(24, "+", [.command, .shift])))
        #expect(board.viewport.zoom == 1.5)
        board.advance(by: 1)
        #expect(board.camera.zoom == 1.5)
        #expect(board.zoom(for: desk.key(27, "-", .command)) && board.viewport.zoom == 1.25)
        #expect(board.zoom(for: desk.key(29, "0", .command)) && board.viewport.zoom == 1)
        #expect(board.zoom(for: desk.key(25, "9", .command)))
        #expect(!board.zoom(for: desk.key(24, "=")) && !board.zoom(for: desk.key(0, "a", .command)))
    }

    @Test("A hand on the board stops a glide where it is")
    func interrupted() {
        let desk = Desk(moves: true), board = desk.board
        board.zoomIn(nil)
        board.advance(by: 0.06)
        let zoom = board.camera.zoom
        #expect(zoom > 1 && zoom < 1.25)
        board.press(CGPoint(x: 5, y: 5))
        board.advance(by: 1)
        #expect(board.camera.zoom == zoom && board.glide == nil)
    }

    @Test("With Reduce Motion everything is there at once")
    func reduced() {
        let desk = Desk(moves: false), board = desk.board
        board.zoomIn(nil)
        #expect(board.camera.zoom == 1.25 && board.glide == nil)
        var contents = Desk.four
        contents.things[0].frame.origin.x = 77
        board.show(contents)
        #expect(board.plan.frame(of: "ada")?.minX == 77 && board.settling.isDone)
    }

    @Test("When the owner undoes a move, it glides, and what is new fades in")
    func undone() {
        let desk = Desk(moves: true), board = desk.board
        var contents = Desk.four
        contents.things[0].frame.origin.x = -90
        contents.things.append(BoardThing("new", frame: CGRect(x: 0, y: 400, width: 100, height: 50), .card(BoardCard("New", kind: "Place", icon: "mappin", color: .green))))
        board.show(contents)
        #expect(board.plan.frame(of: "ada")?.minX == 0 && board.settling.fresh == ["new"])
        board.advance(by: 1)
        #expect(board.plan.frame(of: "ada")?.minX == -90 && board.settling.isDone)
    }

    @Test("Nothing moves the view by itself when the board changes")
    func stays() {
        let desk = Desk(), board = desk.board
        board.viewport = BoardViewport(center: CGPoint(x: 900, y: 500), zoom: 1)
        let place = board.viewport
        var contents = Desk.four
        contents.things.removeLast(2)
        board.show(contents)
        #expect(board.viewport == place)
        board.show(BoardContents())
        board.show(contents)
        #expect(board.viewport == place)
    }

    @Test("Scrolling moves the view, and what is held stays under the pointer")
    func scrolls() {
        let desk = Desk(), board = desk.board, before = board.camera.viewport.center, clip = board.scroll.contentView
        let grip = desk.middle("ada")
        desk.drag(grip, by: CGVector(dx: 10, dy: 0), releases: false)
        clip.scroll(to: CGPoint(x: clip.bounds.minX + 70, y: clip.bounds.minY + 30))
        #expect(abs(board.camera.viewport.center.x - before.x - 70) < 0.01 && abs(board.camera.viewport.center.y - before.y - 30) < 0.01)
        #expect(abs(desk.middle("ada").x - grip.x - 10) < 0.01)
    }

    @Test("The empty board shows what the owner gave it, and only then")
    func empty() {
        let board = BoardView(frame: CGRect(x: 0, y: 0, width: 600, height: 400)), words = NSTextField(labelWithString: "Drop a picture here")
        board.emptyView = words
        board.layoutSubtreeIfNeeded()
        #expect(!words.isHidden && abs(words.frame.midX - 300) <= 1 && abs(words.frame.midY - 200) <= 1)
        board.show(Desk.four)
        #expect(words.isHidden)
        board.show(BoardContents())
        #expect(!words.isHidden)
    }

    @Test("A view being worked in lies exactly on its thing, at every zoom and while it moves")
    func work() throws {
        let desk = Desk(), board = desk.board, note = NSTextView()
        board.work(on: "bo", with: note)
        for zoom in [1, 0.5, 2.3] {
            board.viewport = BoardViewport(center: CGPoint(x: 280, y: 60), zoom: zoom)
            let shown = note.convert(note.bounds, to: board), thing = board.camera.toView(board.plan.frame(of: "bo")!)
            #expect(abs(shown.minX - thing.minX) < 0.6 && abs(shown.maxY - thing.maxY) < 0.6 && note.frame.size == BoardCard.size)
        }
        board.show(BoardContents())
        #expect(board.workedOn == nil && note.superview == nil)
    }
}

@Suite("Keyboard and VoiceOver") @MainActor
struct KeyTests {
    /// Notes what it is asked. A question it doesn't support would be kept by AppKit as an error.
    private final class Listener: NSView {
        var asked: Set<String> = []
        override func isAccessibilityHidden() -> Bool { asked.insert("hidden"); return super.isAccessibilityHidden() }
        override func isAccessibilityEnabled() -> Bool { asked.insert("enabled"); return super.isAccessibilityEnabled() }
        override func isAccessibilityFocused() -> Bool { asked.insert("focused"); return super.isAccessibilityFocused() }
        override func isAccessibilitySelected() -> Bool { asked.insert("selected"); return super.isAccessibilitySelected() }
        override func accessibilityLabel() -> String? { asked.insert("label"); return super.accessibilityLabel() }
        override func accessibilityTitle() -> String? { asked.insert("title"); return super.accessibilityTitle() }
        override func accessibilityValue() -> Any? { asked.insert("value"); return super.accessibilityValue() }
        override func accessibilityHelp() -> String? { asked.insert("help"); return super.accessibilityHelp() }
        override func accessibilityIdentifier() -> String { asked.insert("identifier"); return super.accessibilityIdentifier() }
        override func accessibilityWindow() -> Any? { asked.insert("window"); return super.accessibilityWindow() }
    }

    /// One question too many, and AppKit throws away the whole answer: nobody on the board for VoiceOver.
    @Test("Whoever asks for what is on the board asks the views on it nothing more")
    func quiet() {
        let desk = Desk(), board = desk.board, work = Listener(), empty = Listener(), words = Listener(frame: CGRect(x: 0, y: 0, width: 90, height: 20))
        for listener in [work, words] { listener.setAccessibilityElement(true) }
        empty.setFrameSize(CGSize(width: 200, height: 40))
        empty.addSubview(words)
        func reset() { for listener in [work, empty, words] { listener.asked = [] } }
        func heard() -> [Set<String>] { [work, empty, words].map(\.asked) }
        reset()
        _ = NSAccessibility.unignoredChildren(from: [work])
        _ = NSAccessibility.unignoredChildren(from: [empty])
        let needed = heard()

        board.emptyView = empty
        board.work(on: "bo", with: work)
        reset()
        let there = board.accessibilityChildren() ?? []
        #expect(work.asked.isSubset(of: needed[0]), "\(work.asked)")
        #expect(there.first as? NSView === work && there.count == 1 + desk.owner.contents.things.count + desk.owner.contents.threads.count)
        _ = board.accessibilitySelectedChildren()
        board.show(BoardContents())
        reset()
        let nobody = board.accessibilityChildren() ?? []
        #expect(nobody.count == 1 && nobody.first as? NSView === words, "The words, and not what holds them")
        for (asked, may) in zip(heard(), needed) { #expect(asked.isSubset(of: may), "\(asked.subtracting(may))") }
    }

    @Test("Tab goes through everything row by row, and then on")
    func tabs() {
        let desk = Desk(), board = desk.board
        var seen: [BoardID] = []
        while board.take(desk.key(48, "\t")), seen.count < 9 { seen.append(contentsOf: board.picked) }
        #expect(seen == ["ada", "bo", "cy", "di"])
        #expect(board.take(desk.key(48, "\t", .shift)) && board.picked == ["cy"])
    }

    @Test("A held arrow key is one step to undo, ended by letting go")
    func nudges() {
        let desk = Desk(), board = desk.board
        board.picked = ["ada"]
        for _ in 0..<7 { #expect(board.take(desk.arrow(.right))) }
        #expect(board.take(desk.arrow(.down, .shift)))
        #expect(board.plan.frame(of: "ada")?.origin == CGPoint(x: 7, y: 10) && desk.owner.moves.isEmpty)
        board.keyUp(with: desk.arrow(.down, isDown: false))
        #expect(desk.owner.moves == [BoardMove(things: ["ada"], by: CGVector(dx: 7, dy: 10))])
        board.keyUp(with: desk.arrow(.down, isDown: false))
        #expect(desk.owner.moves.count == 1)
    }

    @Test("Where nothing may move, the arrows go from thing to thing. With Option they always do.")
    func walks() {
        let desk = Desk(), board = desk.board
        board.picked = ["ada"]
        #expect(board.take(desk.arrow(.right, .option)) && board.picked == ["bo"])
        desk.owner.movesAnything = false
        #expect(board.take(desk.arrow(.right)) && board.picked == ["cy"])
        #expect(board.take(desk.arrow(.right)) && board.picked == ["cy"] && desk.owner.moves.isEmpty)
    }

    @Test("Threads can be reached, and lead to the thing at their other end")
    func threads() {
        let desk = Desk(), board = desk.board
        board.picked = ["ada"]
        #expect(board.take(desk.key(48, "\t", .option)) && board.picked == ["ada-bo"])
        #expect(board.take(desk.key(48, "\t", .option)) && board.picked == ["ada-di"])
        #expect(board.take(desk.key(48, "\t")) && board.picked == ["di"])
    }

    @Test("Return asks to open and Delete asks to remove, and without anything picked Delete isn't ours")
    func asks() {
        let desk = Desk(), board = desk.board
        #expect(!board.take(desk.key(51, "\u{7F}")))
        board.picked = ["bo"]
        #expect(board.take(desk.key(36, "\r")) && board.take(desk.key(51, "\u{7F}")))
        #expect(desk.owner.opened == ["bo"] && desk.owner.removed == [["bo"]] && board.contents.things.count == 4)
    }

    @Test("What the keyboard goes to comes into sight")
    func reveals() {
        let desk = Desk(size: CGSize(width: 320, height: 240)), board = desk.board
        board.viewport = BoardViewport(center: CGPoint(x: 90, y: 40), zoom: 1)
        board.picked = ["ada"]
        #expect(board.take(desk.arrow(.right, .option)) && board.take(desk.arrow(.right, .option)))
        #expect(board.camera.visible.contains(board.plan.frame(of: "cy")!))
    }

    @Test("Everything has a name, a place of 44 points or more, and stays the same element")
    func spoken() throws {
        let desk = Desk(), board = desk.board
        board.viewport = BoardViewport(center: CGPoint(x: 300, y: 100), zoom: 0.12)
        let all = try #require(board.accessibilityChildren() as? [SpokenThing])
        #expect(all.map { $0.accessibilityLabel() } == [
            "Ada, Person", "Bo, Person", "Cy, Person", "Di, Person", "Ada to Bo, sister", "Ada to Di", "Bo to a loose end",
        ])
        #expect(all.allSatisfy { $0.shown.width >= 44 && $0.shown.height >= 44 })
        board.show(Desk.four)
        #expect(board.accessibilityChildren()?.first as? SpokenThing === all[0])
        #expect(all[0].accessibilityPerformPress() && board.picked == ["ada"] && all[0].isAccessibilitySelected())
        #expect(all[0].accessibilityPerformPress() && desk.owner.opened == ["ada"])
    }

    @Test("VoiceOver can move things and tie threads, and only offers what is allowed")
    func actions() throws {
        let desk = Desk(), board = desk.board, ada = try #require(board.spoken("ada")), cy = try #require(board.spoken("cy"))
        func names(_ element: SpokenThing) -> [String] { element.accessibilityCustomActions()?.map(\.name) ?? [] }
        #expect(names(ada) == ["Move left", "Move right", "Move up", "Move down"])
        #expect(ada.accessibilityCustomActions()?[1].handler?() == true)
        #expect(desk.owner.moves == [BoardMove(things: ["ada"], by: CGVector(dx: 40, dy: 0))])
        (desk.owner.movesAnything, desk.owner.ties) = (false, true)
        #expect(names(ada) == ["Start a thread here"])
        #expect(ada.accessibilityCustomActions()?[0].handler?() == true)
        #expect(names(cy) == ["Tie the thread from Ada, Person here", "Start a thread here"])
        #expect(cy.accessibilityCustomActions()?[0].handler?() == true)
        #expect(desk.owner.tied == [["ada", "cy"]] && names(cy) == ["Start a thread here"])
    }
}
