import AppKit

/// Draws what is in sight, and nothing else. It lies behind the scroll view and is always as large as the view.
///
/// It keeps the picture it drew last. When the view moves, that picture moves with it and only the strip that came into
/// sight is drawn. When something changes, only that part is drawn. So a frame costs about the same however much there is.
final class Canvas: NSView {
    weak var board: BoardView?
    let faces = Faces()
    private let kept = KeptPicture()
    /// What changed since, on the board. Nil is everything.
    private var changed: [CGRect]?

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }

    /// Everything looks different.
    func renew() {
        changed = nil
        needsDisplay = true
    }

    /// Only these parts of the board do.
    func renew(_ parts: [CGRect]) {
        guard !parts.isEmpty else { return }
        changed? += parts
        needsDisplay = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        renew()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        renew()
    }

    override func draw(_ dirty: NSRect) {
        guard let board, let context = NSGraphicsContext.current?.cgContext else { return }
        let look = board.look, camera = board.camera
        guard camera.size.width > 0, camera.size.height > 0 else {
            look.groundColor.setFill()
            return bounds.fill()
        }
        let screen = window?.backingScaleFactor ?? 2, space = window?.colorSpace?.cgColorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        faces.begin(in: effectiveAppearance, isPassing: board.isPassing)
        drawKept(board, camera, screen, space, context)
        drawHelp(board, camera, look, screen)
        faces.keepOnly(Set(board.plan.things(touching: camera.visible.insetBy(dx: -camera.visible.width / 2, dy: -camera.visible.height / 2)).map { board.plan.ids[$0] }))
        // The rest of the sharp pictures, a few at a time.
        if !faces.behind.isEmpty {
            changed? += faces.behind.compactMap(board.plan.frame)
            DispatchQueue.main.async { [weak self] in self?.needsDisplay = true }
        }
    }

    private func drawKept(_ board: BoardView, _ camera: Camera, _ screen: CGFloat, _ space: CGColorSpace, _ context: CGContext) {
        let all = CGRect(origin: .zero, size: camera.size), plan = board.plan
        if board.isPassing, let old = kept.camera, let image = kept.image, changed != nil, (0.6...1.7).contains(camera.zoom / old.zoom) {
            // The size changes from one moment to the next. The picture there is grows with it, and only what it doesn't
            // cover is drawn.
            let there = camera.toView(old.visible)
            let parts = [
                CGRect(x: 0, y: 0, width: all.width, height: there.minY), CGRect(x: 0, y: there.maxY, width: all.width, height: all.maxY - there.maxY),
                CGRect(x: 0, y: there.minY, width: there.minX, height: there.height),
                CGRect(x: there.maxX, y: there.minY, width: all.maxX - there.maxX, height: there.height),
            ].filter { $0.width > 0 && $0.height > 0 }.map { $0.insetBy(dx: -1, dy: -1) }
            for part in parts { paint(part, plan, camera, board, context, screen, space) }
            context.interpolationQuality = .low
            context.drawUpright(image, in: there)
            return
        }
        let camera = kept.onWholePixels(camera, screen)
        var parts = kept.move(to: camera, screen, space) ?? [all]
        if let changed {
            let around = 26 / camera.zoom
            parts += changed.map { camera.toView($0.insetBy(dx: -around, dy: -around)).integral.intersection(all) }.filter { !$0.isEmpty }
        } else {
            parts = [all]
        }
        changed = []
        parts = Self.joined(parts, in: all)
        if !parts.isEmpty, let into = kept.context {
            let before = NSGraphicsContext.current
            NSGraphicsContext.current = NSGraphicsContext(cgContext: into, flipped: true)
            into.saveGState()
            into.scaleBy(x: screen, y: screen)
            for part in parts { paint(part, plan, camera, board, into, screen, space) }
            into.restoreGState()
            NSGraphicsContext.current = before
        }
        guard let image = kept.image else { return }
        context.saveGState()
        context.interpolationQuality = .none
        // There is nothing to see through it.
        context.setBlendMode(.copy)
        context.drawUpright(image, in: CGRect(x: 0, y: 0, width: CGFloat(image.width) / screen, height: CGFloat(image.height) / screen))
        context.restoreGState()
    }

    /// Parts that share most of their room are drawn as one, and too many as everything. Each is drawn by itself, because
    /// cutting out a plain rectangle is far quicker than cutting out several at once.
    static func joined(_ parts: [CGRect], in all: CGRect) -> [CGRect] {
        func size(_ rect: CGRect) -> CGFloat { rect.width * rect.height }
        guard parts.count <= 60 else { return [all] }
        var result: [CGRect] = []
        for part in parts {
            var part = part
            while let index = result.firstIndex(where: { size($0.union(part)) <= (size($0) + size(part)) * 1.1 }) { part = part.union(result.remove(at: index)) }
            result.append(part)
        }
        return result.reduce(0) { $0 + size($1) } > size(all) ? [all] : result
    }

    /// Everything that touches this part of the view, and nothing outside it.
    private func paint(_ part: CGRect, _ plan: Plan, _ camera: Camera, _ board: BoardView, _ context: CGContext, _ screen: CGFloat, _ space: CGColorSpace) {
        let look = board.look, around = 26 / camera.zoom
        context.saveGState()
        context.clip(to: part)
        look.groundColor.setFill()
        context.fill(part)
        if look.ground == .dots { dots(camera, look, part) }
        let near = CGRect(origin: camera.toBoard(part.origin), size: CGSize(width: part.width / camera.zoom, height: part.height / camera.zoom))
            .insetBy(dx: -around, dy: -around)
        drawThreads(plan.threads(touching: near), plan, camera, board, context, screen)
        drawThings(plan.things(touching: near), plan, camera, board, context, screen, space)
        context.restoreGState()
    }

    /// What is only there while the hand is: lines, frames and the thread being drawn. Always on top, and never kept.
    private func drawHelp(_ board: BoardView, _ camera: Camera, _ look: BoardLook, _ screen: CGFloat) {
        for id in Set([board.hovered, board.tying?.goal].compactMap(\.self)).subtracting(board.picked) {
            if let frame = board.plan.frame(of: id) { ring(camera.toView(frame), camera.zoom, look, isPicked: id != board.hovered || board.tying != nil) }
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

    // MARK: Ground

    private func dots(_ camera: Camera, _ look: BoardLook, _ part: CGRect) {
        var gap: CGFloat = 24
        while gap * camera.zoom < 14 { gap *= 2 }
        let size: CGFloat = 2, from = camera.toBoard(CGPoint(x: part.minX - size, y: part.minY - size))
        let to = camera.toBoard(CGPoint(x: part.maxX + size, y: part.maxY + size))
        look.ink.withAlphaComponent(0.28).setFill()
        var rects: [CGRect] = []
        for x in stride(from: (from.x / gap).rounded(.down) * gap, through: to.x, by: gap) {
            for y in stride(from: (from.y / gap).rounded(.down) * gap, through: to.y, by: gap) {
                let place = camera.toView(CGPoint(x: x, y: y))
                rects.append(CGRect(x: place.x - size / 2, y: place.y - size / 2, width: size, height: size))
            }
        }
        NSGraphicsContext.current?.cgContext.fill(rects)
    }

    // MARK: Threads

    private func drawThreads(_ shown: [Int], _ plan: Plan, _ camera: Camera, _ board: BoardView, _ context: CGContext, _ screen: CGFloat) {
        let look = board.look, zoom = camera.zoom
        context.saveGState()
        context.translateBy(x: camera.size.width / 2, y: camera.size.height / 2)
        context.scaleBy(x: zoom, y: zoom)
        context.translateBy(x: -camera.viewport.center.x, y: -camera.viewport.center.y)
        context.setLineJoin(.round)
        for index in shown {
            guard let route = plan.routes[index] else { continue }
            let thread = plan.threads[index], style = thread.style
            // Never thinner than can be seen.
            let width = max(style.width, 0.75 / zoom), color = look.color(style.color)
            if board.picked.contains(thread.id) {
                context.setLineCap(.round)
                context.setLineDash(phase: 0, lengths: [])
                context.setStrokeColor(look.accent.withAlphaComponent(0.45).cgColor)
                context.setLineWidth(width + 8 / zoom)
                context.addPath(route.path)
                context.strokePath()
            }
            context.setStrokeColor(color.cgColor)
            context.setLineWidth(width)
            // Dashes as fine as the eye can't tell apart are only slow.
            if style.isDashed, zoom > 0.3 {
                context.setLineCap(.butt)
                context.setLineDash(phase: 0, lengths: [5, 4])
            } else {
                context.setLineCap(.round)
                context.setLineDash(phase: 0, lengths: [])
            }
            context.addPath(route.path)
            context.strokePath()
            context.setLineDash(phase: 0, lengths: [])
            for (end, place) in [(thread.from, route.points[0]), (thread.to, route.points[route.points.count - 1])] where end.thing == nil {
                // An open ring: this ties into nothing yet.
                let radius = max(style.width * 0.8 + 2.5, 2.5 / zoom), ring = CGRect(x: place.x - radius, y: place.y - radius, width: 2 * radius, height: 2 * radius)
                context.setFillColor(look.groundColor.cgColor)
                context.setLineWidth(max(2, 1 / zoom))
                context.addEllipse(in: ring)
                context.drawPath(using: .fillStroke)
            }
        }
        context.restoreGState()
        if zoom >= 0.62 { for index in shown { drawLabel(index, plan, camera, look, screen) } }
    }

    private func drawLabel(_ index: Int, _ plan: Plan, _ camera: Camera, _ look: BoardLook, _ screen: CGFloat) {
        guard let label = plan.threads[index].label, !label.isEmpty, let route = plan.routes[index] else { return }
        let text = NSAttributedString(string: label, attributes: [
            .font: NSFont.systemFont(ofSize: 11 * camera.zoom, weight: .medium), .foregroundColor: look.ink,
        ])
        let size = text.size(), middle = onPixel(route.middle, camera, screen), edge = 5 * camera.zoom
        let box = CGRect(x: middle.x - size.width / 2 - edge, y: middle.y - size.height / 2 - edge / 4, width: size.width + 2 * edge, height: size.height + edge / 2)
        guard box.intersects(bounds) else { return }
        look.groundColor.setFill()
        NSBezierPath(roundedRect: box, xRadius: box.height / 2, yRadius: box.height / 2).fill()
        text.draw(at: CGPoint(x: middle.x - size.width / 2, y: middle.y - size.height / 2))
    }

    /// The nearest whole point of the screen, where words are sharp. Counted from the middle of the board, so it is the same
    /// one wherever the view is.
    private func onPixel(_ place: CGPoint, _ camera: Camera, _ screen: CGFloat) -> CGPoint {
        let still = camera.toView(CGPoint.zero)
        func whole(_ place: CGFloat, _ still: CGFloat) -> CGFloat { ((place * camera.zoom * screen).rounded() + (still * screen).rounded()) / screen }
        return CGPoint(x: whole(place.x, still.x), y: whole(place.y, still.y))
    }

    // MARK: Things

    private func drawThings(
        _ shown: [Int], _ plan: Plan, _ camera: Camera, _ board: BoardView, _ context: CGContext, _ screen: CGFloat, _ space: CGColorSpace
    ) {
        let look = board.look, held = board.held, isPassing = board.isPassing
        let drawing = FaceDrawing(look: look, appearance: effectiveAppearance, icons: faces.icons)
        // Lifted off the board. Among many, or from far away, nobody sees it, and it takes long to draw.
        let isLifted = held.count <= 12 && camera.zoom > 0.3
        func draw(_ index: Int, isHeld: Bool) {
            let thing = board.contents.things[index]
            var rect = camera.toView(plan.frames[index])
            if !isPassing { rect.origin = onPixel(plan.frames[index].origin, camera, screen) }
            let shown = rect.size
            if thing.id != board.workedOn {
                context.saveGState()
                if board.settling.fresh.contains(thing.id) { context.setAlpha(board.settling.strength) }
                if isHeld, isLifted {
                    context.setShadow(offset: CGSize(width: 0, height: -5 * screen), blur: 14 * screen, color: NSColor.black.withAlphaComponent(0.28).cgColor)
                }
                let detail = Detail(zoom: camera.zoom, shown: shown)
                if let image = faces.image(of: thing, detail, zoom: camera.zoom, screen: screen, isPassing: isPassing, space: space, drawing) {
                    let sharp = CGSize(width: CGFloat(image.width) / screen, height: CGFloat(image.height) / screen)
                    let isSharp = !isPassing && abs(sharp.width - shown.width) * screen <= 1 && abs(sharp.height - shown.height) * screen <= 1
                    if isSharp { rect.size = sharp }
                    context.interpolationQuality = isSharp ? .none : .low
                    context.drawUpright(image, in: rect)
                }
                context.restoreGState()
            }
            if board.picked.contains(thing.id) { ring(CGRect(origin: rect.origin, size: shown), camera.zoom, look, isPicked: true) }
        }
        for index in shown where !held.contains(plan.ids[index]) { draw(index, isHeld: false) }
        // What the hand holds is above the rest.
        for index in shown where held.contains(plan.ids[index]) { draw(index, isHeld: true) }
    }

    private func ring(_ rect: CGRect, _ zoom: CGFloat, _ look: BoardLook, isPicked: Bool) {
        let gap = isPicked ? look.ringGap + look.ring / 2 : 0
        let corner = min(look.corner * zoom, rect.height / 3, rect.width / 3) + gap
        let ring = NSBezierPath(roundedRect: rect.insetBy(dx: -gap, dy: -gap), xRadius: corner, yRadius: corner)
        ring.lineWidth = isPicked ? look.ring : 1
        (isPicked ? look.accent : look.ink.withAlphaComponent(0.6)).setStroke()
        ring.stroke()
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

/// Memory that lives as long as anything shows it.
private final class Pixels {
    let start: UnsafeMutableRawPointer
    let count: Int

    init(count: Int) {
        self.count = count
        start = .allocate(byteCount: count, alignment: 64)
        memset(start, 0, count)
    }

    deinit { start.deallocate() }
}

/// The picture of the board as it was drawn last, in the pixels of the screen.
@MainActor
private final class KeptPicture {
    private(set) var context: CGContext?
    private(set) var camera: Camera?
    private var pixels: Pixels?
    private var screen: CGFloat = 0
    private var space: CGColorSpace?

    /// Shows the pixels themselves and not a copy, which would cost more than everything else in a frame. So it is only
    /// good until something is drawn again.
    var image: CGImage? {
        guard let context, let pixels, let space else { return nil }
        let owner = Unmanaged.passRetained(pixels)
        guard let provider = CGDataProvider(dataInfo: owner.toOpaque(), data: pixels.start, size: pixels.count, releaseData: { owner, _, _ in
            owner.map { Unmanaged<Pixels>.fromOpaque($0).release() }
        }) else {
            owner.release()
            return nil
        }
        return CGImage(
            width: context.width, height: context.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: context.bytesPerRow, space: space,
            bitmapInfo: context.bitmapInfo, provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
        )
    }

    /// Where the top left corner is, counted in pixels from the middle of the board.
    private func corner(_ camera: Camera, _ screen: CGFloat) -> (x: CGFloat, y: CGFloat) {
        ((camera.viewport.center.x * camera.zoom - camera.size.width / 2) * screen, (camera.viewport.center.y * camera.zoom - camera.size.height / 2) * screen)
    }

    /// The same view, not more than half a pixel away, so a picture can move without being drawn again.
    func onWholePixels(_ camera: Camera, _ screen: CGFloat) -> Camera {
        var camera = camera
        let corner = corner(camera, screen)
        camera.viewport.center.x = (corner.x.rounded() / screen + camera.size.width / 2) / camera.zoom
        camera.viewport.center.y = (corner.y.rounded() / screen + camera.size.height / 2) / camera.zoom
        return camera
    }

    /// Moves what is there to where it is seen now.
    /// - Returns: the parts of the view that are still empty, or nil when all of it is.
    func move(to new: Camera, _ screen: CGFloat, _ space: CGColorSpace) -> [CGRect]? {
        let width = Int((new.size.width * screen).rounded(.up)), height = Int((new.size.height * screen).rounded(.up))
        let old = camera, isSame = context?.width == width && context?.height == height && self.screen == screen && self.space == space
        (camera, self.screen, self.space) = (new, screen, space)
        guard isSame, let context, let pixels, let old, old.size == new.size, old.zoom == new.zoom else {
            if !isSame {
                let row = (width * 4 + 63) / 64 * 64, new = Pixels(count: row * height)
                pixels = new
                context = CGContext.forScreen(width, height, space, new.start, row)
            }
            return nil
        }
        let from = corner(old, screen), to = corner(new, screen)
        let wayX = (to.x - from.x).rounded(), wayY = (to.y - from.y).rounded()
        guard abs(wayX) < CGFloat(width), abs(wayY) < CGFloat(height) else { return nil }
        let x = Int(wayX), y = Int(wayY)
        guard x != 0 || y != 0 else { return [] }
        let bytes = pixels.start, row = context.bytesPerRow, length = (width - abs(x)) * 4
        // From the end that is written over first.
        for step in 0..<(height - abs(y)) {
            let target = y >= 0 ? step : height - 1 - step
            memmove(bytes + target * row + max(-x, 0) * 4, bytes + (target + y) * row + max(x, 0) * 4, length)
        }
        let size = CGSize(width: CGFloat(width) / screen, height: CGFloat(height) / screen), across = CGFloat(abs(x)) / screen, down = CGFloat(abs(y)) / screen
        var empty: [CGRect] = []
        if x != 0 { empty.append(CGRect(x: x > 0 ? size.width - across : 0, y: 0, width: across, height: size.height)) }
        if y != 0 { empty.append(CGRect(x: x < 0 ? across : 0, y: y > 0 ? size.height - down : 0, width: size.width - across, height: down)) }
        return empty
    }
}
