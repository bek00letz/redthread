import AppKit

/// A finished move. Everything in it moved by the same way, and it is one step to undo.
public struct BoardMove: Equatable, Sendable {
    public let things: Set<BoardID>
    public let by: CGVector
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

    /// Whether a thread may go from one thing to another, or, with nil, start there at all.
    func board(_ board: BoardView, mayTie from: BoardID, to: BoardID?) -> Bool
    func board(_ board: BoardView, didTie from: BoardID, to: BoardID)

    /// Things and threads.
    func board(_ board: BoardView, didPick picked: Set<BoardID>)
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
    public func board(_ board: BoardView, mayTie from: BoardID, to: BoardID?) -> Bool { false }
    public func board(_ board: BoardView, didTie from: BoardID, to: BoardID) {}
    public func board(_ board: BoardView, didPick picked: Set<BoardID>) {}
    public func board(_ board: BoardView, asksToOpen id: BoardID) {}
    public func board(_ board: BoardView, asksToRemove picked: Set<BoardID>) {}
    public func board(_ board: BoardView, menuFor picked: Set<BoardID>, at place: CGPoint) -> NSMenu? { nil }
}
