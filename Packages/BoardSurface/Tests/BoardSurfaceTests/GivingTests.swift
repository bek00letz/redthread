import AppKit
import Testing
@testable import BoardSurface

@Suite("Giving one thing to another") @MainActor
struct GivingTests {
    private func frame(_ id: BoardID, _ desk: Desk) -> CGRect { desk.board.plan.frame(of: id)! }

    @Test("Let go on a thing that answers, it is given and goes back to where it lay")
    func given() {
        let desk = Desk(), home = frame("ada", desk)
        desk.owner.takers = ["bo"]
        desk.drag(desk.middle("ada"), by: CGVector(dx: 250, dy: 4), releases: false)
        #expect(desk.board.answering == "bo")
        desk.board.release()
        #expect(desk.owner.given.map(\.things) == [["ada"]] && desk.owner.given.map(\.to) == ["bo"])
        #expect(desk.owner.moves.isEmpty && desk.board.answering == nil)
        #expect(frame("ada", desk) == home)
    }

    @Test("Lying on top of a thing is not giving, as long as the pointer isn't on it")
    func onlyThePointerCounts() {
        let desk = Desk()
        desk.owner.takers = ["bo"]
        // Held at its left edge, most of it lies on the other, and the pointer beside it.
        let left = CGPoint(x: desk.middle("ada").x - 85, y: desk.middle("ada").y)
        desk.drag(left, by: CGVector(dx: 235, dy: 0), releases: false)
        #expect(frame("ada", desk).intersection(frame("bo", desk)).width > 140)
        #expect(desk.board.answering == nil)
        desk.board.release()
        #expect(desk.owner.given.isEmpty && desk.owner.moves.count == 1)
    }

    @Test("A thing that takes nothing never answers, and Escape gives nothing")
    func refused() {
        let desk = Desk()
        desk.drag(desk.middle("ada"), by: CGVector(dx: 250, dy: 0))
        #expect(desk.owner.given.isEmpty && desk.owner.moves.count == 1)
        let other = Desk()
        other.owner.takers = ["bo"]
        other.drag(other.middle("ada"), by: CGVector(dx: 250, dy: 0), releases: false)
        #expect(other.board.take(other.key(53, "\u{1B}")))
        other.board.release()
        #expect(other.owner.given.isEmpty && other.owner.moves.isEmpty)
    }

    @Test("Held outside the board, somebody there can take it, and is told when it no longer is")
    func outside() {
        let desk = Desk(), home = frame("ada", desk)
        desk.owner.takesOutside = true
        desk.drag(desk.middle("ada"), by: CGVector(dx: 1200, dy: 0), releases: false)
        #expect(desk.owner.heldOutside.last.flatMap(\.self) != nil)
        #expect(!desk.board.hand.pullsAtEdges, "The board would scroll away under the hand")
        desk.board.release()
        #expect(desk.owner.givenOutside == [["ada"]] && desk.owner.moves.isEmpty)
        #expect(desk.owner.heldOutside.last == .some(nil))
        #expect(frame("ada", desk) == home)
    }

    @Test("A double click on empty ground asks for something new there, and Return in the middle")
    func new() throws {
        let desk = Desk(), place = CGPoint(x: 40, y: 40)
        desk.board.press(place)
        desk.board.release(clicks: 1)
        #expect(desk.owner.news.isEmpty)
        desk.board.press(place)
        desk.board.release(clicks: 2)
        #expect(desk.owner.news == [desk.board.camera.toBoard(place)])
        #expect(desk.board.take(desk.key(36, "\r")))
        #expect(desk.owner.news.last == desk.board.camera.toBoard(desk.board.middle))
    }

    @Test("What is dragged from elsewhere lands on the ground, or on a thing that answers first")
    func fromElsewhere() {
        let desk = Desk(), board = desk.board
        desk.owner.takers = ["bo"]
        func drag(_ place: CGPoint) -> PracticeDrag { PracticeDrag(at: board.convert(place, to: nil)) }
        #expect(board.draggingEntered(drag(CGPoint(x: 30, y: 30))) == .copy && board.answering == nil)
        #expect(board.draggingUpdated(drag(desk.middle("bo"))) == .copy && board.answering == "bo")
        board.draggingExited(nil)
        #expect(board.answering == nil)
        #expect(board.performDragOperation(drag(desk.middle("bo"))))
        // One that doesn't take it is only ground to lie on.
        #expect(board.performDragOperation(drag(desk.middle("ada"))))
        #expect(desk.owner.dropped.map(\.on) == ["bo", nil])
        #expect(desk.owner.dropped[1].at == board.camera.toBoard(desk.middle("ada")))
    }
}
