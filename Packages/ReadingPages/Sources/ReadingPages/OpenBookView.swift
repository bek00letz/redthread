import AppKit
import PrintedPages
import ProjectEditor
import ProjectModel

/// The pages at reading size, one opening at a time. It turns them with keys, a wheel and the trackpad, and it lets nobody
/// change anything.
@MainActor
final class OpenBookView: NSView {
    /// The reader came to other pages.
    var onTurn: () -> Void = {}
    /// They want to change the word there, in points of the paper from the upper left corner of that page.
    var onPick: (_ point: CGPoint, _ page: Int) -> Void = { _, _ in }
    var onLeave: () -> Void = {}
    /// Whoever hears the page instead of seeing it wants to write there.
    var onWrite: (_ page: Int) -> Void = { _ in }

    private(set) var book: PrintedPages?
    private var images: PageImages?
    private(set) var turning = Turning()
    private(set) var openings = Openings(pages: 0, isBound: true, inPairs: true)
    private(set) var fit: PageFit?
    private let stage = CALayer()
    private var shown: [Int: OpeningLayer] = [:]
    /// The paragraph the author was writing, until they read on.
    /// The page that stays in view when the room for it changes.
    private var anchor = 0
    private var written: (block: BlockID, page: Int)?
    private var link: CADisplayLink?, lastTick: TimeInterval?
    private var spoken: [SpokenPage] = []
    /// Nil asks the Mac. Tests say so themselves.
    var movesInTests: Bool?

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.addSublayer(stage)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Pages")
        setAccessibilityIdentifier("ReadingPages")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    private var canMove: Bool { movesInTests ?? (window?.isVisible == true && !Motion.isReduced) }

    // MARK: The book

    /// - Parameters:
    ///   - page: what is seen first.
    ///   - written: the paragraph the author was at, and the page it is on.
    func show(_ book: PrintedPages, _ images: PageImages, at page: Int, written: (block: BlockID, page: Int)?) {
        (self.book, self.images, self.written, anchor, fit) = (book, images, written, page, nil)
        images.onArrival = { [weak self] page in self?.arrived(page) }
        openings = Openings(pages: book.pages.count, isBound: book.design.isBound, inPairs: true)
        clear()
        measure()
    }

    /// How many pages are drawn and kept.
    var pictures: Int { images?.count ?? 0 }

    /// Gives everything back.
    func close() {
        stop()
        stage.removeAllAnimations()
        clear()
        (book, images, written, fit) = (nil, nil, nil, nil)
        openings.pages = 0
        turning = Turning()
        spoken = []
    }

    var isAppearing: Bool { stage.animation(forKey: "appear") != nil }

    /// The first time they are there.
    func fadeInPages() {
        guard canMove else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        (fade.fromValue, fade.toValue, fade.duration) = (0, 1, 0.2)
        stage.add(fade, forKey: "appear")
    }

    private func clear() {
        for opening in shown.values { opening.root.removeFromSuperlayer() }
        shown = [:]
    }

    /// The pages in view, or the ones they are turning to.
    var pages: [Int] { openings.pages(in: turning.target).map(\.page) }

    // MARK: Its size

    private var pixel: CGFloat { 1 / (window?.backingScaleFactor ?? 2) }
    /// Where nothing covers the view.
    private var room: CGRect {
        let safe = safeAreaInsets
        return CGRect(x: safe.left, y: safe.top, width: max(bounds.width - safe.left - safe.right, 1), height: max(bounds.height - safe.top - safe.bottom, 1))
    }

    override func layout() {
        super.layout()
        measure()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        fit = nil
        needsLayout = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        arrange()
    }

    private func measure() {
        guard let book, bounds.width > 1, bounds.height > 1 else { return }
        let new = PageFit(book.design, in: room.size, pixel: pixel)
        if new != fit {
            let isOther = openings.inPairs != new.inPairs || fit == nil
            fit = new
            if isOther {
                clear()
                openings.inPairs = new.inPairs
                turning.last = max(openings.count - 1, 0)
                turning.jump(to: openings.opening(with: anchor))
                speak()
                arrange()
                return onTurn()
            }
        }
        arrange()
    }

    // MARK: Showing

