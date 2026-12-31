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
