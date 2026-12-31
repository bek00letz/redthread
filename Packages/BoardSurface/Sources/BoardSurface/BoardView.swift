import AppKit

/// An open surface with things and threads on it, for the pinboard and for all three boards.
///
/// It is given what to show and says what the author's hand did. See `BoardOwner`.
@MainActor
public final class BoardView: NSView {
    public weak var owner: BoardOwner?
    public var look = BoardLook() {
        didSet { canvas.forgetFaces() }
    }
    /// How large words are, where 1 is the usual size. The app gives the size its author chose. macOS has a setting of its own
    /// but tells it to no other app; should text styles ever follow it, the board does too.
    public var textSize = NSFont.preferredFont(forTextStyle: .body).pointSize / 13 {
        didSet {
            textSize = textSize.isFinite ? min(max(textSize, 0.75), 3) : 1
            guard textSize != oldValue else { return }
            plan.textSize = textSize
            canvas.forgetFaces()
            // What was seen at actual size still is.
            if hasLooked { glide = nil; place(camera.zoomed(to: camera.zoom * textSize / oldValue, at: middle)) }
        }
    }
    /// From here on every word on a card is shown.
    var readable: CGFloat { plan.readable }
    public private(set) var contents = BoardContents()
    /// Things and threads. Setting it doesn't tell the owner, who knows already.
    public var picked: Set<BoardID> {
        get { picks }
        set { setPicked(newValue, tells: false) }
    }
    /// Shown in the middle while there is nothing on the board.
    public var emptyView: NSView? {
        didSet {
            oldValue?.removeFromSuperview()
            if let emptyView { addSubview(emptyView) }
            placeEmptyView()
        }
    }
    /// The part of the view that something else covers, such as a toolbar.
    public var covered = NSEdgeInsetsZero {
        didSet { margins = Margins(top: covered.top, left: covered.left, bottom: covered.bottom, right: covered.right) }
    }

    // What the canvas draws. Everything is worked out before it does.
    var plan = Plan()
    private(set) var camera = Camera()
    var picks: Set<BoardID> = []
    var hovered: BoardID?
    /// The corner under the pointer, and the thread whose loop is.
    var overCorner: Corner?, pointedLoop: BoardID?
    /// The thread that says all its words while the pointer rests on it.
    var saidThread: BoardID?
    var guides: [Guide] = []
    var hand = Hand.free
    var nudge: (ids: Set<BoardID>, by: CGVector)?
    var isHoldingSpace = false
    var showsKeyboard = false
    var settling = Settling()
    /// What was picked last, where the keyboard goes on from.
    var lead: BoardID?
    /// Where the pointer was last, in the view.
    var pointer = CGPoint.zero

    let canvas = Canvas()
    let scroll = PanView()
    private let paper = Paper()
    private(set) var margins = Margins()
    private var extent = CGRect.zero
    private var isPlacing = false
    /// Asked for before the view had a size.
    private var wanted: BoardViewport?
    private var hasLooked = false
    private(set) var glide: ViewportGlide?
    private var link: CADisplayLink?
    private var lastTick: CFTimeInterval?
    private var work: (id: BoardID, room: NSView)?
    private var wordWidths: [String: CGFloat] = [:]
    var isPinching = false
    private var isPinchPaused = false
    private var rawZoom: CGFloat = 1
    /// How often the owner showed something, to know whether it did while it was told of a move.
    private(set) var edition = 0
    var isTelling = false
    /// What answers while something is dragged here from elsewhere.
    var takingOn: BoardID? { didSet { if takingOn != oldValue { canvas.needsDisplay = true } } }
    var speaking: [BoardID: SpokenThing] = [:]
    /// Where VoiceOver started a thread, and where Tab went through the threads from.
    var spokenThreadStart: BoardID?
    var threadsStart: BoardID?
    /// Tests move time on by hand.
    var movesInTests: Bool?

