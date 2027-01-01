import AppKit

/// A finished move. Everything in it moved by the same way, and it is one step to undo.
public struct BoardMove: Equatable, Sendable {
    public let things: Set<BoardID>
    public let by: CGVector
}

public enum BoardWay: CaseIterable, Sendable { case left, right, up, down }

/// Where an arrow key leads.
public enum BoardStep: Equatable, Sendable {
    case to(BoardID)
    /// This is the last one that way.
    case stay
}

/// Decides what the author's hand on the board means. The board itself opens, moves and changes nothing.
///
/// What the owner shows is the truth. After `didMove` or `didTie` the board shows what the owner showed it last, so the
/// owner calls `show` before returning. If it doesn't, things glide back to where they were.
@MainActor
public protocol BoardOwner: AnyObject {
    /// Asked when the hand starts to move something. A drawn family tree says no.
    func board(_ board: BoardView, mayMove things: Set<BoardID>) -> Bool
    func board(_ board: BoardView, didMove move: BoardMove)
    /// Something that may be made larger or smaller was. It is one step to undo.
    func board(_ board: BoardView, didSize id: BoardID, to frame: CGRect)

    /// Whether a thread may go from one thing to another, or, with nil, start there at all.
    func board(_ board: BoardView, mayTie from: BoardID, to: BoardID?) -> Bool
    func board(_ board: BoardView, didTie from: BoardID, to: BoardID)

    /// Whether what the hand holds may be let go on another thing, which then takes it. Only the pointer on that thing counts,
    /// never lying close or on top, and the thing answers before anything is let go: it comes to the front with a ring.
    func board(_ board: BoardView, mayGive things: Set<BoardID>, to id: BoardID) -> Bool
    /// They were let go there, and are on their way back to where they lay.
    func board(_ board: BoardView, didGive things: Set<BoardID>, to id: BoardID)
    /// The hand holds these outside the board, and whoever is there may take them. With nil it no longer does.
    /// - Parameter place: in the window.
    func board(_ board: BoardView, holds things: Set<BoardID>, outsideAt place: CGPoint?) -> Bool
    func board(_ board: BoardView, didGive things: Set<BoardID>, outsideAt place: CGPoint)

    /// Something is dragged here from elsewhere.
    /// - Parameter id: what the pointer is on. If the owner says yes, that thing answers.
    func board(_ board: BoardView, mayTake drag: any NSDraggingInfo, on id: BoardID?) -> NSDragOperation
    /// - Parameter place: where on the board.
    func board(_ board: BoardView, take drag: any NSDraggingInfo, on id: BoardID?, at place: CGPoint) -> Bool

    /// A double click on empty ground, or Return with nothing picked.
    func board(_ board: BoardView, asksForNewAt place: CGPoint)

    /// Where an arrow key leads from here, on a board whose things stand in an order of their own. There the arrow keys go around
    /// and move nothing, and Option with one is left to the owner. Nil for a board that finds the nearest one that way.
    /// - Parameter id: nil while nothing is picked.
    func board(_ board: BoardView, goesFrom id: BoardID?, _ way: BoardWay) -> BoardStep?

    /// The author looks elsewhere, or from nearer or further.
    func boardDidLook(_ board: BoardView)

    /// Things and threads.
    func board(_ board: BoardView, didPick picked: Set<BoardID>)
    /// A click that moved nothing and added nothing to what is picked. Not told when the hand goes on to drag, so whatever is
    /// shown for it never comes between.
    func board(_ board: BoardView, didClick id: BoardID)
    /// A double click, or Return.
    func board(_ board: BoardView, asksToOpen id: BoardID)
    /// The Delete key.
    func board(_ board: BoardView, asksToRemove picked: Set<BoardID>)
    /// - Parameter place: where on the board. Nothing is picked when it was asked for on empty ground.
    func board(_ board: BoardView, menuFor picked: Set<BoardID>, at place: CGPoint) -> NSMenu?
}

extension BoardOwner {
    public func board(_ board: BoardView, mayMove things: Set<BoardID>) -> Bool { true }
    public func board(_ board: BoardView, didMove move: BoardMove) {}
    public func board(_ board: BoardView, didSize id: BoardID, to frame: CGRect) {}
    public func board(_ board: BoardView, mayTie from: BoardID, to: BoardID?) -> Bool { false }
    public func board(_ board: BoardView, didTie from: BoardID, to: BoardID) {}
    public func board(_ board: BoardView, mayGive things: Set<BoardID>, to id: BoardID) -> Bool { false }
    public func board(_ board: BoardView, didGive things: Set<BoardID>, to id: BoardID) {}
    public func board(_ board: BoardView, holds things: Set<BoardID>, outsideAt place: CGPoint?) -> Bool { false }
    public func board(_ board: BoardView, didGive things: Set<BoardID>, outsideAt place: CGPoint) {}
    public func board(_ board: BoardView, mayTake drag: any NSDraggingInfo, on id: BoardID?) -> NSDragOperation { [] }
    public func board(_ board: BoardView, take drag: any NSDraggingInfo, on id: BoardID?, at place: CGPoint) -> Bool { false }
    public func board(_ board: BoardView, goesFrom id: BoardID?, _ way: BoardWay) -> BoardStep? { nil }
    public func boardDidLook(_ board: BoardView) {}
    public func board(_ board: BoardView, asksForNewAt place: CGPoint) {}
    public func board(_ board: BoardView, didPick picked: Set<BoardID>) {}
    public func board(_ board: BoardView, didClick id: BoardID) {}
    public func board(_ board: BoardView, asksToOpen id: BoardID) {}
    public func board(_ board: BoardView, asksToRemove picked: Set<BoardID>) {}
    public func board(_ board: BoardView, menuFor picked: Set<BoardID>, at place: CGPoint) -> NSMenu? { nil }
}
