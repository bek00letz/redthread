import AppKit
import ProjectEditor
import ProjectSession

/// The bar above the page, and what its button does to the project.
extension ProjectSplitController {
    func show(_ message: Message?) {
        guard let pageItem else { return }
        let isThere = pageItem.topAlignedAccessoryViewControllers.contains { $0 === bar }
        let moves = view.window?.isVisible == true && !Motion.isReduced
        if let message {
            bar.show(message)
            if !isThere {
                bar.isHidden = moves
                pageItem.addTopAlignedAccessoryViewController(bar)
            }
            if bar.isHidden || bar.isLeaving { moveBar(isHidden: false, moves) }
        } else if isThere, !bar.isLeaving {
            moveBar(isHidden: true, moves)
        }
    }

    /// The bar slides, because the author may be reading just below it, or typing.
    private func moveBar(isHidden: Bool, _ moves: Bool) {
        bar.isLeaving = isHidden
        guard moves else { return barMoved(isHidden) }
        NSAnimationContext.runAnimationGroup { context in
            Motion.settle(context, 0.25)
            bar.animator().isHidden = isHidden
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated { self?.barMoved(isHidden) }
        }
    }

    private func barMoved(_ isHidden: Bool) {
        // Something else may have come up on the way.
        guard bar.isLeaving == isHidden else { return }
        bar.isHidden = isHidden
        bar.isLeaving = false
        if isHidden { pageItem?.topAlignedAccessoryViewControllers.removeAll { $0 === bar } }
    }

    func undoRecovery() {
        // Everything typed since is part of what is left behind, and Redo has all of it.
        while session.history.past.count > 1 { guard session.undo() else { return } }
        session.undo()
    }
}
