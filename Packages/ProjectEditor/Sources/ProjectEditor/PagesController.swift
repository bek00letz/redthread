import AppKit
import ProjectModel
import ProjectSession

/// Holds the page the author writes in, and beside it a second one if they want it.
///
/// Both are whole `SectionEditor`s. The only difference is which one has the keyboard, or had it last: `writing`. Commands,
/// the sidebar and everything else that speaks of "the page" mean that one. This class knows nothing of what is around it.
/// Whether there is room for both is the window's to say.
@MainActor
public final class PagesController: NSViewController {
    /// From left to right.
    private var slots: [PageSlot]
    private var writingIndex = 0
    /// Whether the second page is on the screen. It stays as it is while it can't be.
    public private(set) var isOtherShown = false
    /// The left page's part of the width.
    public private(set) var share: CGFloat = 0.5
    /// How wide a page has to be to read and write well.
    public var leastWidth: () -> CGFloat = { 0 }
    /// The author went from one page to the other.
    public var onTurn: () -> Void = {}
    /// The author wants this page to go.
    public var onClose: (SectionEditor) -> Void = { _ in }
    /// The author moved the line between the pages.
    public var onShare: () -> Void = {}

    let divider = PageDivider()
    private let container = PagesView()
    private var leaving: [PageSlot] = []

