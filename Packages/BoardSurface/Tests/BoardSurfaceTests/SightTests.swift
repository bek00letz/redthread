import AppKit
import Testing
@testable import BoardSurface

/// What is in sight when something around the board changes: the window, a panel on either side, a toolbar, or who is on it.
@Suite("What stays in sight") @MainActor
struct SightTests {
    /// A toolbar, and every state of a sidebar and a panel that lie over the board.
    static let covers = [(0, 0), (240, 0), (0, 300), (240, 300)].map { NSEdgeInsets(top: 52, left: $0.0, bottom: 0, right: $0.1) }
    nonisolated static let widths: [CGFloat] = [560, 700, 840, 1080, 1440, 2200]

    private func cover(_ board: BoardView, _ insets: NSEdgeInsets) {
        board.additionalSafeAreaInsets = insets
        board.layoutSubtreeIfNeeded()
    }

    private func free(_ board: BoardView) -> CGRect {
        let insets = board.additionalSafeAreaInsets
        return CGRect(x: insets.left, y: insets.top, width: board.bounds.width - insets.left - insets.right, height: board.bounds.height - insets.top - insets.bottom)
    }

    /// As small as four cards still can be read there. In less room the board shows its beginning.
    private func fits(_ board: BoardView) -> Bool { board.camera.fitting(board.plan.bounds!, margins: board.margins).zoom >= board.readable }

    private func hidden(_ board: BoardView) -> [BoardID] {
        board.contents.things.map(\.id).filter { !free(board).insetBy(dx: -0.01, dy: -0.01).contains(board.place(of: $0)!) }
    }

    /// Whichever comes first, the board's contents or what lies over it, and also when it changes afterwards.
    @Test("Everything that fits is in sight, at every width and with every panel", arguments: widths)
    func opens(width: CGFloat) {
        for moves in [false, true] { for before in Self.covers { for after in Self.covers {
            let board = BoardView(frame: CGRect(x: 0, y: 0, width: width, height: 700))
            board.movesInTests = moves
            cover(board, before)
            board.open(at: nil)
            board.show(Desk.four)
            #expect(!fits(board) || hidden(board).isEmpty, "\(width), \(before)")
            board.canvas.wasDrawn = true
            cover(board, after)
            board.advance(by: 5)
            #expect(!fits(board) || hidden(board).isEmpty, "\(width), \(before), then \(after)")
            for other in Self.widths {
                board.setFrameSize(CGSize(width: other, height: 640))
                board.layoutSubtreeIfNeeded()
                #expect(!fits(board) || hidden(board).isEmpty, "\(width), \(before), then \(after), and \(other) wide")
            }
            #expect(board.chosenViewport == nil, "Nobody moved it")
        } } }
    }

    @Test("What is still in sight doesn't move when a panel comes")
    func calm() {
        let desk = Desk(size: CGSize(width: 1700, height: 700)), board = desk.board, was = board.viewport
        cover(board, NSEdgeInsets(top: 0, left: 240, bottom: 0, right: 0))
        #expect(board.viewport == was && hidden(board).isEmpty)
    }

    @Test("A view the author moved isn't moved back, until they ask for everything")
    func theirs() {
        let ways: [(BoardView) -> Void] = [
            { $0.scroll.contentView.scroll(to: CGPoint(x: $0.scroll.contentView.bounds.minX + 170, y: $0.scroll.contentView.bounds.minY + 30)) },
            { $0.pinch(by: 0.4, at: CGPoint(x: 300, y: 300), .begins); $0.pinch(by: 0, at: CGPoint(x: 300, y: 300), .ends) },
            { $0.zoomIn(nil) },
            { $0.handMoved(to: BoardViewport(center: CGPoint(x: 700, y: 90), zoom: 1)) },
            { $0.open(at: BoardViewport(center: CGPoint(x: 640, y: 80), zoom: 1.5)) },
        ]
        for (number, move) in ways.enumerated() {
            let desk = Desk(), board = desk.board
            move(board)
            let theirs = board.viewport
            #expect(board.chosenViewport == theirs, "\(number)")
            for insets in Self.covers + Self.covers.reversed() {
                cover(board, insets)
                #expect(board.viewport == theirs, "\(number)")
            }
            var contents = Desk.four
            contents.things.append(BoardThing("far", frame: CGRect(x: -900, y: 0, width: 184, height: 58), contents.things[0].face))
            board.show(contents)
            #expect(board.viewport == theirs, "\(number), somebody new")
            board.zoomToFit(nil)
            #expect(board.chosenViewport == nil && hidden(board).isEmpty, "\(number)")
            cover(board, Self.covers[3])
            #expect(hidden(board).isEmpty, "\(number), and it stays so")
        }
    }

