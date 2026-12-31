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
            // At the top of a chapter the page moves up with it, and the author has just begun to write there.
            if session.attention.state == .writing { bar.setEmpty(true) } else { moveBar(isHidden: true, moves) }
        }
    }

    /// The author looks at the app, so the room of a bar that went while they wrote can go too.
    func closeEmptyBar() {
        if bar.isEmpty, !bar.isLeaving { moveBar(isHidden: true, view.window?.isVisible == true && !Motion.isReduced) }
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
        // Never anything the author did since. The message is gone by then.
        if session.history.past.count == 1 { session.undo() }
    }
}