    public init(_ page: SectionEditor) {
        slots = [PageSlot(page)]
        super.init(nibName: nil, bundle: nil)
        adopt(slots[0])
        // Before the pages themselves hear of a change, because both have to know by then who writes.
        page.session.observe(self) { [weak self] change in self?.projectDidChange(change) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    // MARK: The pages

    /// The page with the keyboard, or the one that had it last.
    public var writing: SectionEditor { slots[writingIndex].page }
    /// The second page, also while there is no room for it.
    public var other: SectionEditor? { slots.count == 2 ? slots[1 - writingIndex].page : nil }
    /// From left to right, whether they are on the screen or not.
    public var pages: [SectionEditor] { slots.map(\.page) }
    public var isOtherOnTheLeft: Bool { slots.count == 2 && writingIndex == 1 }

    private func adopt(_ slot: PageSlot) {
        let page = slot.page
        page.isWritten = { [weak self, weak page] in self.map { $0.writing === page } ?? true }
        page.onHeading = { [weak slot] in slot?.strip.follow(isAnimated: true) }
        slot.strip.onClose = { [weak self, weak page] in if let page { self?.onClose(page) } }
        addChild(page)
    }

    /// Adds a second page. It is seen once `showOther` says so.
    public func add(_ page: SectionEditor, onTheLeft: Bool = false) {
        guard slots.count == 1 else { return }
        let slot = PageSlot(page)
        slots.insert(slot, at: onTheLeft ? 0 : 1)
        writingIndex = onTheLeft ? 1 : 0
        adopt(slot)
    }

    /// Shows the second page, or puts it away until there is room again.
    public func showOther(_ isShown: Bool, isAnimated: Bool = true) {
        let isShown = isShown && slots.count == 2
        guard isShown != isOtherShown else { return }
        isOtherShown = isShown
        arrange(isAnimated: isAnimated)
    }

    /// Takes the page away the author is not writing in. The caller has noted its place if it is to come back.
    public func removeOther(isAnimated: Bool = true) {
        guard slots.count == 2 else { return }
        let slot = slots.remove(at: 1 - writingIndex)
        writingIndex = 0
        isOtherShown = false
        slot.page.finishTyping()
        slot.page.removeFromParent()
        arrange(isAnimated: isAnimated)
    }

    /// The author is on this page now. If there is room for only one, it takes the other's place.
    public func turn(to page: SectionEditor, isAnimated: Bool = true) {
        guard page !== writing, let index = slots.firstIndex(where: { $0.page === page }) else { return }
        writing.finishTyping()
        writing.session.endRun()
        page.placeLines()
        writingIndex = index
        if isOtherShown { mark(isAnimated: isAnimated) } else { arrange(isAnimated: isAnimated) }
        onTurn()
    }

    /// The keyboard went somewhere in the window. If that is on the other page, the author goes with it.
    public func keyboardMoved(to view: NSView?) {
        guard isOtherShown, let view, let other, view.isDescendant(of: other.view) else { return }
        turn(to: other)
    }

    /// Undo leads to where something happened. If that is on the other page, the author goes there and this one stays.
    private func projectDidChange(_ change: ProjectSession.Change) {
        guard isOtherShown, case .travel(let place?) = change.cause, place.section != writing.section,
              let other, other.section == place.section else { return }
        let hadKeyboard = (writing.view.window?.firstResponder as? NSView)?.isDescendant(of: writing.view) == true
        turn(to: other)
        if hadKeyboard { other.focus() }
    }

    public func setShare(_ share: CGFloat, isAnimated: Bool = false) {
        guard share.isFinite, share != self.share else { return }
        self.share = min(max(share, 0), 1)
        if isAnimated { arrange(isAnimated: true) } else { container.needsLayout = true }
    }

    // MARK: Where they stand

    public override func loadView() {
        container.frame = NSRect(x: 0, y: 0, width: 760, height: 700)
        container.onLayout = { [weak self] in self?.layOut() }
        divider.onDrag = { [weak self] in self?.drag(to: $0) }
        divider.onEven = { [weak self] in self?.choose(0.5) }
        divider.onStep = { [weak self] in self?.step($0) }
        view = container
        arrange(isAnimated: false)
    }

    /// The pages themselves and the line between them, without the strips above.
    public var papers: [NSView] { shown.map(\.page.view) + (isOtherShown ? [divider] : []) }

    private var shown: [PageSlot] { isOtherShown ? slots : [slots[writingIndex]] }

    private func frames() -> [NSRect] {
        let bounds = container.bounds
        guard isOtherShown else { return [bounds] }
        let left = CGFloat(WindowFit.leftPage(in: bounds.width, share: share, page: leastWidth())), line = CGFloat(WindowFit.line)
        return [
            NSRect(x: 0, y: 0, width: left, height: bounds.height),
            NSRect(x: left + line, y: 0, width: max(0, bounds.width - left - line), height: bounds.height),
        ]
    }

    private func layOut() {
        let frames = frames()
        for (slot, frame) in zip(shown, frames) where slot.frame != frame { slot.frame = frame }
        guard isOtherShown else { return }
        // The toolbar and a bar below it belong to both pages, so the line starts under them.
        let line = CGFloat(WindowFit.line), top = container.safeAreaInsets.top
        divider.frame = NSRect(
            x: frames[0].maxX - PageDivider.reach, y: top, width: PageDivider.reach * 2 + line, height: max(0, container.bounds.height - top)
        )
        divider.follow(share: frames[0].width / max(1, container.bounds.width - line))
    }

    /// Puts the pages where they belong now. They are laid out once, at their final width, and then slide there, so no line
    /// is broken anew along the way.
    private func arrange(isAnimated: Bool) {
        guard isViewLoaded else { return }
        let isAnimated = isAnimated && !Motion.isReduced && view.window?.isVisible == true
        let shown = shown, before = container.slots
        // Where each is seen at this moment, which can be in the middle of an earlier slide.
        let centers = before.map { $0.frame.midX + $0.slidBy }
        leaving = before.filter { !shown.contains($0) }
        // The one that comes is above the one that makes room.
        for slot in shown where slot.superview == nil { container.addSubview(slot) }
        if isOtherShown { container.addSubview(divider, positioned: .above, relativeTo: nil) } else { divider.removeFromSuperview() }
        for (index, slot) in slots.enumerated() where slots.count == 2 { slot.isOnTheLeft = index == 0 }
        for slot in shown { slot.page.headroom = isOtherShown ? PageStrip.height : 0 }
        mark(isAnimated: isAnimated)
        container.needsLayout = true
        container.layoutSubtreeIfNeeded()

        guard isAnimated else {
            for slot in shown { slot.stopSliding() }
            for slot in leaving { slot.removeFromSuperview() }
            leaving = []
            return
        }
        for slot in shown {
            // From where it was, or from its own side.
            let start = before.firstIndex(of: slot).map { centers[$0] - slot.frame.midX } ?? slot.away
            slot.slide(from: start, to: 0)
        }
        if isOtherShown, divider.superview != nil, before.count < 2 { divider.fadeIn(Motion.slide) }
        for slot in leaving {
            slot.slide(from: slot.slidBy, to: slot.away) { [weak self, weak slot] in
                guard let self, let slot, self.leaving.contains(slot) else { return }
                self.leaving.removeAll { $0 === slot }
                slot.removeFromSuperview()
                slot.stopSliding()
            }
        }
    }

    /// Says which page has the keyboard, to the eye and to VoiceOver.
    private func mark(isAnimated: Bool) {
        for (index, slot) in slots.enumerated() {
            slot.page.side = isOtherShown ? (index == 0 ? "left page" : "right page") : ""
            slot.strip.show(isShown: isOtherShown, isWritten: index == writingIndex, isAnimated: isAnimated && slot.superview != nil)
        }
    }

    // MARK: The line between them

    private func drag(to x: CGFloat) {
        let room = container.bounds.width - CGFloat(WindowFit.line)
        guard room > 0 else { return }
        choose(x / room, isAnimated: false)
    }

    private func step(_ steps: CGFloat) { choose(share + steps * 0.05) }

    private func choose(_ share: CGFloat, isAnimated: Bool = true) {
        let room = container.bounds.width - CGFloat(WindowFit.line)
        // What was asked for beyond the ends is forgotten, so the line follows at once on the way back.
        let left = WindowFit.leftPage(in: container.bounds.width, share: share, page: leastWidth())
        setShare(CGFloat(left) / max(1, room), isAnimated: isAnimated)
        onShare()
    }

    // MARK: Dropping a chapter on a page

    /// What can be dropped, whether it may be, and what happens then.
    public func acceptDrops(
        _ types: [NSPasteboard.PasteboardType], canOpen: @escaping (any NSDraggingInfo) -> Bool,
        open: @escaping (any NSDraggingInfo, SectionEditor?) -> Bool
    ) {
        container.registerForDraggedTypes(types)
        container.zone = { [weak self] info in
            guard let self, canOpen(info) else { return nil }
            let x = self.container.convert(info.draggingLocation, from: nil).x
            return self.zone(at: x)
        }
        container.textSize = { [weak self] in self?.writing.textSize ?? PageLook.usualSize }
        container.onDrop = { [weak self] info in
            guard let self, canOpen(info) else { return false }
            let x = self.container.convert(info.draggingLocation, from: nil).x
            guard self.zone(at: x) != nil else { return false }
            let target = self.isOtherShown ? self.shown.first { $0.frame.minX <= x && x <= $0.frame.maxX }?.page : nil
            return open(info, target)
        }
    }

    /// Where something dropped at this point would open. Beside a single page that is its right half. The left half is
    /// nearly always only crossed on the way there.
    func zone(at x: CGFloat) -> (frame: NSRect, name: String)? {
        let bounds = container.bounds, top = container.safeAreaInsets.top + (isOtherShown ? PageStrip.height : 0)
        func below(_ frame: NSRect) -> NSRect { NSRect(x: frame.minX, y: top, width: frame.width, height: max(0, frame.height - top)) }
        if isOtherShown { return shown.first { $0.frame.minX <= x && x <= $0.frame.maxX }.map { (below($0.frame), "Open here") } }
        guard x >= bounds.midX else { return nil }
        return (below(NSRect(x: bounds.midX, y: 0, width: bounds.width / 2, height: bounds.height)), "Open beside")
    }
}

/// A page with the strip above it.
final class PageSlot: NSView {
    let page: SectionEditor
    let strip: PageStrip
    var isOnTheLeft = false
    /// How far it slides to be out of sight.
    var away: CGFloat { isOnTheLeft ? -frame.width : frame.width }
    private var token = 0

    init(_ page: SectionEditor) {
        self.page = page
        strip = PageStrip(page)
        super.init(frame: NSRect(x: 0, y: 0, width: 760, height: 700))
        wantsLayer = true
        clipsToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    override func viewWillMove(toSuperview new: NSView?) {
        super.viewWillMove(toSuperview: new)
        guard new != nil, page.view.superview !== self else { return }
        page.view.frame = bounds
        page.view.autoresizingMask = [.width, .height]
        addSubview(page.view)
        addSubview(strip)
    }

    override func layout() {
        super.layout()
        strip.frame = NSRect(x: 0, y: 0, width: bounds.width, height: safeAreaInsets.top + PageStrip.height)
    }

    /// How far from its place it is seen at this moment.
    var slidBy: CGFloat {
        guard layer?.animation(forKey: "slide") != nil else { return 0 }
        return layer?.presentation()?.value(forKeyPath: "transform.translation.x") as? CGFloat ?? 0
    }

    func stopSliding() {
        token += 1
        layer?.removeAnimation(forKey: "slide")
    }

    func slide(from start: CGFloat, to end: CGFloat, then: (@MainActor @Sendable () -> Void)? = nil) {
        stopSliding()
        guard let layer, abs(start - end) > 0.5 else {
            then?()
            return
        }
        let mine = token
        let spring = CASpringAnimation(perceptualDuration: Motion.slide, bounce: 0)
        spring.keyPath = "transform.translation.x"
        spring.fromValue = start
        spring.toValue = end
        spring.duration = spring.settlingDuration
        spring.isRemovedOnCompletion = end == 0
        spring.fillMode = .both
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated { if self?.token == mine { then?() } }
        }
        layer.add(spring, forKey: "slide")
        CATransaction.commit()
    }
}

/// The room both pages share, in the colour of paper.
final class PagesView: NSView {
    var onLayout: () -> Void = {}
    var zone: ((any NSDraggingInfo) -> (frame: NSRect, name: String)?)?
    var onDrop: ((any NSDraggingInfo) -> Bool)?
    var textSize: () -> CGFloat = { PageLook.usualSize }
    private let target = DropTarget()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        clipsToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    var slots: [PageSlot] { subviews.compactMap { $0 as? PageSlot } }
    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = NSColor.textBackgroundColor.cgColor }

    override func layout() {
        onLayout()
        super.layout()
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard let zone = zone?(sender) else {
            target.hide()
            return []
        }
        target.show(zone.name, at: zone.frame, in: self, textSize: textSize())
        return .generic
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) { target.hide() }
    override func draggingEnded(_ sender: any NSDraggingInfo) { target.hide() }
    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        target.hide()
        return onDrop?(sender) ?? false
    }
}