    @Test("Whoever is picked never ends up under a panel, also in a view the author moved")
    func picked() {
        for id in ["ada", "bo", "cy", "di"] as [BoardID] { for insets in Self.covers { for width in [800, 900, 1300] as [CGFloat] {
            let desk = Desk(), board = desk.board
            board.viewport = BoardViewport(center: CGPoint(x: 340, y: 120), zoom: 1)
            board.picked = [id]
            cover(board, insets)
            #expect(!hidden(board).contains(id), "\(id), \(insets)")
            board.setFrameSize(CGSize(width: width, height: 600))
            board.layoutSubtreeIfNeeded()
            #expect(!hidden(board).contains(id), "\(id), \(insets), \(width)")
        } } }
        // Somebody the author went away from isn't fetched back.
        let desk = Desk(), board = desk.board
        board.picked = ["cy"]
        board.viewport = BoardViewport(center: CGPoint(x: -300, y: 0), zoom: 1)
        let was = board.viewport
        cover(board, Self.covers[3])
        #expect(board.viewport == was)
    }

    @Test("Somebody who is found later is seen too, once the hand lets go")
    func news() {
        for isBusy in [false, true] {
            let desk = Desk(size: CGSize(width: 840, height: 700)), board = desk.board, was = board.viewport
            var contents = Desk.four
            contents.things.append(BoardThing("greta", frame: CGRect(x: -300, y: 0, width: 184, height: 58), contents.things[0].face))
            if isBusy { board.press(desk.middle("ada")) }
            board.show(contents)
            #expect((board.viewport == was) == isBusy)
            if isBusy { board.release() }
            #expect(hidden(board).isEmpty && board.chosenViewport == nil)
        }
        // Whoever arrives in sight moves nothing.
        let desk = Desk(), board = desk.board, was = board.viewport
        var contents = Desk.four
        contents.things.append(BoardThing("greta", frame: CGRect(x: 300, y: 200, width: 184, height: 58), contents.things[0].face))
        board.show(contents)
        #expect(board.viewport == was)
    }

    /// Everybody somewhere else, as when a tie comes or goes and the board is arranged anew.
    private func arranged(_ places: [(CGFloat, CGFloat)]) -> BoardContents {
        var contents = Desk.four
        for (index, place) in places.enumerated() { contents.things[index].frame.origin = CGPoint(x: place.0, y: place.1) }
        contents.threads.removeAll { $0.id == "bo-end" }
        return contents
    }