    public override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        clipsToBounds = true
        canvas.board = self
        plan.textSize = textSize
        scroll.documentView = paper
        for view in [canvas, scroll] {
            view.frame = bounds
            addSubview(view)
        }
        scroll.moved = { [weak self] in self?.didScroll() }
        scroll.pinched = { [weak self] in self?.pinch(by: $0, at: $1, $2) }
        scroll.askedCloser = { [weak self] in self?.lookCloser(at: $0) }
        scroll.extentHeld = { [weak self] in self?.held($0) ?? $0 }
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeInKeyWindow, .inVisibleRect], owner: self
        ))
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(displayOptionsChanged), name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil
        )
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { fatalError("Boards are made in code.") }

    public override var isFlipped: Bool { true }

    // MARK: Showing

    /// Shows this from now on. What was there already glides to its new place, and what is new fades in.
    public func show(_ new: BoardContents) {
        edition += 1
        let before = Dictionary(zip(plan.ids, plan.frames.map(\.origin)), uniquingKeysWith: { $1 }), wasEmpty = contents.things.isEmpty
        let old = (contents: contents, plan: plan)
        contents = new
        plan = Plan(things: new.things.map { ($0.id, $0.frame) }, threads: new.threads, textSize: textSize, after: plan) { widthOfWords($0) }
        if let parts = Self.parts(from: old.contents, old.plan, to: new, plan) { canvas.renew(parts) } else { canvas.renew() }
        let known = Set(plan.ids).union(new.threads.map(\.id))
        hand.keep(only: known)
        if let nudge, !nudge.ids.isSubset(of: known) { self.nudge = nil }
        if hovered.map({ !known.contains($0) }) == true { hovered = nil }
        if saidThread.map({ !known.contains($0) }) == true { (saidThread, pointedLoop) = (nil, nil) }
        if lead.map({ !known.contains($0) }) == true { lead = nil }
        speaking = speaking.filter { known.contains($0.key) }
        if spokenThreadStart.map({ !known.contains($0) }) == true { spokenThreadStart = nil }
        glideHome(from: before, fresh: wasEmpty ? [] : Set(plan.ids).subtracting(before.keys))
        if !picks.isSubset(of: known) { setPicked(picks.intersection(known), tells: true) }
        if work.map({ !known.contains($0.id) }) == true { endWork() }
        placeEmptyView()
        if hasLooked { place(glide?.now ?? camera.viewport, keepsPlace: true) } else { lookForTheFirstTime() }
        NSAccessibility.post(element: self, notification: .layoutChanged)
    }

    /// Threads whose words are said in full in front of everything, for as long as the author looks at them.
    func isSaid(_ id: BoardID) -> Bool { saidThread == id && !picks.contains(id) || camera.zoom < readable && picks.contains(id) && plan.thread(id)?.keepsWords == false }

    /// How much room words on a thread need at actual size. Finding out takes a while, and they seldom change.
    private func widthOfWords(_ words: String) -> CGFloat {
        if let known = wordWidths[words] { return known }
        if wordWidths.count > 2_000 { wordWidths = [:] }
        let width = NSAttributedString(string: words, attributes: [.font: Painter.wordsFont(1)]).size().width.rounded(.up)
        wordWidths[words] = width
        return width
    }

    /// The parts of the board that look different, or nil when everything may.
    private static func parts(from old: BoardContents, _ before: Plan, to new: BoardContents, _ after: Plan) -> [CGRect]? {
        guard before.ids == after.ids, old.threads.map(\.id) == new.threads.map(\.id) else { return nil }
        var parts: [CGRect] = []
        for index in after.ids.indices where before.frames[index] != after.frames[index] || !old.things[index].looksLike(new.things[index]) {
            parts += [before.frames[index], after.frames[index]]
        }
        for index in after.threads.indices where before.threads[index] != after.threads[index] || before.routes[index] != after.routes[index] {
            parts += [before.room(ofThread: index), after.room(ofThread: index)].compactMap(\.self)
        }
        return parts
    }

    /// From where things are seen to where they belong. With Reduce Motion they are there at once.
    func glideHome(from before: [BoardID: CGPoint], fresh: Set<BoardID> = []) {
        var away: [BoardID: CGVector] = [:]
        let held = self.held
        for (id, was) in before where !held.contains(id) {
            if let home = plan.home(of: id)?.origin { away[id] = CGVector(dx: was.x - home.x, dy: was.y - home.y) }
        }
        settling = canMove ? Settling(from: away, fresh: fresh) : Settling()
        placeThings()
        run()
    }

    var seen: [BoardID: CGPoint] { Dictionary(zip(plan.ids, plan.frames.map(\.origin)), uniquingKeysWith: { $1 }) }

    /// Puts everything where it is seen now: at home, on its way there, or in the hand.
    func placeThings() {
        var away = settling.away
        // What the owner shows while it is told of a move has that move in it already.
        if !isTelling {
            if case .moving(let move) = hand { for id in move.ids { away[id] = move.by } }
            if let nudge { for id in nudge.ids { away[id] = nudge.by } }
        }
        canvas.renew(plan.place(away, sized: isTelling ? nil : sizing), isMoving: true)
        canvas.renew(plan.settleWords(zoom: camera.zoom, moves: canMove), isMoving: true)
        if !plan.isStill { run() }
        if !settling.isDone { canvas.renew(settling.fresh.compactMap(plan.room)) }
        placeWork()
        canvas.needsDisplay = true
    }

    /// What the hand has hold of.
    var held: Set<BoardID> {
        if case .moving(let move) = hand { return move.ids }
        return nudge?.ids ?? []
    }

    // MARK: Looking

    /// Where the author looks. Read it to remember it, and set it to go back there. Until it is set, everything is in sight,
    /// or of a large board the beginning, as small as it can still be read.
    public var viewport: BoardViewport {
        get { wanted ?? glide?.to ?? camera.viewport }
        set {
            guard newValue.isSound else { return }
            glide = nil
            if hasLooked { place(newValue) } else { wanted = newValue; lookForTheFirstTime() }
        }
    }

    var limits: ZoomLimits {
        var limits = ZoomLimits(actual: textSize)
        // Everything always fits, however large the board is.
        if let all = plan.bounds, camera.size.width > 0 { limits.lowest = min(limits.lowest, camera.fitting(all, actual: textSize, margins: margins).zoom) }
        return limits
    }

    /// As when it is seen for the first time.
    public func lookFromTheBeginning() { go(to: beginning) }

    private var beginning: BoardViewport { camera.beginning(plan.bounds ?? .zero, least: readable, actual: textSize, margins: margins) }

    private func lookForTheFirstTime() {
        guard camera.size.width > 0, camera.size.height > 0, wanted != nil || !contents.things.isEmpty else { return }
        hasLooked = true
        let start = wanted ?? beginning
        wanted = nil
        place(start)
    }

    /// - Parameter keepsPlace: the board may have become smaller. What is looked at stays in sight all the same.
    /// - Parameter isGliding: on the way back from past a limit.
    func place(_ viewport: BoardViewport, keepsPlace: Bool = false, isGliding: Bool = false) {
        guard camera.size.width > 0, camera.size.height > 0 else { return }
        // A loop is as large as the zoom makes it, and doesn't wait for a spring.
        if viewport.zoom != camera.zoom, !plan.isStill { canvas.renew(plan.endCurls()) }
        camera.viewport = viewport
        if !isPinching, !isGliding { camera.viewport.zoom = limits.clamp(viewport.zoom) }
        extent = Camera.extent(of: plan.bounds, in: camera.size)
        if keepsPlace || !hand.isFree { extent = extent.union(camera.visible) }
        camera.viewport = camera.held(in: extent)
        isPlacing = true
        paper.setFrameSize(CGSize(width: extent.width * camera.zoom, height: extent.height * camera.zoom))
        let from = camera.visible.origin
        scroll.contentView.setBoundsOrigin(CGPoint(x: (from.x - extent.minX) * camera.zoom, y: (from.y - extent.minY) * camera.zoom))
        scroll.reflectScrolledClipView(scroll.contentView)
        isPlacing = false
        placeWork()
        canvas.needsDisplay = true
    }

    /// Two fingers, the scroll bars, or the board gliding on after them.
    private func didScroll() {
        guard !isPlacing, hasLooked, camera.size.width > 0 else { return }
        glide = nil
        let shown = scroll.contentView.bounds
        camera.viewport.center = CGPoint(x: shown.midX / camera.zoom + extent.minX, y: shown.midY / camera.zoom + extent.minY)
        placeWork()
        followHand()
        canvas.needsDisplay = true
    }

    /// What the scroll view asks before it springs back from an edge.
    private func held(_ bounds: CGRect) -> CGRect {
        func hold(_ from: CGFloat, _ shown: CGFloat, _ length: CGFloat) -> CGFloat {
            shown >= length ? (length - shown) / 2 : min(max(from, 0), length - shown)
        }
        var bounds = bounds
        bounds.origin.x = hold(bounds.minX, bounds.width, paper.frame.width)
        bounds.origin.y = hold(bounds.minY, bounds.height, paper.frame.height)
        return bounds
    }

    /// Goes there on a spring that any other movement takes over from.
    func go(to goal: BoardViewport) {
        guard hasLooked else { return }
        var there = camera
        there.viewport = BoardViewport(center: goal.center, zoom: limits.clamp(goal.zoom))
        let goal = there.held(in: Camera.extent(of: plan.bounds, in: camera.size))
        guard goal != camera.viewport else { glide = nil; return }
        if canMove {
            glide = ViewportGlide(from: camera.viewport, to: goal)
            run()
        } else {
            place(goal)
        }
    }

    /// Brings a thing or a thread into sight, if it isn't.
    public func reveal(_ id: BoardID) {
        guard let rect = plan.frame(of: id) ?? plan.route(of: id)?.bounds else { return }
        var camera = camera
        camera.viewport = viewport
        go(to: camera.revealing(rect, margins: margins))
    }

    /// The part of the board that is in sight and not covered.
    public var visible: CGRect {
        let shown = CGRect(x: margins.left, y: margins.top, width: max(bounds.width - margins.left - margins.right, 0), height: max(bounds.height - margins.top - margins.bottom, 0))
        let from = camera.toBoard(shown.origin)
        return CGRect(x: from.x, y: from.y, width: shown.width / camera.zoom, height: shown.height / camera.zoom)
    }

    /// Where the pointer is on the board. Nil if it is elsewhere.
    public var pointed: CGPoint? {
        guard let window else { return nil }
        let place = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        return visibleRect.contains(place) ? camera.toBoard(place) : nil
    }

    /// Where a thing or the middle of a thread is seen, in this view, for something that hangs from it.
    public func place(of id: BoardID) -> CGRect? {
        if let frame = plan.frame(of: id) { return camera.toView(frame) }
        // Words beside their line are what the author clicked and reads.
        if let words = plan.number(ofThread: id).flatMap({ plan.wholeWords($0, zoom: camera.zoom) }) { return camera.toView(words.rect) }
        guard let middle = plan.route(of: id)?.middle else { return nil }
        let there = camera.toView(middle)
        return CGRect(x: there.x - 1, y: there.y - 8, width: 2, height: 16)
    }

    // MARK: Zooming

    private func step(closer: Bool) {
        // Twice in a row goes two steps, also while the first is on its way.
        go(to: camera.zoomed(to: limits.next(from: glide?.to.zoom ?? camera.zoom, isCloser: closer), at: middle))
    }

    /// The middle of what isn't covered.
    var middle: CGPoint {
        CGPoint(x: (bounds.width + margins.left - margins.right) / 2, y: (bounds.height + margins.top - margins.bottom) / 2)
    }

    @objc public func zoomIn(_ sender: Any?) { step(closer: true) }
    @objc public func zoomOut(_ sender: Any?) { step(closer: false) }
    @objc public func zoomToActualSize(_ sender: Any?) { go(to: camera.zoomed(to: textSize, at: middle)) }
    @objc public func zoomToFit(_ sender: Any?) { go(to: camera.fitting(plan.bounds ?? .zero, actual: textSize, margins: margins)) }

    enum PinchPhase { case begins, goesOn, ends }

    /// What is under the pointer stays there. Past the limits it gives a little and springs back.
    func pinch(by part: CGFloat, at place: CGPoint, _ phase: PinchPhase) {
        guard hasLooked else { return }
        if phase == .begins || !isPinching {
            glide = nil
            (isPinching, rawZoom) = (true, camera.zoom)
        }
        rawZoom = min(max(rawZoom * max(1 + part, 0.1), limits.lowest / 8), limits.highest * 8)
        self.place(camera.zoomed(to: limits.soften(rawZoom), at: place))
        if phase == .ends { isPinching = false }
        pinchGoesOn()
        guard phase == .ends else { return }
        canvas.needsDisplay = true
        let held = limits.clamp(camera.zoom)
        if held != camera.zoom {
            let back = camera.zoomed(to: held, at: place)
            // Not through `place`, which would be back at once.
            if canMove { glide = ViewportGlide(from: camera.viewport, to: back); run() } else { self.place(back) }
        }
    }

    /// Two fingers tapped twice: what is there fills the view, and again: everything.
    func lookCloser(at place: CGPoint) {
        guard case .thing(let id) = plan.hit(place, camera), let frame = plan.frame(of: id) else { return zoomToFit(nil) }
        let close = camera.fitting(frame, actual: textSize, margins: margins)
        go(to: abs(camera.zoom - close.zoom) < 0.01 ? camera.fitting(plan.bounds ?? .zero, actual: textSize, margins: margins) : close)
    }

    /// The zoom changes from one moment to the next. Fingers that stay on the trackpad and don't move are at rest.
    var isZooming: Bool { isPinching && !isPinchPaused || glide.map { abs($0.to.zoom - camera.zoom) > 0.0001 } == true }

    /// Nothing moves, so there is time to draw ahead.
    var isResting: Bool { !isZooming && glide == nil && settling.isDone && hand.isFree && nudge == nil && plan.isStill }

    /// Everything that moves at this moment, if it all goes the same way.
    var together: (ids: Set<BoardID>, by: CGVector)? {
        if !settling.isDone { return held.isEmpty ? settling.together : nil }
        if case .moving(let move) = hand { return (move.ids, move.by) }
        return nudge
    }

    private func pinchGoesOn() {
        isPinchPaused = false
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(pinchPauses), object: nil)
        if isPinching { perform(#selector(pinchPauses), with: nil, afterDelay: 0.12, inModes: [.common]) }
    }

    @objc func pinchPauses() {
        isPinchPaused = true
        canvas.needsDisplay = true
    }

    // MARK: Moving

    var canMove: Bool { movesInTests ?? (window?.isVisible == true && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) }

    private var needsTime: Bool {
        if glide != nil || !settling.isDone || canvas.isFading || !plan.isStill { return true }
        return hand.pullsAtEdges && EdgePull.speed(at: pointer, in: camera.size) != .zero
    }

    /// Keeps going until everything has arrived. Nothing runs on a board that rests.
    func run() {
        guard needsTime, link == nil, window != nil else { return }
        lastTick = nil
        link = displayLink(target: self, selector: #selector(tick))
        link?.add(to: .main, forMode: .common)
    }

    @objc private func tick(_ link: CADisplayLink) {
        let step = lastTick.map { link.targetTimestamp - $0 } ?? link.duration
        lastTick = link.targetTimestamp
        advance(by: min(max(step, 0), 0.05))
        if !needsTime { stop() }
    }

    private func stop() {
        link?.invalidate()
        link = nil
    }

    func advance(by step: TimeInterval) {
        canvas.advance(by: step)
        if var glide {
            glide.advance(by: step)
            self.glide = glide.isDone ? nil : glide
            place(glide.now, keepsPlace: true, isGliding: true)
        }
        if !settling.isDone {
            let fresh = settling.fresh
            settling.advance(by: step)
            placeThings()
            if settling.isDone { canvas.renew(fresh.compactMap(plan.room)) }
        }
        if !plan.isStill { canvas.renew(plan.advanceCurls(by: step), isMoving: true) }
        let pull = hand.pullsAtEdges ? EdgePull.speed(at: pointer, in: camera.size) : .zero
        if pull != .zero {
            var viewport = camera.viewport
            viewport.center.x += pull.dx * step / camera.zoom
            viewport.center.y += pull.dy * step / camera.zoom
            place(viewport)
            followHand()
        }
    }

    // MARK: Working on one thing

    /// Puts a real view over a thing, such as a note that is being written. It goes where the thing goes. One at a time.
    public func work(on id: BoardID, with view: NSView) {
        endWork()
        guard let frame = plan.frame(of: id) else { return }
        let room = NSView()
        room.clipsToBounds = true
        room.autoresizesSubviews = false
        room.addSubview(view)
        paper.addSubview(room)
        work = (id, room)
        placeWork()
        canvas.renew([frame])
    }

    public func endWork() {
        guard let work else { return }
        self.work = nil
        // The keyboard comes back here from what is about to go.
        if let editor = window?.firstResponder as? NSView, editor.isDescendant(of: work.room) { window?.makeFirstResponder(self) }
        work.room.subviews.forEach { $0.removeFromSuperview() }
        work.room.removeFromSuperview()
        canvas.renew([plan.frame(of: work.id)].compactMap(\.self))
    }

    var workedOn: BoardID? { work?.id }
    var workView: NSView? { work?.room.subviews.first }

    private func placeWork() {
        guard let work, let frame = plan.frame(of: work.id) else { return }
        work.room.frame = CGRect(
            x: (frame.minX - extent.minX) * camera.zoom, y: (frame.minY - extent.minY) * camera.zoom,
            width: frame.width * camera.zoom, height: frame.height * camera.zoom
        )
        // It has the size it has on the board, and is only shown larger or smaller.
        work.room.setBoundsSize(frame.size)
        work.room.subviews.first?.frame = CGRect(origin: .zero, size: frame.size)
    }

    // MARK: Around it

    public override func layout() {
        super.layout()
        for view in [canvas, scroll] as [NSView] where view.frame != bounds { view.frame = bounds }
        placeEmptyView()
        guard camera.size != bounds.size else { return }
        camera.size = bounds.size
        if hasLooked { place(camera.viewport, keepsPlace: true) } else { lookForTheFirstTime() }
    }

    private func placeEmptyView() {
        guard let emptyView else { return }
        emptyView.isHidden = !contents.things.isEmpty
        var size = emptyView.fittingSize
        if size.width == 0 || size.height == 0 { size = emptyView.frame.size }
        size = CGSize(width: min(size.width, max(bounds.width - 40, 0)), height: min(size.height, max(bounds.height - 40, 0)))
        emptyView.frame = CGRect(x: (middle.x - size.width / 2).rounded(), y: (middle.y - size.height / 2).rounded(), width: size.width, height: size.height)
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stop()
        if window == nil { arrive() }
        // A name for what is too small to read. The words come from `stringForToolTip`.
        removeAllToolTips()
        if window != nil { addToolTip(CGRect(x: -1e5, y: -1e5, width: 2e5, height: 2e5), owner: self, userData: nil) }
    }

    public override func viewWillMove(toWindow new: NSWindow?) {
        super.viewWillMove(toWindow: new)
        if new == nil { letGo() }
    }

    /// Everything on its way is there at once.
    private func arrive() {
        canvas.endFade()
        if let glide { self.glide = nil; place(glide.to) }
        canvas.renew(settling.fresh.compactMap(plan.room))
        settling = Settling()
        canvas.renew(plan.endCurls())
        placeThings()
    }

    @objc private func displayOptionsChanged() {
        if !canMove { arrive() }
        canvas.forgetFaces()
    }

    // MARK: Picking

    func setPicked(_ new: Set<BoardID>, lead: BoardID? = nil, tells: Bool) {
        if let lead { self.lead = lead } else if self.lead.map({ !new.contains($0) }) ?? true { self.lead = new.count == 1 ? new.first : nil }
        if !new.isEmpty { showsKeyboard = false }
        guard new != picks else { return }
        canvas.renew(new.symmetricDifference(picks).compactMap(plan.room))
        picks = new
        canvas.expect(movable(new, asks: false))
        NSAccessibility.post(element: self, notification: .selectedChildrenChanged)
        if tells { owner?.board(self, didPick: new) }
    }
}

extension BoardView: NSViewToolTipOwner {
    public func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData: UnsafeMutableRawPointer?) -> String {
        guard camera.zoom < readable else { return "" }
        switch plan.hit(point, camera) {
        case .thing(let id): return plan.index(of: id).map { contents.things[$0].spokenName } ?? ""
        case .thread(let id): return spokenName(ofThread: id) ?? ""
        case .ground: return ""
        }
    }
}

