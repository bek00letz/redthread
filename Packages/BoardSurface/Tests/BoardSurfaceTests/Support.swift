import AppKit
import PracticeBoard
import ProjectEditor
import Testing
@testable import BoardSurface

/// The app's own pastels, so what is tested and pictured is what the author will see.
extension PracticeBoard.Colors {
    static var own: Self {
        Self(person: Pastel.lavender.choice.chosen, place: Pastel.pistachio.choice.chosen, question: Pastel.butter.choice.chosen, note: Pastel.peach.choice.chosen)
    }
}

/// An owner that writes down what it is told and does what the test wants.
@MainActor
final class PracticeOwner: BoardOwner {
    var contents: BoardContents
    var accepts = true, movesAnything = true, ties = false
    var moves: [BoardMove] = [], tied: [[BoardID]] = [], picked: [Set<BoardID>] = [], opened: [BoardID] = [], removed: [Set<BoardID>] = []
    var asked = 0

    init(_ contents: BoardContents) { self.contents = contents }

    func board(_ board: BoardView, mayMove things: Set<BoardID>) -> Bool { asked += 1; return movesAnything }

    func board(_ board: BoardView, didMove move: BoardMove) {
        moves.append(move)
        guard accepts else { return }
        for index in contents.things.indices where move.things.contains(contents.things[index].id) {
            contents.things[index].frame = contents.things[index].frame.offsetBy(dx: move.by.dx, dy: move.by.dy)
        }
        board.show(contents)
    }

    func board(_ board: BoardView, mayTie from: BoardID, to: BoardID?) -> Bool { ties }
    func board(_ board: BoardView, didTie from: BoardID, to: BoardID) { tied.append([from, to]) }
    func board(_ board: BoardView, didPick picked: Set<BoardID>) { self.picked.append(picked) }
    func board(_ board: BoardView, asksToOpen id: BoardID) { opened.append(id) }
    func board(_ board: BoardView, asksToRemove picked: Set<BoardID>) { removed.append(picked) }
}

@MainActor
struct Desk {
    let board: BoardView
    let owner: PracticeOwner

    /// Three cards in a row and one below, at actual size and with their middle in the middle.
    init(_ contents: BoardContents = Desk.four, size: CGSize = CGSize(width: 1000, height: 700), moves: Bool = false) {
        board = BoardView(frame: CGRect(origin: .zero, size: size))
        owner = PracticeOwner(contents)
        board.owner = owner
        board.movesInTests = moves
        board.layoutSubtreeIfNeeded()
        board.show(contents)
    }

    static var four: BoardContents {
        func card(_ id: BoardID, _ name: String, _ x: CGFloat, _ y: CGFloat) -> BoardThing {
            BoardThing(id, frame: CGRect(origin: CGPoint(x: x, y: y), size: BoardCard.size), .card(BoardCard(name, kind: "Person", icon: "person", color: .systemPurple)))
        }
        return BoardContents(things: [card("ada", "Ada", 0, 0), card("bo", "Bo", 250, 0), card("cy", "Cy", 500, 0), card("di", "Di", 37, 200)], threads: [
            BoardThread("ada-bo", from: .thing("ada"), to: .thing("bo"), label: "sister"),
            BoardThread("ada-di", from: .thing("ada"), to: .thing("di")),
            BoardThread("bo-end", from: .thing("bo"), to: .loose(CGPoint(x: 350, y: 250))),
        ])
    }

    func middle(_ id: BoardID) -> CGPoint {
        let frame = board.camera.toView(board.plan.frame(of: id)!)
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    /// Slowly, in steps, so what helps lining up can do so.
    func drag(_ from: CGPoint, by way: CGVector, isFree: Bool = true, releases: Bool = true) {
        board.press(from)
        for step in 1...10 {
            let part = CGFloat(step) / 10
            board.drag(to: CGPoint(x: from.x + way.dx * part, y: from.y + way.dy * part), at: Double(step), isFree: isFree)
        }
        if releases { board.release() }
    }

    func key(_ code: UInt16, _ characters: String, _ flags: NSEvent.ModifierFlags = [], isDown: Bool = true) -> NSEvent {
        NSEvent.keyEvent(
            with: isDown ? .keyDown : .keyUp, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
            characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code
        )!
    }

    func arrow(_ direction: Direction, _ flags: NSEvent.ModifierFlags = [], isDown: Bool = true) -> NSEvent {
        let (code, key): (UInt16, Int) = switch direction {
        case .left: (123, NSLeftArrowFunctionKey)
        case .right: (124, NSRightArrowFunctionKey)
        case .down: (125, NSDownArrowFunctionKey)
        case .up: (126, NSUpArrowFunctionKey)
        }
        return self.key(code, String(UnicodeScalar(key)!), flags, isDown: isDown)
    }
}