    @Test("When the board is arranged anew everybody is in sight, and whoever is picked stays where they were", arguments: [840, 1080, 1700] as [CGFloat])
    func arrangedAnew(width: CGFloat) {
        for insets in Self.covers { for picks in [[], ["ada"], ["cy"], ["ada-bo"]] as [Set<BoardID>] {
            let desk = Desk(size: CGSize(width: width, height: 700), moves: true), board = desk.board
            cover(board, insets)
            board.advance(by: 5)
            guard fits(board) else { continue }
            board.canvas.wasDrawn = true
            board.picked = picks
            let was = desk.middle("cy"), old = board.camera
            board.show(arranged([(-420, 300), (-170, 300), (80, 300), (-200, 500)]))
            // Cards and view are on one spring: nobody runs ahead, and with the same zoom the one who is picked doesn't move at all.
            var most: CGFloat = 0
            for _ in 0..<60 {
                board.advance(by: 1 / 60)
                if board.camera.zoom == old.zoom { most = max(most, hypot(desk.middle("cy").x - was.x, desk.middle("cy").y - was.y)) }
            }
            #expect(board.glide == nil && hidden(board).isEmpty && board.chosenViewport == nil, "\(insets), \(picks)")
            if width == 1700, insets.left == 0, insets.right == 0, picks == ["cy"] { #expect(most < 0.5, "\(most)") }
        } }
    }

    @Test("Showing somebody on a board that is seen whole is no view the author chose")
    func revealing() {
        let desk = Desk(size: CGSize(width: 840, height: 700), moves: true), board = desk.board
        board.canvas.wasDrawn = true
        // Asked while everybody is still on their way.
        board.show(arranged([(-420, 300), (-170, 300), (80, 300), (-200, 60)]))
        board.picked = ["ada-bo"]
        board.reveal("ada-bo")
        #expect(board.chosenViewport == nil)
        board.advance(by: 5)
        #expect(hidden(board).isEmpty)
    }

    @Test("What only goes back to its place moves nothing else")
    func goesBack() {
        let desk = Desk(), board = desk.board, was = board.viewport
        board.picked = ["di"]
        board.show(arranged([(0, 0), (250, 0), (500, 0), (300, 200)]))
        #expect(board.viewport == was)
    }

    /// Any order of changes, with the author moving the view now and then.
    @Test("Whatever happens in whatever order", arguments: 0..<40)
    func anyOrder(seed: UInt64) {
        var dice = ThrownDice(seed: seed)
        let desk = Desk(size: CGSize(width: Self.widths.randomElement(using: &dice)!, height: 700), moves: seed % 2 == 0), board = desk.board
        var contents = Desk.four, counter = 0, isTheirs = false
        contents.threads = []
        board.show(contents)
        board.canvas.wasDrawn = true
        for step in 0..<60 {
            var goesWithout: Set<BoardID> = [], names: [BoardID: BoardID] = [:]
            let theirs = isTheirs ? board.viewport : nil, sighted = Set(board.contents.things.map(\.id)).subtracting(hidden(board))
            var isArranged = false
            switch Int.random(in: 0..<9, using: &dice) {
            case 0: cover(board, Self.covers.randomElement(using: &dice)!)
            case 1: board.picked = Set([contents.things.randomElement(using: &dice)!.id])
            case 2: board.picked = []
            case 3:
                board.zoomToFit(nil)
                isTheirs = false
            case 4:
                isTheirs = true
                board.handMoved(to: BoardViewport(center: CGPoint(x: .random(in: -200...600, using: &dice), y: .random(in: -100...300, using: &dice)), zoom: 1))
            case 5:
                counter += 1
                contents.things.append(BoardThing(BoardID("new\(counter)"), frame: .zero, contents.things[0].face))
                isArranged = true
            case 6 where contents.things.count > 2:
                goesWithout = [contents.things.remove(at: .random(in: contents.things.indices, using: &dice)).id]
                isArranged = true
            case 7:
                // Another name brings another identity.
                counter += 1
                let index = Int.random(in: contents.things.indices, using: &dice), old = contents.things[index], new = BoardID("new\(counter)")
                contents.things[index] = BoardThing(new, frame: old.frame, old.face)
                names[old.id] = new
                isArranged = true
            default: isArranged = true
            }
            let picked = board.picked
            if isArranged {
                let left = CGFloat.random(in: -500...500, using: &dice), across = Int.random(in: 1...3, using: &dice)
                for index in contents.things.indices {
                    contents.things[index].frame = CGRect(origin: CGPoint(x: left + CGFloat(index % across) * 230, y: CGFloat(index / across) * 90), size: BoardCard.size)
                }
                board.show(contents) { names[$0] ?? $0 }
            }
            if Bool.random(using: &dice) { board.advance(by: 0.05) } else { board.advance(by: 5) }
            var there = board.camera
            there.viewport = board.viewport
            let free = there.visibleFree(board.margins).insetBy(dx: -0.01, dy: -0.01)
            if !isTheirs, board.camera.fitting(board.contents.things.map(\.frame).reduce(.null) { $0.union($1) }, margins: board.margins).zoom >= board.readable {
                #expect(contents.things.allSatisfy { free.contains($0.frame) }, "\(seed), \(step)")
            }
            if isArranged, board.glide != nil || !board.canMove, let one = picked.subtracting(goesWithout).first, sighted.contains(one) {
                let frame = contents.things.first { $0.id == names[one] ?? one }!.frame
                #expect(free.contains(frame), "\(seed), \(step): \(one)")
                if let theirs, isIn(theirs, frame, board) { #expect(isSame(board.viewport, theirs), "\(seed), \(step)") }
            } else if isArranged, let theirs, picked.isEmpty { #expect(isSame(board.viewport, theirs), "\(seed), \(step)") }
            board.advance(by: 5)
        }
    }

    private func isSame(_ one: BoardViewport, _ other: BoardViewport) -> Bool { isNear(one.center, other.center) && isNear(one.zoom, other.zoom, 0.0001) }

    private func isIn(_ view: BoardViewport, _ frame: CGRect, _ board: BoardView) -> Bool {
        var there = board.camera
        there.viewport = view
        return there.visibleFree(board.margins).contains(frame)
    }

    @Test("Somebody to be shown before the board has a size is in sight once it has one")
    func soughtEarly() {
        let board = BoardView(frame: .zero)
        board.open(at: BoardViewport(center: CGPoint(x: 3000, y: 3000), zoom: 1))
        board.show(Desk.four)
        board.picked = ["ada"]
        board.reveal("ada")
        board.setFrameSize(CGSize(width: 900, height: 600))
        cover(board, Self.covers[3])
        #expect(!hidden(board).contains("ada"))
    }

    @Test("Whoever asks what is in sight before the board was laid out gets the truth")
    func askedEarly() {
        let board = BoardView(frame: CGRect(x: 0, y: 0, width: 900, height: 600))
        #expect(board.visible.size == CGSize(width: 900, height: 600))
    }

    @Test("A right click where nothing can be done opens no menu")
    func emptyMenu() {
        final class Nothing: BoardOwner { func board(_ board: BoardView, menuFor picked: Set<BoardID>, at place: CGPoint) -> NSMenu? { NSMenu() } }
        let desk = Desk(), owner = Nothing()
        desk.board.owner = owner
        #expect(desk.board.menu(at: CGPoint(x: 5, y: 5)) == nil && desk.board.menu(at: desk.middle("ada")) == nil)
    }
}

/// The same throws every time.
private struct ThrownDice: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