    private func arrange() {
        guard let book, let fit, openings.count > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        stage.frame = bounds
        let position = turning.position, seen = max(Int(position.rounded(.down)), 0)...min(max(Int(position.rounded(.up)), 0), openings.count - 1)
        for (index, opening) in shown where !seen.contains(index) {
            opening.root.removeFromSuperlayer()
            shown[index] = nil
        }
        for index in seen {
            let opening = shown[index] ?? make(index)
            opening.arrange(fit, isBound: book.design.isBound, effectiveAppearance)
            opening.root.frame = CGRect(origin: origin(fit, away: (Double(index) - position) * bounds.width), size: fit.size)
            if let written, openings.opening(with: written.page) == index, let rows = book.extent(of: written.block, on: written.page) {
                effectiveAppearance.performAsCurrentDrawingAppearance {
                    // On white paper, also at night.
                    let color = effectiveAppearance.isDark ? NSColor(hex: 0x7A68C4) : PageColor.line
                    opening.mark(written.page, rows, book.design, isRight: book.design.isBound && book.pages[written.page].isRight, color.cgColor)
                }
            }
        }
        // Those that are seen, those that come next, and the ones before.
        let order = [turning.target] + seen.filter { $0 != turning.target } + [turning.target + 1, turning.target - 1].filter { !seen.contains($0) }
        images?.want(order.flatMap { openings.pages(in: $0).map(\.page) }, width: Int((fit.page.width / pixel).rounded()))
    }

    /// The upper left corner of an opening, so many points from where it lies at rest.
    private func origin(_ fit: PageFit, away: CGFloat = 0) -> CGPoint {
        CGPoint(x: snapped(room.midX - fit.size.width / 2 + away), y: snapped(room.midY - fit.size.height / 2))
    }

    private func snapped(_ place: CGFloat) -> CGFloat { (place / pixel).rounded() * pixel }

    private func make(_ index: Int) -> OpeningLayer {
        let made = OpeningLayer(openings.pages(in: index))
        made.show(images)
        shown[index] = made
        stage.addSublayer(made.root)
        return made
    }

