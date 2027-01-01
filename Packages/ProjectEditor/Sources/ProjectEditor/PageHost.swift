import AppKit

/// The place for the page. A project without any chapter says so, and offers the one thing to do.
///
/// Something else can stand there for a while: the pinboard, or a question the author asked for. One at a time. This is the
/// one way in and the one way out, so the keyboard is always where the author looks.
public final class PageHost: NSViewController {
    public var onAdd: () -> Void = {}
    public var canAdd = true
    /// Of the window this is in, once it has one.
    public var keyboard: () -> KeyboardDesk? = { nil }
    /// Something else is there now, or the page again.
    public var onCover: () -> Void = {}
    /// The author writes on the page, and nobody knows where they last were.
    public var onWrite: () -> Void = {}

    /// What stands in the page's place for a while. The page is only hidden, so everything on it stays as it was.
    public private(set) var cover: (any InPlaceOfPage)?
    private weak var page: NSViewController?
    /// Stands below the page for a while, across its whole width, in a window too narrow for anything beside it.
    public private(set) var strip: NSView?

    public override func loadView() {
        view = PaperView()
        view.frame = NSRect(x: 0, y: 0, width: 760, height: 700)
    }

    public func show(_ page: NSViewController?) {
        loadViewIfNeeded()
        for child in children where child !== cover {
            child.view.removeFromSuperview()
            child.removeFromParent()
        }
        view.subviews.forEach { if $0 !== cover?.view, $0 !== strip { $0.removeFromSuperview() } }
        self.page = page
        if let page { place(page) } else { showEmpty() }
        showOnlyOne()
        fitStrip()
    }

    /// Puts something below the page, or takes it away. The page gets shorter and never narrower, so its lines stay as they are,
    /// and nothing on it is covered.
    public func showBelow(_ view: NSView?) {
        loadViewIfNeeded()
        guard view !== strip else { return }
        let old = strip
        strip = view
        if let view {
            view.autoresizingMask = []
            self.view.addSubview(view)
        }
        fitStrip()
        guard self.view.window?.isVisible == true, !Motion.isReduced else {
            old?.removeFromSuperview()
            return
        }
        // It comes in from below. The page has its new height at once, so nothing on it moves twice.
        if let view { view.setFrameOrigin(NSPoint(x: 0, y: -view.frame.height)) }
        NSAnimationContext.runAnimationGroup { context in
            Motion.settle(context)
            view?.animator().setFrameOrigin(.zero)
            if let old { old.animator().setFrameOrigin(NSPoint(x: 0, y: -old.frame.height)) }
        } completionHandler: { [weak self] in
            // It may be back already.
            MainActor.assumeIsolated { if let old, self?.strip !== old, old.superview === self?.view { old.removeFromSuperview() } }
        }
    }

    /// Less than half, so that the words it is about and what is around them have room above it.
    static func stripHeight(in height: CGFloat) -> CGFloat { min(260, (height * 0.45).rounded(.down)) }

    private func fitStrip() {
        let height = strip == nil ? 0 : Self.stripHeight(in: view.bounds.height)
        strip?.frame = NSRect(x: 0, y: 0, width: view.bounds.width, height: height)
        guard let page = page?.viewIfLoaded, page.superview === view else { return }
        page.autoresizingMask = strip == nil ? [.width, .height] : []
        page.frame = NSRect(x: 0, y: height, width: view.bounds.width, height: view.bounds.height - height)
    }

    public override func viewDidLayout() {
        super.viewDidLayout()
        if let strip, strip.frame.width != view.bounds.width || page?.viewIfLoaded.map({ $0.frame.maxY != view.bounds.maxY }) == true { fitStrip() }
    }

    /// Puts something in the page's place, or, if it is there already, the keyboard into it. It has the keyboard at once, so
    /// the next letter isn't written into the page behind it.
    public func cover(with other: any InPlaceOfPage) {
        guard cover !== other else { return other.focus() }
        // From one to the other, the place on the page is known already, and the keyboard is no longer there.
        if cover == nil, let page { keyboard()?.setAside(page.view) }
        change(to: other)
        onCover()
    }

    /// The page again.
    /// - Parameter isToWrite: the author goes on where they wrote. If not, the keyboard goes there only from what is left. In a
    ///   list it stays.
    public func uncover(isToWrite: Bool) {
        guard let cover else { return }
        let hadKeyboard = keyboard()?.isIn(cover.view) == true
        change(to: nil)
        onCover()
        // Whatever was open in it gives the keyboard back only when it goes.
        guard isToWrite || hadKeyboard || keyboard()?.isIn(cover.view) == true else { return }
        if let page, keyboard()?.takeUp(page.view) == true { return }
        onWrite()
    }

    private func change(to other: (any InPlaceOfPage)?) {
        let old = cover
        cover = other
        if let other { place(other) }
        showOnlyOne()
        old?.view.removeFromSuperview()
        old?.removeFromParent()
        for shown in view.subviews where !shown.isHidden { shown.fadeIn() }
        other?.focus()
    }

    /// Everybody is told, also whoever comes: they may have been hidden when they went, with another in their place.
    private func showOnlyOne() { for part in view.subviews { part.isHidden = cover.map { part !== $0.view } ?? false } }

    private func place(_ page: NSViewController) {
        addChild(page)
        page.view.frame = view.bounds
        page.view.autoresizingMask = [.width, .height]
        view.addSubview(page.view)
    }

    private func showEmpty() {
        let text = NSTextField(labelWithString: "No chapters yet")
        text.font = .preferredFont(forTextStyle: .title2)
        text.textColor = .secondaryLabelColor
        let stack = NSStackView(views: [text])
        stack.orientation = .vertical
        stack.spacing = 16
        if canAdd {
            let button = NSButton(title: "New chapter", target: self, action: #selector(add))
            button.controlSize = .large
            stack.addArrangedSubview(button)
        }
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor),
        ])
    }

    @objc private func add() { onAdd() }
}

/// The colour of the page, behind the toolbar as well.
private final class PaperView: NSView {
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = NSColor.textBackgroundColor.cgColor }
}