/// Only gives the scroll view something to scroll. What is seen is drawn by the canvas behind it.
private final class Paper: NSView {
    override var isFlipped: Bool { true }
    override static var isCompatibleWithResponsiveScrolling: Bool { false }
}

/// Apple's own scrolling, with its momentum and the way it gives at the edges. The zoom is ours, because the canvas has to
/// know it at every moment.
final class PanView: NSScrollView {
    var moved: () -> Void = {}
    var pinched: (CGFloat, CGPoint, BoardView.PinchPhase) -> Void = { _, _, _ in }
    var askedCloser: (CGPoint) -> Void = { _ in }
    var extentHeld: (CGRect) -> CGRect = { $0 }

    override static var isCompatibleWithResponsiveScrolling: Bool { false }

    override init(frame: NSRect) {
        super.init(frame: frame)
        contentView = Clip()
        drawsBackground = false
        contentView.drawsBackground = false
        automaticallyAdjustsContentInsets = false
        (hasHorizontalScroller, hasVerticalScroller, autohidesScrollers) = (true, true, true)
        scrollerStyle = .overlay
        (horizontalScrollElasticity, verticalScrollElasticity) = (.allowed, .allowed)
        usesPredominantAxisScrolling = false
        contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(boundsChanged), name: NSView.boundsDidChangeNotification, object: contentView)
        // A mouse that was just connected would bring back the wide scroll bars.
        NotificationCenter.default.addObserver(self, selector: #selector(styleChanged), name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Boards are made in code.") }

    @objc private func boundsChanged() { moved() }
    @objc private func styleChanged() { scrollerStyle = .overlay }

    private func place(of event: NSEvent) -> CGPoint {
        // Flipped, like the board, whichever way this view is.
        let place = convert(event.locationInWindow, from: nil)
        return isFlipped ? place : CGPoint(x: place.x, y: bounds.height - place.y)
    }

    override func magnify(with event: NSEvent) {
        let phase: BoardView.PinchPhase = event.phase == .began ? .begins : event.phase == .ended || event.phase == .cancelled ? .ends : .goesOn
        pinched(event.magnification, place(of: event), phase)
    }

    override func smartMagnify(with event: NSEvent) { askedCloser(place(of: event)) }

    override func scrollWheel(with event: NSEvent) {
        // For a mouse without a trackpad, as in most drawing apps.
        guard event.modifierFlags.contains(.command) else { return super.scrollWheel(with: event) }
        guard event.momentumPhase.isEmpty, event.scrollingDeltaY != 0 else { return }
        pinched(min(max(event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 0.005 : 0.05), -0.3), 0.3), place(of: event), .ends)
    }

    private final class Clip: NSClipView {
        override var isFlipped: Bool { true }
        override func constrainBoundsRect(_ proposed: NSRect) -> NSRect { (superview as? PanView)?.extentHeld(proposed) ?? proposed }
    }
}
