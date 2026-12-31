import AppKit

/// Everything in a window except the page, to fade it away and bring it back.
///
/// Only how strongly it is drawn changes. Nothing gets another size or place and nothing is hidden, so AppKit would still
/// send a click there: `hides` says if it would. When to do it is for others to say.
@MainActor
public final class Surroundings {
    /// How long each way takes, as the eye sees it.
    public static let leaving: TimeInterval = 1, coming: TimeInterval = 0.25

    public private(set) var isFaded = false
    /// What was faded, and how strongly each was drawn before.
    private var faded: [(view: NSView, alpha: CGFloat)] = []
    /// What they say when the pointer rests on them.
    private var tips: [NSView: String] = [:]
    private var pages: [NSView] = [], roots: [NSView] = []
    private var paper: ColorView?
    private var token = 0

    public init() {}

    /// - Parameters:
    ///   - pages: what stays.
    ///   - roots: the views that hold everything there is, the pages among them.
    ///   - ground: gets the colour of paper behind what fades. What was there would show a colour of its own.
    public func fade(around pages: [NSView], in roots: [NSView], on ground: NSView) {
        guard !isFaded, !pages.isEmpty else { return }
        isFaded = true
        (self.pages, self.roots) = (pages, roots)
        token += 1
        let paper = paper ?? ColorView()
        if paper.superview !== ground {
            paper.color = .textBackgroundColor
            paper.alphaValue = 0
            paper.frame = ground.bounds
            paper.autoresizingMask = [.width, .height]
            ground.addSubview(paper, positioned: .below, relativeTo: nil)
        }
        self.paper = paper
        for view in Self.around(pages + [paper], in: roots) where !faded.contains(where: { $0.view === view }) {
            faded.append((view, view.alphaValue))
        }
        for (view, _) in faded { Motion.fade(view, to: 0, Self.leaving) }
        Motion.fade(paper, to: 1, Self.leaving)
        hush()
    }

    /// Nothing that can't be seen says what it is under a resting pointer. Once more, if something in there has changed.
    public func hush() {
        func look(at view: NSView) {
            if let tip = view.toolTip {
                tips[view] = tip
                view.toolTip = nil
            }
            view.subviews.forEach(look)
        }
        for (view, _) in faded { look(at: view) }
    }

    /// At any moment, also halfway.
    public func comeBack() {
        guard isFaded else { return }
        isFaded = false
        token += 1
        let mine = token, faded = faded
        self.faded = []
        (pages, roots) = ([], [])
        for (view, tip) in tips where view.toolTip == nil { view.toolTip = tip }
        tips = [:]
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.token == mine else { return }
                self.paper?.removeFromSuperview()
                self.paper = nil
            }
        }
        // Somebody else may have shown it in the meantime, and then it is theirs.
        for (view, alpha) in faded where view.alphaValue == 0 { Motion.fade(view, to: alpha, Self.coming) }
        if let paper { Motion.fade(paper, to: 0, Self.coming) }
        CATransaction.commit()
    }

    /// Whether something else than a page is at this place, and nobody can see it now.
    /// - Parameter point: in the window's own coordinates.
    public func hides(_ point: NSPoint, in window: NSWindow?) -> Bool {
        guard isFaded, let window, roots.contains(where: { $0.window === window }),
              // The frame of the window itself can be seen, and be taken to make it larger.
              let frame = window.contentView?.superview ?? window.contentView, let hit = frame.hitTest(point), hit !== frame else { return false }
        return !pages.contains(where: hit.isDescendant)
    }

    /// The largest views that have none of the pages in them.
    static func around(_ pages: [NSView], in roots: [NSView]) -> [NSView] {
        var found: [NSView] = []
        func look(at view: NSView) {
            if view.isHidden || pages.contains(view) || found.contains(view) { return }
            if pages.contains(where: { $0.isDescendant(of: view) }) { view.subviews.forEach(look) } else { found.append(view) }
        }
        roots.forEach(look)
        return found
    }
}
