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
            guard hasLooked else { return }
            glide = nil
            place(byItself ?? camera.zoomed(to: camera.zoom * textSize / oldValue, at: middle))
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
    var hand = Hand.free { didSet { if hand.isFree, !oldValue.isFree { followArrangement() } } }
    var nudge: (ids: Set<BoardID>, by: CGVector)? { didSet { if nudge == nil, oldValue != nil { followArrangement() } } }
    var isHoldingSpace = false
    var showsKeyboard = false
    var settling = Settling()
    /// What was picked last, where the keyboard goes on from.
    var lead: BoardID?
    /// Where the pointer was last, in the view.
    var pointer = CGPoint.zero

    let canvas = Canvas()
    let scroll = PanView()
    private let paper = Paper(), free = FreeSpace()
    /// The part of the view that something else covers: a toolbar, or a panel on either side.
    private(set) var margins = Margins()
    private var extent = CGRect.zero
    private var isPlacing = false
    /// Asked for before the view had a size.
    private var wanted: BoardViewport?, sought: BoardID?
    private var hasLooked = false
    /// Who says what is in sight. Until the author moves the view, the board does, and what fits stays in sight whatever happens
    /// around it. From then on it is their view, and isn't moved back.
    /// On a board too large to be seen whole it may have gone to somebody. It stays there only until everybody fits again.
    private enum Sight { case beginning, everything, somebody, theirs }
    private var sight = Sight.beginning
    /// Where everybody stood when the view last followed them, and whom the author was busy with. Nil while nothing has changed since.
    private var earlier: (homes: [BoardID: CGRect], busy: Set<BoardID>)?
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
        // AppKit lays nothing out again when only what lies over a view changes. This view has the size of what is free, so it hears of it.
        free.isHidden = true
        free.changed = { [weak self] in self?.lookAround() }
        free.translatesAutoresizingMaskIntoConstraints = false
        addSubview(free)
        NSLayoutConstraint.activate([
            free.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor), free.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor),
            free.leftAnchor.constraint(equalTo: safeAreaLayoutGuide.leftAnchor), free.rightAnchor.constraint(equalTo: safeAreaLayoutGuide.rightAnchor),
        ])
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

    /// Shows this from now on. What was there already glides to its new place, and what is new fades in. The view follows them, on
    /// the same spring (`followArrangement`).
    /// - Parameter current: what something that isn't there any more is called now.
    public func show(_ new: BoardContents, current: (BoardID) -> BoardID = { $0 }) {
        edition += 1
        let wasEmpty = contents.things.isEmpty
        let old = (contents: contents, plan: plan)
        contents = new
        plan = Plan(things: new.things.map { ($0.id, $0.frame) }, threads: new.threads, decorations: Set(new.things.filter(\.isDecoration).map(\.id)), isInOrder: new.isInOrder, textSize: textSize, after: plan) { widthOfWords($0) }
        if let parts = Self.parts(from: old.contents, old.plan, to: new, plan) { canvas.renew(parts) } else { canvas.renew() }
        let known = Set(plan.ids).union(new.threads.map(\.id))
        func byNow<Value>(_ all: [BoardID: Value]) -> [BoardID: Value] {
            // Two who are one now come from where the one stood who is still there.
            all.reduce(into: all.filter { known.contains($0.key) }) { now, one in
                if !known.contains(one.key), case let id = current(one.key), now[id] == nil { now[id] = one.value }
            }
        }
        let before = byNow(Dictionary(zip(old.plan.ids, old.plan.frames.map(\.origin)), uniquingKeysWith: { $1 }))
        if let earlier { self.earlier = (byNow(earlier.homes), Set(earlier.busy.map { known.contains($0) ? $0 : current($0) })) }
        // What the author moves by hand goes where they put it, and takes no view along.
        if hasLooked, earlier == nil, !isTelling, !plan.standsAs(old.plan) {
            let busy = picks.flatMap { id in old.plan.thread(id).map { $0.from.things + $0.to.things } ?? [id] }
            let homes = Dictionary(old.plan.ids.map { ($0, old.plan.home(of: $0)!) }, uniquingKeysWith: { $1 })
            earlier = (byNow(homes), Set(busy.map { known.contains($0) ? $0 : current($0) }))
        }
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
        followArrangement()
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

    /// The board comes into sight: where the author left it, or else with everything on it. Of a large board that is the beginning,
    /// as small as it can still be read.
    public func open(at place: BoardViewport?) {
        if let place { return viewport = place }
        (sight, glide, wanted) = (.beginning, nil, nil)
        if hasLooked { self.place(beginning) } else { lookForTheFirstTime() }
    }

    /// Where the author moved the view to, or went to somebody, to remember it for `open`. Nil while the board shows by itself what fits.
    public var chosenViewport: BoardViewport? { byItself == nil ? viewport : nil }

    /// Where the author looks. Setting it is the same as moving there by hand.
    public var viewport: BoardViewport {
        get { wanted ?? glide?.to ?? camera.viewport }
        set {
            guard newValue.isSound else { return }
            (glide, sight) = (nil, .theirs)
            if hasLooked { place(newValue) } else { wanted = newValue; lookForTheFirstTime() }
        }
    }

    var limits: ZoomLimits {
        var limits = ZoomLimits(actual: textSize)
        // Everything always fits, however large the board is.
        if let all = bounded, camera.size.width > 0 { limits.lowest = min(limits.lowest, camera.fitting(all, actual: textSize, margins: margins).zoom) }
        return limits
    }

    /// As when it is seen for the first time.
    public func lookFromTheBeginning() { go(to: beginning, .beginning) }

    /// How small everything may be for all of it to be seen at first, where that is less than what can just be read. Of what doesn't fit
    /// then the beginning is seen, as large as this.
    public var leastAtFirst: CGFloat?
    private var least: CGFloat { max(readable, (leastAtFirst ?? 0) * textSize) }

    private var beginning: BoardViewport { camera.beginning(bounded ?? .zero, least: least, actual: textSize, margins: margins) }

    private var everything: BoardViewport { camera.fitting(bounded ?? .zero, actual: textSize, margins: margins) }

    /// Everything on the board, where it belongs. What is still on its way there is seen elsewhere, but nobody should look for it there.
    private var bounded: CGRect? { settling.isDone ? plan.bounds : plan.homeBounds }

    /// All of it can be seen at once, large enough to read or because the author asked for that.
    private var isWholeSeen: Bool { sight == .everything || sight != .theirs && everything.zoom >= least }

    /// Where the board looks as long as the author hasn't moved it.
    private var byItself: BoardViewport? {
        switch sight {
        case .beginning: beginning
        case .everything: everything
        case .somebody: isWholeSeen ? beginning : nil
        case .theirs: nil
        }
    }

    private func lookForTheFirstTime() {
        guard camera.size.width > 0, camera.size.height > 0, wanted != nil || !contents.things.isEmpty else { return }
        hasLooked = true
        let start = wanted ?? beginning
        wanted = nil
        place(start)
        if let sought, let rect = room(of: sought) { place(camera.revealing(rect, margins: margins)) }
        sought = nil
    }

    /// Where something is, or will be once it has arrived.
    private func room(of id: BoardID) -> CGRect? {
        if settling.isDone || held.contains(id) { return plan.frame(of: id) ?? plan.route(of: id)?.bounds }
        if let home = plan.home(of: id) { return home }
        return plan.thread(id).flatMap { union(($0.from.things + $0.to.things).compactMap(plan.home)) } ?? plan.route(of: id)?.bounds
    }

    private func union(_ all: [CGRect]) -> CGRect? { all.dropFirst().reduce(all.first) { $0?.union($1) } }

    /// The view has another size, or something else lies over it: a panel that comes or goes, or a toolbar.
    private func surroundings(_ size: CGSize, _ new: Margins) {
        let isResized = size != camera.size, looked = goal.visibleFree(margins)
        (margins, camera.size) = (new, size)
        placeEmptyView()
        // A window that is being made larger or smaller takes the board along. Nothing else throws it aside.
        if hasLooked { keepInSight(looked, isResized: isResized) } else { lookForTheFirstTime() }
    }

    /// Where the view is going, or is.
    private var goal: Camera {
        var there = camera
        there.viewport = glide?.to ?? camera.viewport
        return there
    }

    /// Goes to where the board looks by itself, if anything of that isn't in sight. Nothing moves that doesn't have to, because the
    /// author may be about to click there. What was picked and in sight stays in sight.
    /// - Parameter looked: what was in sight before.
    private func keepInSight(_ looked: CGRect, isResized: Bool = false) {
        var there = goal
        if let all = byItself, isResized || !stillShows(there, all) { there.viewport = all }
        let kept = picks.compactMap(room).filter { looked.contains(CGPoint(x: $0.midX, y: $0.midY)) }
        if let all = union(kept), there.isRoomy(for: all, margins) || kept.count == 1 {
            there.viewport = there.revealing(all, margins: margins)
        }
        // What nobody has seen yet is there at once.
        if isResized || !canMove || !canvas.wasDrawn {
            glide = nil
            place(there.viewport, keepsPlace: true)
        } else {
            glide(to: there.viewport)
        }
    }

    private func glide(to viewport: BoardViewport) {
        guard viewport != goal.viewport else { return }
        if canMove, canvas.wasDrawn {
            glide = ViewportGlide(from: camera.viewport, to: viewport)
            run()
        } else {
            glide = nil
            place(viewport, keepsPlace: true)
        }
    }

    /// Somebody came, went or stands elsewhere, and the author didn't move them: a tie, an undo, a new reading, another name. A board
    /// that looks by itself shows everybody again who fits. Whoever the author is busy with stays as near as can be to where they
    /// are seen, in a view the author moved as well, if they would leave it. It waits for the hand to let go.
    private func followArrangement() {
        guard hasLooked, hand.isFree, nudge == nil, !isTelling, let earlier else { return }
        self.earlier = nil
        guard let all = bounded else { return }
        var there = goal
        let looked = there.visibleFree(margins)
        var busy = earlier.busy.filter { id in plan.home(of: id) != nil && earlier.homes[id].map { looked.contains(CGPoint(x: $0.midX, y: $0.midY)) } == true }
        // Not everybody has room. Then it is about the one the keyboard is at.
        if let rect = union(busy.compactMap(plan.home)), !there.isRoomy(for: rect, margins), let one = lead.flatMap({ busy.contains($0) ? $0 : nil }) ?? busy.min(by: { $0.name < $1.name }) { busy = [one] }
        let was = union(busy.compactMap { earlier.homes[$0] }), now = union(busy.compactMap(plan.home))
        /// The view in which they are seen where they were.
        func along(_ zoom: CGFloat) -> BoardViewport? {
            guard let was, let now else { return nil }
            let seen = there.toView(CGPoint(x: was.midX, y: was.midY))
            return BoardViewport(center: CGPoint(x: now.midX - (seen.x - there.size.width / 2) / zoom, y: now.midY - (seen.y - there.size.height / 2) / zoom), zoom: zoom)
        }
        if let itself = byItself {
            let others = plan.ids.filter { !busy.contains($0) && earlier.homes[$0] != nil }
            // If only they moved, as after an undo, the rest of the board is what stays still.
            let isAnew = 2 * others.count { earlier.homes[$0] != plan.home(of: $0) } > others.count, isRoomy = there.isRoomy(for: all, margins)
            if isWholeSeen {
                let zoom = isRoomy ? there.zoom : itself.zoom
                if let along = along(zoom), isAnew || !isRoomy {
                    there.viewport = along
                    there.viewport = there.revealing(all, margins: margins)
                } else if !isRoomy || there.revealing(all, margins: margins) != there.viewport {
                    there.viewport = itself
                }
            } else if let now, let along = along(there.zoom) {
                if isAnew { there.viewport = along }
                there.viewport = there.revealing(now, margins: margins)
                if there.viewport != goal.viewport { sight = .somebody }
            } else {
                there.viewport = itself
            }
        } else if let was, let now, was != now, !looked.contains(now), let along = along(there.zoom) {
            there.viewport = along
            there.viewport = there.revealing(now, margins: margins)
        }
        glide(to: there.viewport)
    }

    /// Whether everything the board would show by itself is in sight from there as well, and as large.
    private func stillShows(_ there: Camera, _ goal: BoardViewport) -> Bool {
        guard abs(there.zoom - goal.zoom) < 0.0001, let all = bounded, there.isRoomy(for: all, margins) else { return false }
        return there.revealing(all, margins: margins) == there.viewport
    }

    /// - Parameter keepsPlace: the board may have become smaller. What is looked at stays in sight all the same.
    /// - Parameter isGliding: on the way back from past a limit.
    func place(_ viewport: BoardViewport, keepsPlace: Bool = false, isGliding: Bool = false) {
        guard camera.size.width > 0, camera.size.height > 0 else { return }
        // A loop is as large as the zoom makes it, and doesn't wait for a spring.
        if viewport.zoom != camera.zoom, !plan.isStill { canvas.renew(plan.endCurls()) }
        camera.viewport = viewport
        if !isPinching, !isGliding { camera.viewport.zoom = limits.clamp(viewport.zoom) }
        extent = Camera.extent(of: bounded, in: camera.size)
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
        owner?.boardDidLook(self)
    }

    /// Two fingers, the scroll bars, or the board gliding on after them.
    private func didScroll() {
        guard !isPlacing, hasLooked, camera.size.width > 0 else { return }
        let shown = scroll.contentView.bounds, from = camera.visible.origin
        // AppKit puts the view on whole pixels when it comes into a window. That is nobody's hand.
        guard abs(shown.minX - (from.x - extent.minX) * camera.zoom) > 0.51 || abs(shown.minY - (from.y - extent.minY) * camera.zoom) > 0.51 else { return }
        (glide, sight) = (nil, .theirs)
        camera.viewport.center = CGPoint(x: shown.midX / camera.zoom + extent.minX, y: shown.midY / camera.zoom + extent.minY)
        placeWork()
        followHand()
        canvas.needsDisplay = true
        owner?.boardDidLook(self)
    }

    /// The hand drags the board, or holds something at its edge.
    func handMoved(to viewport: BoardViewport) {
        sight = .theirs
        place(viewport)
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
    private func go(to goal: BoardViewport, _ sight: Sight = .theirs) {
        guard hasLooked else { return }
        // Nobody moved anything if it is there already.
        if sight == .beginning || sight == .everything || goal != viewport { self.sight = sight }
        var there = camera
        there.viewport = BoardViewport(center: goal.center, zoom: limits.clamp(goal.zoom))
        let goal = there.held(in: Camera.extent(of: bounded, in: camera.size))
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
        guard hasLooked else { return sought = id }
        guard let rect = room(of: id) else { return }
        var there = goal
        there.viewport = there.revealing(rect, margins: margins)
        guard hand.isFree, nudge == nil, sight != .theirs else { return go(to: there.viewport) }
        guard isWholeSeen, let all = bounded else { return go(to: there.viewport, .somebody) }
        // Whoever is shown is one of all who are. That is no view the author chose.
        there.viewport = there.revealing(all, margins: margins)
        go(to: there.viewport, sight)
    }

    /// The part of the board that is in sight and not covered.
    public var visible: CGRect {
        // Somebody may ask before AppKit has laid it out.
        if camera.size != bounds.size { lookAround() }
        return camera.visibleFree(margins)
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
    @objc public func zoomToFit(_ sender: Any?) { go(to: everything, .everything) }

    enum PinchPhase { case begins, goesOn, ends }

    /// What is under the pointer stays there. Past the limits it gives a little and springs back.
    func pinch(by part: CGFloat, at place: CGPoint, _ phase: PinchPhase) {
        guard hasLooked else { return }
        if phase == .begins || !isPinching {
            (glide, sight) = (nil, .theirs)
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
        if abs(camera.zoom - close.zoom) < 0.01 { zoomToFit(nil) } else { go(to: close) }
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
            handMoved(to: viewport)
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
        lookAround()
    }

    /// Takes in how large the view is, and what lies over it.
    private func lookAround() {
        // The scroll view tells of its own new size as well. That is nobody's hand.
        isPlacing = true
        for view in [canvas, scroll] as [NSView] where view.frame != bounds { view.frame = bounds }
        isPlacing = false
        let safe = safeAreaInsets, new = Margins(top: safe.top, left: safe.left, bottom: safe.bottom, right: safe.right)
        if camera.size != bounds.size || margins != new { surroundings(bounds.size, new) } else { placeEmptyView() }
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
        canvas.wasDrawn = false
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
        let hit = plan.hit(point, camera)
        // What has no name on it says it at any size.
        if case .thing(let id) = hit, let index = plan.index(of: id), case .drawing(let drawing) = contents.things[index].face, drawing.isAlwaysDrawn { return drawing.name }
        guard camera.zoom < readable else { return "" }
        switch hit {
        case .thing(let id): return plan.index(of: id).map { contents.things[$0].spokenName } ?? ""
        case .thread(let id): return spokenName(ofThread: id) ?? ""
        case .ground: return ""
        }
    }
}

/// Lies where nothing else covers the board, and says when that is elsewhere.
private final class FreeSpace: NSView {
    var changed: () -> Void = {}
    override func setFrameSize(_ size: NSSize) {
        let isNew = size != frame.size
        super.setFrameSize(size)
        if isNew { changed() }
    }
    override func setFrameOrigin(_ origin: NSPoint) {
        let isNew = origin != frame.origin
        super.setFrameOrigin(origin)
        if isNew { changed() }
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
