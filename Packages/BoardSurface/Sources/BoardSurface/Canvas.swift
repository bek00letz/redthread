import AppKit

/// Draws what is in sight, and nothing else. It lies behind the scroll view and is always as large as the view.
///
/// Drawing a large board takes longer than a frame may, so most frames only use what was drawn before:
///
/// - **The view moves:** the picture moves with it, and only the strip that came into sight is drawn.
/// - **Something changes:** only that part is drawn.
/// - **The zoom changes:** the picture is scaled, over a small one of the whole board for what it doesn't reach. When the
///   zoom rests, a sharp one is drawn a little in every frame, and fades in when it is finished.
/// - **Many things move together:** they are drawn once, and slide over the rest. See `Flock`.
final class Canvas: NSView {
    weak var board: BoardView?
    private let painter = Painter()
    private var shown = Picture()
    /// The sharp picture for a new zoom, until it is finished.
    private var next: Picture?
    /// All of the board, as large as the view. Drawn when nothing else is going on.
    private let whole = Picture()
    private var isWholeCurrent = false
    private let wholePainter = Painter()
    private let flock = Flock()
    /// Where a frame is put together from several pictures.
    private var stage = Picture()
    /// What is shown was put together from several pictures, and what lies on top of what isn't exact.
    private var isRough = false
    /// What the sharp picture takes the place of, for a moment.
    private var old: Picture?
    private var fade: TimeInterval?
    /// What changed since, on the board. Nil is everything.
    private var changed: [CGRect]?
    private var isWaiting = false