    private func arrived(_ page: Int) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shown[openings.opening(with: page)]?.show(images)
        CATransaction.commit()
    }

    // MARK: Turning

    /// - Parameter change: 1 for the next opening, -1 for the one before.
    func turn(by change: Int, isRepeated: Bool = false) {
        guard openings.count > 0 else { return }
        // A key that is held down doesn't run further ahead than can be seen.
        if isRepeated, abs(Double(turning.target) - turning.position) > 1.5 { return }
        let isTurned = turning.turn(by: change)
        if isTurned { anchor = pages.first ?? 0 }
        if !isTurned, !canMove, window?.isVisible == true { NSSound.beep() }
        moved(isTurned)
    }

    /// Straight there, however far it is.
    func go(to page: Int) {
        let opening = openings.opening(with: page)
        guard opening != turning.target || !turning.isAtRest else { return }
        let isTurned = opening != turning.target
        turning.jump(to: opening)
        anchor = page
        if canMove {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = 0.2
            stage.add(fade, forKey: "fade")
        }
        moved(isTurned)
    }

    private func moved(_ isTurned: Bool) {
        if isTurned {
            for opening in shown.values { opening.fadeMark(isMoving: canMove) }
            written = nil
            speak()
            onTurn()
        }
        if canMove { run() } else { turning.arrive() }
        arrange()
    }

    private func run() {
        guard link == nil, !turning.isAtRest, !turning.isHeld, window != nil else { return }
        lastTick = nil
        link = displayLink(target: self, selector: #selector(tick))
        link?.add(to: .main, forMode: .common)
    }

    private func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func tick(_ link: CADisplayLink) {
        let step = lastTick.map { link.targetTimestamp - $0 } ?? link.duration
        lastTick = link.targetTimestamp
        advance(by: min(max(step, 0), 0.05))
    }

    func advance(by step: TimeInterval) {
        turning.advance(by: step)
        arrange()
        if turning.isAtRest || turning.isHeld { stop() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window == nil else { return }
        stop()
        turning.arrive()
    }

    // MARK: Trackpad and wheel

    private var fingers: (isAcross: Bool?, speed: Double, time: TimeInterval)?
    private var lastNotch: (way: Int, time: TimeInterval)?

    override func scrollWheel(with event: NSEvent) {
        // What would roll on by itself is the spring's work here.
        guard event.momentumPhase.isEmpty else { return }
        if event.phase.isEmpty { return notch(event) }
        if event.phase.contains(.mayBegin) || event.phase.contains(.began) { fingersCame(event.timestamp) }
        if event.phase.contains(.began) || event.phase.contains(.changed) {
            fingersMoved(by: CGVector(dx: event.scrollingDeltaX, dy: event.scrollingDeltaY), at: event.timestamp)
        }
        if event.phase.contains(.ended) || event.phase.contains(.cancelled) { fingersWent(at: event.timestamp) }
    }

    func fingersCame(_ time: TimeInterval) {
        guard fingers == nil else { return }
        fingers = (nil, 0, time)
        turning.hold()
        stop()
    }

    /// Across, as pages lie beside each other, or up and down, as everything else is scrolled.
    func fingersMoved(by way: CGVector, at time: TimeInterval) {
        guard var now = fingers, openings.count > 0, way.dx != 0 || way.dy != 0 else { return }
        let isAcross = now.isAcross ?? (abs(way.dx) >= abs(way.dy))
        let moved = -(isAcross ? way.dx / bounds.width : way.dy / bounds.height)
        let speed = moved / max(time - now.time, 0.004)
        now = (isAcross, now.speed * 0.4 + speed * 0.6, time)
        fingers = now
        turning.drag(by: moved)
        arrange()
    }

    func fingersWent(at time: TimeInterval) {
        guard let now = fingers else { return }
        fingers = nil
        let before = turning.target
        // Fingers that rested before they were lifted mean here.
        turning.letGo(speed: time - now.time > 0.08 ? 0 : now.speed)
        if turning.target != before { anchor = pages.first ?? 0 }
        moved(turning.target != before)
    }

    /// One notch of a wheel, one opening.
    private func notch(_ event: NSEvent) {
        let way = event.scrollingDeltaY != 0 ? event.scrollingDeltaY : event.scrollingDeltaX, change = way < 0 ? 1 : -1
        guard way != 0 else { return }
        // A quick wheel sends many of them.
        if let lastNotch, lastNotch.way == change, event.timestamp - lastNotch.time < 0.18 { return }
        lastNotch = (change, event.timestamp)
        turn(by: change)
    }

    // MARK: Keys and mouse

    override func keyDown(with event: NSEvent) {
        switch ReadingKey(event) {
        case .right, .down, .next: turn(by: 1, isRepeated: event.isARepeat)
        case .left, .up, .previous: turn(by: -1, isRepeated: event.isARepeat)
        case .first: go(to: 0)
        case .last: go(to: openings.pages - 1)
        case .leave: onLeave()
        case .open, nil: super.keyDown(with: event)
        }
    }

    /// The first click of two was here as well. If it was in the whole book, it opened these pages, and nobody meant a word yet.
    private var isClicked = false

    override func viewDidHide() {
        super.viewDidHide()
        isClicked = false
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        if event.clickCount == 1 { isClicked = true }
        guard event.clickCount == 2, isClicked, let hit = page(at: convert(event.locationInWindow, from: nil)) else { return }
        onPick(hit.point, hit.page)
    }

    /// The page at a point of this view, and the place on its paper.
    func page(at point: CGPoint) -> (page: Int, point: CGPoint)? {
        guard let book, let fit else { return nil }
        for opening in shown.values {
            let inside = CGPoint(x: point.x - opening.root.frame.minX, y: point.y - opening.root.frame.minY)
            guard let page = opening.page(at: inside), let paper = opening.frame(of: page) else { continue }
            let scale = fit.scale(of: book.design)
            return (page, CGPoint(x: (inside.x - paper.minX) / scale, y: (inside.y - paper.minY) / scale))
        }
        return nil
    }

    /// Where a page is in this view, once it has come to rest.
    func frame(of page: Int) -> CGRect {
        guard let fit, let side = openings.pages(in: openings.opening(with: page)).first(where: { $0.page == page })?.side else { return .zero }
        return CGRect(origin: origin(fit), size: fit.page).offsetBy(dx: CGFloat(side) * (fit.page.width + fit.gap), dy: 0)
    }

    // MARK: Read aloud

    private func speak() {
        guard let book else { return spoken = [] }
        spoken = pages.map { SpokenPage(book.readAloud(book.pages[$0]), PageWords.name(of: $0, in: book), at: $0, in: self) }
        guard window?.isVisible == true else { return }
        // VoiceOver goes on with the new page.
        NSAccessibility.post(element: self, notification: .layoutChanged, userInfo: [.uiElements: spoken])
    }

    override func accessibilityChildren() -> [Any]? { spoken }
}
