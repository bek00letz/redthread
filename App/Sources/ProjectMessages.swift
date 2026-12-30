import AppKit
import ProjectSession

/// The bar above the page, and what its button does to the project.
extension ProjectSplitController {
    func show(_ message: Message?) {
        guard let pageItem else { return }
        let isShown = pageItem.topAlignedAccessoryViewControllers.contains { $0 === bar }
        if let message {
            bar.show(message)
            if !isShown { pageItem.addTopAlignedAccessoryViewController(bar) }
        } else if isShown {
            pageItem.topAlignedAccessoryViewControllers.removeAll { $0 === bar }
        }
    }

    func undoRecovery() {
        // Everything typed since is part of what is left behind, and Redo has all of it.
        while session.history.past.count > 1 { guard session.undo() else { return } }
        session.undo()
    }
}