    /// How long the quiet work may take in one frame, so that it is never noticed.
    var slice: Duration = .milliseconds(4)

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }

    /// Everything looks different.
    func renew() {
        changed = nil
        isWholeCurrent = false
        whole.forget()
        flock.forget()
        needsDisplay = true
    }

    /// Only these parts of the board do.
    /// - Parameter isMoving: only because things are on their way, and not because they look different.
    func renew(_ parts: [CGRect], isMoving: Bool = false) {
        guard !parts.isEmpty else { return }
        if !isMoving || board?.together.map({ $0.ids.count <= Flock.few }) ?? true { flock.forget() }
        changed? += parts
        whole.stale += parts
        // Past a point it is quicker to draw everything than to look through the list.
        if let count = changed?.count, count > 400 { changed = nil }
        if whole.stale.count > 400 { whole.forget() }
        isWholeCurrent = false
        needsDisplay = true
    }

    /// The hand takes hold of these, or lets go. One or a few are lifted off the board, and many only move.
    func lift(_ ids: Set<BoardID>) {
        guard let board else { return }
        if ids.count <= Flock.few { renew(ids.compactMap(board.plan.room)) } else { needsDisplay = true }
    }

    /// What things look like changed, and not only where they are.
    func forgetFaces() {
        painter.faces.forget()
        wholePainter.faces.forget()
        renew()
    }

    /// Those that will move together if anything is dragged. They are drawn ahead of time.
    func expect(_ ids: Set<BoardID>) {
        flock.expect(ids)
        needsDisplay = true
    }

    /// Nothing is left to be drawn sharper, or ahead of time.
    var isFinished: Bool { changed?.isEmpty == true && next == nil && !(hasQuietWork && board?.isResting == true) }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        forgetFaces()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        renew()
    }

    /// Somebody may have seen it since it came into its window.
    var wasDrawn = false

    override func draw(_ dirty: NSRect) {
        guard let board, let context = NSGraphicsContext.current?.cgContext else { return }
        wasDrawn = true
        let look = board.look
        guard board.camera.size.width > 0, board.camera.size.height > 0 else {
            look.groundColor.setFill()
            return bounds.fill()
        }
        let sheet = Sheet(screen: window?.backingScaleFactor ?? 2, space: window?.colorSpace?.cgColorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!)
        let camera = Picture.onWholePixels(board.camera, sheet.screen)
        painter.begin(board, effectiveAppearance)
        var picture = frame(board, camera, sheet)
        if let old, let fade {
            stage.prepare(camera, sheet)
            stage.copy(picture)
            stage.lay(old, scaledTo: camera, strength: Spring.remaining(after: fade))
            picture = stage
        }
        picture.show(in: context)
        drawHelp(board, board.camera, look, sheet.screen)
        guard board.isResting, !isFading else { return }
        quietWork(board, sheet)
        if !isFinished { again() }
    }

    /// The picture for this frame.
    private func frame(_ board: BoardView, _ camera: Camera, _ sheet: Sheet) -> Picture {
        if !board.isZooming, let moving = board.together, moving.ids.count > Flock.few {
            flock.compose(moving.ids, moving.by, camera, sheet, painter, onto: stage)
            (shown, stage) = (stage, shown)
            (changed, next, isRough) = ([], nil, true)
            endFade()
            return shown
        }
        let isOld = shown.camera.map { $0.size == camera.size && ($0.zoom != camera.zoom || next != nil || isRough) } ?? false
        if isOld, board.isZooming || changed != nil {
            if board.isZooming { next = nil }
            endFade()
            // What is there stays true while it is still used, at its own size.
            if let changed, let there = shown.camera {
                shown.ask(for: changed.map { view($0, there) })
                shown.fill(within: nil) { painter.paint($0, there, sheet, into: $1) }
            }
            if board.isZooming {
                if changed != nil { changed = [] }
                return scaled(camera, sheet)
            }
            let sharp = next ?? Picture()
            next = sharp
            sharp.move(to: camera, sheet)
            sharp.ask(for: (changed ?? []).map { view($0, camera) })
            changed = []
            guard sharp.fill(within: slice, { painter.paint($0, camera, sheet, into: $1) }) else {
                if !board.isResting { again() }
                return scaled(camera, sheet)
            }
            if !isRough, board.canMove {
                // From exactly what was seen.
                (old, fade) = (scaled(camera, sheet), 0)
                stage = Picture()
                board.run()
            }
            (shown, next, isRough) = (sharp, nil, false)
            return shown
        }
        if changed?.isEmpty != true { endFade() }
        (next, isRough) = (nil, false)
        shown.move(to: camera, sheet)
        if let changed { shown.ask(for: changed.map { view($0, camera) }) } else { shown.askForAll() }
        changed = []
        shown.fill(within: nil) { painter.paint($0, camera, sheet, into: $1) }
        return shown
    }

    // MARK: From blurred to sharp

    var isFading: Bool { fade != nil }

    func advance(by step: TimeInterval) {
        guard let fade else { return }
        self.fade = fade + step
        if Spring.remaining(after: fade + step) == 0 { endFade() }
        needsDisplay = true
    }

    func endFade() { (old, fade) = (nil, nil) }

    /// Where a part of the board is seen, with the rings and shadows around it.
    private func view(_ part: CGRect, _ camera: Camera) -> CGRect {
        camera.toView(part.insetBy(dx: -Painter.around(camera), dy: -Painter.around(camera)))
    }

    /// What was drawn before, larger or smaller.
    private func scaled(_ camera: Camera, _ sheet: Sheet) -> Picture {
        stage.prepare(camera, sheet)
        if let old = shown.camera, !camera.toView(old.visible).insetBy(dx: 1, dy: 1).contains(CGRect(origin: .zero, size: camera.size)) {
            painter.ground(stage)
            if whole.isUsable { stage.lay(whole, scaledTo: camera) }
        }
        stage.lay(shown, scaledTo: camera)
        return stage
    }

    // MARK: Ahead of time

    private var needsWhole: Bool {
        guard let board, let all = board.plan.bounds, let camera = shown.camera else { return false }
        return !camera.visible.contains(all)
    }

    private var hasQuietWork: Bool { needsWhole && !isWholeCurrent || flock.isWaiting }

    /// A little of what may be needed soon. Only while nothing on the board moves.
    private func quietWork(_ board: BoardView, _ sheet: Sheet) {
        guard next == nil, changed?.isEmpty == true else { return }
        if flock.isWaiting { return flock.prepare(Picture.onWholePixels(board.camera, sheet.screen), sheet, painter, within: slice) }
        guard needsWhole, !isWholeCurrent, let all = board.plan.bounds else { return }
        var camera = board.camera
        camera.viewport = camera.fitting(all)
        // A thing moved a little further out is no reason to draw all of it again.
        if let old = whole.camera, old.size == camera.size, old.visible.contains(all), old.zoom > camera.zoom * 0.7 { camera = old }
        camera = Picture.onWholePixels(camera, sheet.screen)
        wholePainter.begin(board, effectiveAppearance)
        whole.move(to: camera, sheet)
        whole.ask(for: whole.stale.map { view($0, camera) })
        whole.stale = []
        isWholeCurrent = whole.fill(within: slice) { wholePainter.paint($0, camera, sheet, into: $1) }
        whole.isUsable = whole.isUsable || isWholeCurrent
    }

    private func again() {
        guard !isWaiting else { return }
        isWaiting = true
        DispatchQueue.main.async { [weak self] in
            self?.isWaiting = false
            self?.needsDisplay = true
        }
    }

    /// What is only there while the hand is: lines, frames and the thread being drawn. Always on top, and never kept.
    private func drawHelp(_ board: BoardView, _ camera: Camera, _ look: BoardLook, _ screen: CGFloat) {
        // The one that takes what is held comes to the front, or a large picture would hide that it answers.
        if let id = board.answering, let index = board.plan.index(of: id) { painter.drawAnswer(index, camera, board, screen, window?.colorSpace?.cgColorSpace) }
        for id in Set([board.hovered, board.tying?.goal].compactMap(\.self)).subtracting(board.picked) {
            if let frame = board.plan.frame(of: id) { Painter.ring(camera.toView(frame), camera.zoom, look, isPicked: id != board.hovered || board.tying != nil) }
        }
        if let tying = board.tying {
            let thread = NSBezierPath(cgPath: tying.path)
            var place = AffineTransform(translationByX: camera.size.width / 2, byY: camera.size.height / 2)
            place.scale(camera.zoom)
            place.translate(x: -camera.viewport.center.x, y: -camera.viewport.center.y)
            thread.transform(using: place)
            thread.lineWidth = max(2 * camera.zoom, 1.5)
            thread.lineCapStyle = .round
            look.red.setStroke()
            thread.stroke()
        }
        for index in board.plan.threads.indices where board.isSaid(board.plan.threads[index].id) {
            painter.drawAllWords(index, board.plan, camera, look, screen, staysInView: true)
        }
        for (_, place) in board.corners {
            let dot = NSBezierPath(ovalIn: CGRect(x: place.x - 4, y: place.y - 4, width: 8, height: 8))
            look.groundColor.setFill()
            dot.fill()
            dot.lineWidth = 1.5
            look.accent.setStroke()
            dot.stroke()
        }
        if let handle = board.handle {
            let dot = CGRect(x: handle.x - 6, y: handle.y - 6, width: 12, height: 12)
            look.groundColor.setFill()
            NSBezierPath(ovalIn: dot.insetBy(dx: -2, dy: -2)).fill()
            look.red.setFill()
            NSBezierPath(ovalIn: dot).fill()
        }
        for guide in board.guides { draw(guide, camera, look) }
        if let frame = board.framed { drawFrame(camera.toView(frame), look) }
        if board.showsKeyboard { drawKeyboard(look) }
    }

    // MARK: Help

    private func draw(_ guide: Guide, _ camera: Camera, _ look: BoardLook) {
        let past = 10 / camera.zoom, line = NSBezierPath()
        let from = guide.isUpright ? CGPoint(x: guide.position, y: guide.from - past) : CGPoint(x: guide.from - past, y: guide.position)
        let to = guide.isUpright ? CGPoint(x: guide.position, y: guide.to + past) : CGPoint(x: guide.to + past, y: guide.position)
        line.move(to: camera.toView(from))
        line.line(to: camera.toView(to))
        line.lineWidth = 1
        look.accent.setStroke()
        line.stroke()
    }

    private func drawFrame(_ rect: CGRect, _ look: BoardLook) {
        let frame = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 4, yRadius: 4)
        look.accent.withAlphaComponent(0.12).setFill()
        frame.fill()
        look.accent.setStroke()
        frame.stroke()
    }

    private func drawKeyboard(_ look: BoardLook) {
        let edge = NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 6, yRadius: 6)
        edge.lineWidth = 2.5
        look.accent.setStroke()
        edge.stroke()
    }
}
