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

func isNear(_ a: CGPoint, _ b: CGPoint, _ most: CGFloat = 0.01) -> Bool { hypot(a.x - b.x, a.y - b.y) <= most }
func isNear(_ a: CGFloat, _ b: CGFloat, _ most: CGFloat = 0.01) -> Bool { abs(a - b) <= most }

/// An owner that writes down what it is told and does what the test wants.
@MainActor
final class PracticeOwner: BoardOwner {
    var contents: BoardContents
    var accepts = true, movesAnything = true, ties = false
    var moves: [BoardMove] = [], tied: [[BoardID]] = [], picked: [Set<BoardID>] = [], opened: [BoardID] = [], clicked: [BoardID] = [], removed: [Set<BoardID>] = []
    var asked = 0, looked = 0
    /// Where the arrow keys lead, for an owner with an order of its own.
    var order: [BoardID]?
    /// Things that take others, and what they were given.
    var takers: Set<BoardID> = [], given: [(things: Set<BoardID>, to: BoardID)] = [], news: [CGPoint] = []
    /// Somebody outside the board takes what is held, and was given it.
    var takesOutside = false, heldOutside: [CGPoint?] = [], givenOutside: [Set<BoardID>] = []
    var dropped: [(on: BoardID?, at: CGPoint)] = []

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

    var sizes: [(id: BoardID, frame: CGRect)] = []

    func board(_ board: BoardView, didSize id: BoardID, to frame: CGRect) {
        sizes.append((id, frame))
        guard accepts, let index = contents.things.firstIndex(where: { $0.id == id }) else { return }
        contents.things[index].frame = frame
        board.show(contents)
    }

    func board(_ board: BoardView, mayTie from: BoardID, to: BoardID?) -> Bool { ties }
    func board(_ board: BoardView, didTie from: BoardID, to: BoardID) { tied.append([from, to]) }
    func board(_ board: BoardView, mayGive things: Set<BoardID>, to id: BoardID) -> Bool { takers.contains(id) }
    func board(_ board: BoardView, didGive things: Set<BoardID>, to id: BoardID) { given.append((things, id)) }
    func board(_ board: BoardView, holds things: Set<BoardID>, outsideAt place: CGPoint?) -> Bool { heldOutside.append(place); return takesOutside }
    func board(_ board: BoardView, didGive things: Set<BoardID>, outsideAt place: CGPoint) { givenOutside.append(things) }
    func boardDidLook(_ board: BoardView) { looked += 1 }
    func board(_ board: BoardView, goesFrom id: BoardID?, _ way: BoardWay) -> BoardStep? {
        guard let order else { return nil }
        let next = id.flatMap(order.firstIndex).map { $0 + (way == .down ? 1 : way == .up ? -1 : 0) } ?? 0
        return order.indices.contains(next) && order[next] != id ? .to(order[next]) : .stay
    }
    func board(_ board: BoardView, asksForNewAt place: CGPoint) { news.append(place) }
    func board(_ board: BoardView, mayTake drag: any NSDraggingInfo, on id: BoardID?) -> NSDragOperation { id.map(takers.contains) ?? true ? .copy : [] }
    func board(_ board: BoardView, take drag: any NSDraggingInfo, on id: BoardID?, at place: CGPoint) -> Bool { dropped.append((id, place)); return true }
    func board(_ board: BoardView, didPick picked: Set<BoardID>) { self.picked.append(picked) }
    func board(_ board: BoardView, didClick id: BoardID) { clicked.append(id) }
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

/// Something dragged here from another app, as far as the board asks about it.
final class PracticeDrag: NSObject, NSDraggingInfo {
    var draggingLocation: NSPoint
    init(at place: NSPoint) { draggingLocation = place }
    var draggingDestinationWindow: NSWindow? { nil }
    var draggingSourceOperationMask: NSDragOperation { .copy }
    var draggedImageLocation: NSPoint { draggingLocation }
    var draggedImage: NSImage? { nil }
    var draggingPasteboard: NSPasteboard { NSPasteboard(name: .init("BoardSurfaceTests")) }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 1 }
    var draggingFormation = NSDraggingFormation.none
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    func enumerateDraggingItems(
        options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any],
        using block: @escaping (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
    ) {}
    func resetSpringLoading() {}
}
