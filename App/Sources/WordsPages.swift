import AppKit
import ProjectEditor

/// Shows one page of a popover at a time. The popover takes the size of the page, and one page fades into the other.
final class WordsPages: NSViewController, SmallPanelContent {
    private var current: NSViewController?

    override func loadView() { view = NSView() }

    func show(_ next: NSViewController, _ size: NSSize, isAnimated: Bool) {
        let old = current
        current = next
        addChild(next)
        next.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(next.view)
        // While the popover is on its way to the new size, the page already has it.
        NSLayoutConstraint.activate([
            next.view.topAnchor.constraint(equalTo: view.topAnchor), next.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            next.view.widthAnchor.constraint(equalToConstant: size.width).weaker, next.view.heightAnchor.constraint(equalToConstant: size.height).weaker,
        ])
        preferredContentSize = size
        guard isAnimated, let old else {
            old?.leave()
            return
        }
        next.view.alphaValue = 0
        NSAnimationContext.runAnimationGroup { context in
            Motion.settle(context, 0.25)
            next.view.animator().alphaValue = 1
            old.view.animator().alphaValue = 0
        } completionHandler: {
            MainActor.assumeIsolated { old.leave() }
        }
    }

    func panelIsGone() {
        for child in children { child.leave() }
        current = nil
    }

    /// A count that grew by a digit needs more room.
    override func preferredContentSizeDidChange(for controller: NSViewController) {
        guard controller === current, controller.preferredContentSize != .zero else { return }
        for rule in controller.view.constraints where rule.firstItem === controller.view && rule.secondItem == nil && rule.priority == .weaker {
            if rule.firstAttribute == .width { rule.constant = controller.preferredContentSize.width }
            if rule.firstAttribute == .height { rule.constant = controller.preferredContentSize.height }
        }
        preferredContentSize = controller.preferredContentSize
    }
}

extension NSLayoutConstraint.Priority {
    fileprivate static let weaker = Self(990)
}

extension NSLayoutConstraint {
    fileprivate var weaker: NSLayoutConstraint {
        priority = .weaker
        return self
    }
}

extension NSViewController {
    fileprivate func leave() {
        view.removeFromSuperview()
        removeFromParent()
    }
}
