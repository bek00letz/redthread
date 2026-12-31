import AppKit

// What is dragged here from elsewhere: another app, the Finder, or a list beside the board. The owner registers the types and
// decides, and the board says where it is and shows who answers.
extension BoardView {
    public override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { look(at: sender) }
    public override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation { look(at: sender) }
    public override func draggingExited(_ sender: (any NSDraggingInfo)?) { takingOn = nil }
    public override func draggingEnded(_ sender: any NSDraggingInfo) { takingOn = nil }

    private func look(at drag: any NSDraggingInfo) -> NSDragOperation {
        let (id, answer) = answer(to: drag)
        takingOn = id
        return answer
    }

    /// The thing under the pointer if it takes it, and otherwise the ground.
    private func answer(to drag: any NSDraggingInfo) -> (BoardID?, NSDragOperation) {
        guard let owner else { return (nil, []) }
        if let id = thing(under: convert(drag.draggingLocation, from: nil)) {
            let answer = owner.board(self, mayTake: drag, on: id)
            if !answer.isEmpty { return (id, answer) }
        }
        return (nil, owner.board(self, mayTake: drag, on: nil))
    }

    public override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let (id, answer) = answer(to: sender)
        takingOn = nil
        guard !answer.isEmpty else { return false }
        guard owner?.board(self, take: sender, on: id, at: camera.toBoard(convert(sender.draggingLocation, from: nil))) == true else { return false }
        // What was let go here is picked now. In the list it came from, Delete would be about the row.
        window?.makeFirstResponder(self)
        return true
    }
}
