import AppKit

/// Draws a part of the board as it is at this moment.
@MainActor
final class Painter {
    /// What belongs in the picture. Everything, unless several pictures are laid on top of each other.
    enum Layer {
        case everything
        case groundWithout(Set<BoardID>)
        case threadsWithin(Set<BoardID>)
        case thingsWithout(Set<BoardID>)
        case things(Set<BoardID>)
    }

    let faces = Faces()
    private weak var board: BoardView?
    private var appearance = NSAppearance.currentDrawing()

    func begin(_ board: BoardView, _ appearance: NSAppearance) {
        (self.board, self.appearance) = (board, appearance)
        faces.begin(in: appearance)
    }

    /// How far a ring or a shadow reaches past its thing, on the board.
    static func around(_ camera: Camera) -> CGFloat { 26 / camera.zoom }

    /// Everything that touches this part of the view, and nothing outside it.
    func paint(_ part: CGRect, _ camera: Camera, _ sheet: Sheet, into context: CGContext, _ layer: Layer = .everything) {
        guard let board else { return }
        let plan = board.plan, around = Self.around(camera)
        context.saveGState()
        context.clip(to: part)
        let near = CGRect(origin: camera.toBoard(part.origin), size: CGSize(width: part.width / camera.zoom, height: part.height / camera.zoom))
            .insetBy(dx: -around, dy: -around)
        func ground() {
            board.look.groundColor.setFill()
            context.fill(part)
        }
        /// - Parameter lets: the things a thread makes room for. Not those that are somewhere else when the picture is used.
        func threads(_ belongs: (BoardThread) -> Bool = { _ in true }, lets: (BoardID) -> Bool = { _ in true }, saysAll: Bool = false) {
            drawThreads(plan.threads(drawnIn: near, zoom: camera.zoom).filter { belongs(plan.threads[$0]) }, lets: lets, saysAll: saysAll, plan, camera, board, context, sheet.screen)
        }
        /// All the words of a picked thread, in front of everything.
        func labels(_ belongs: (BoardThread) -> Bool = { _ in true }) {
            guard !board.picked.isEmpty else { return }
            for index in plan.threads(drawnIn: near, zoom: camera.zoom) where board.picked.contains(plan.threads[index].id) && belongs(plan.threads[index]) {
                if camera.zoom >= board.readable || plan.threads[index].keepsWords { drawAllWords(index, plan, camera, board.look, sheet.screen) }
            }
        }
        func things(_ belongs: (BoardID) -> Bool = { _ in true }) {
            drawThings(plan.things(touching: near).filter { belongs(plan.ids[$0]) }, plan, camera, board, context, sheet)
        }
        switch layer {
        case .everything:
            ground()
            threads()
            things()
            labels()
        case .groundWithout(let ids):
            ground()
            threads({ !$0.isTied(to: ids) }, lets: { !ids.contains($0) })
        case .threadsWithin(let ids):
            context.clear(part)
            threads({ $0.isTied(to: ids) && !$0.isCrossing(ids) }, lets: { ids.contains($0) }, saysAll: true)
        case .thingsWithout(let ids):
            context.clear(part)
            things { !ids.contains($0) }
            labels { !$0.isTied(to: ids) }
        case .things(let ids):
            context.clear(part)
            things { ids.contains($0) }
        }
        context.restoreGState()
    }

    /// Only the threads that change while these things move.
    func crossing(_ ids: Set<BoardID>, _ camera: Camera, _ sheet: Sheet, into picture: Picture) {
        guard let board, let context = picture.context else { return }
        let around = Self.around(camera), plan = board.plan
        let shown = plan.threads(touching: camera.visible.insetBy(dx: -around, dy: -around)).filter { plan.threads[$0].isCrossing(ids) }
        guard !shown.isEmpty else { return }
        let before = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        context.saveGState()
        context.scaleBy(x: sheet.screen, y: sheet.screen)
        drawThreads(shown, lets: { _ in true }, saysAll: true, plan, camera, board, context, sheet.screen)
        context.restoreGState()
        NSGraphicsContext.current = before
    }

    /// Nothing but the ground.
    func ground(_ picture: Picture) {
        guard let board, let context = picture.context else { return }
        context.setFillColor(board.look.groundColor.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
    }

    // MARK: Threads

    /// - Parameter saysAll: also the words of picked threads, which otherwise come in front of the things.
    func drawThreads(
        _ shown: [Int], lets: (BoardID) -> Bool, saysAll: Bool, _ plan: Plan, _ camera: Camera, _ board: BoardView, _ context: CGContext, _ screen: CGFloat
    ) {
        guard !shown.isEmpty else { return }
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
            // From far away the gap can't be seen.
            let passed = zoom > Plan.fine ? plan.passed(byThread: index).filter { lets(plan.ids[$0]) } : []
            // Dashes as fine as the eye can't tell apart are only slow.
            let dash: [CGFloat] = style.isDashed && zoom > Plan.fine ? [5, 4] : []
            // A thread that only passes a card stops a little before it and goes on after it. So it is seen to be tied to
            // nothing there. As a break in the line it costs next to nothing, unlike cutting the cards out.
            let bent = plan.looped(index, zoom: zoom), path = bent?.path ?? route.path
            let gaps = passed.isEmpty ? [] : route.stretches(in: passed.map { plan.frames[$0].insetBy(dx: -look.threadGap, dy: -look.threadGap) }, of: bent?.path)
            // No thread goes back and forth more than this, also with a loop that is pulled out from between two cards.
            let length = 3 * (route.bounds.width + route.bounds.height) + (bent == nil ? 0 : 1_000), breaks = Dashes(leaving: gaps, dash: [], length: length)
            if board.picked.contains(thread.id) {
                context.setLineCap(.round)
                context.setLineDash(phase: 0, lengths: breaks.lengths)
                context.setStrokeColor(look.accent.withAlphaComponent(0.45).cgColor)
                context.setLineWidth(width + 8 / zoom)
                context.addPath(path)
                context.strokePath()
            }
            context.setStrokeColor(color.cgColor)
            context.setLineWidth(width)
            context.setLineCap(dash.isEmpty ? .round : .butt)
            context.setLineDash(phase: 0, lengths: dash.isEmpty ? breaks.lengths : Dashes(leaving: gaps, dash: dash, length: length).lengths)
            context.addPath(path)
            context.strokePath()
            context.setLineDash(phase: 0, lengths: [])
            if let over = bent?.over, dash.isEmpty {
                // One strand lies on the other: beside it the lower one stops for a hair.
                context.setLineCap(.butt)
                for (color, width) in [(look.groundColor, width + max(2, 1.8 / zoom)), (color, width)] {
                    context.setStrokeColor(color.cgColor)
                    context.setLineWidth(width)
                    context.addPath(over)
                    context.strokePath()
                }
            }
            if thread.endsInBar {
                let end = route.points[route.points.count - 1], before = route.points[route.points.count - 2], far = max(hypot(end.x - before.x, end.y - before.y), 0.01)
                let across = CGVector(dx: (before.y - end.y) / far, dy: (end.x - before.x) / far), half = width / 2 + 4.5
                context.setLineWidth(max(width * 0.65, 1.5))
                context.strokeLineSegments(between: [CGPoint(x: end.x - across.dx * half, y: end.y - across.dy * half), CGPoint(x: end.x + across.dx * half, y: end.y + across.dy * half)])
            }
            for (end, place) in [(thread.from, route.points[0]), (thread.to, route.points[route.points.count - 1])] where end.thing == nil && thread.way.isEmpty {
                // An open ring: this ties into nothing yet.
                let radius = max(style.width * 0.8 + 2.5, 2.5 / zoom), ring = CGRect(x: place.x - radius, y: place.y - radius, width: 2 * radius, height: 2 * radius)
                context.setFillColor(look.groundColor.cgColor)
                context.setLineWidth(max(2, 1 / zoom))
                context.addEllipse(in: ring)
                context.drawPath(using: .fillStroke)
            }
        }
        context.restoreGState()
        for index in shown where zoom >= board.readable || plan.threads[index].keepsWords {
            if !board.picked.contains(plan.threads[index].id) {
                drawLabel(index, plan, camera, look, screen)
            } else if saysAll {
                drawAllWords(index, plan, camera, look, screen)
            }
        }
    }

    /// The words of a thread as far as there is room for them. Where there is too little, a loop in the thread says that
    /// something is written there.
    private func drawLabel(_ index: Int, _ plan: Plan, _ camera: Camera, _ look: BoardLook, _ screen: CGFloat) {
        if plan.threads[index].keepsWords { return drawWholeWords(index, plan, camera, look, screen, isPicked: false) }
        guard let words = plan.words(index, zoom: camera.zoom) else { return }
        drawWords(index, plan, camera, look, screen, at: camera.toView(words.middle), width: words.width * camera.zoom, strength: words.strength)
    }

    /// All the words of a thread, in front of everything and always large enough to read.
    /// - Parameter staysInView: for as long as the author looks at them, and never past the edge of the view.
    func drawAllWords(_ index: Int, _ plan: Plan, _ camera: Camera, _ look: BoardLook, _ screen: CGFloat, staysInView: Bool = false) {
        if plan.threads[index].keepsWords { return drawWholeWords(index, plan, camera, look, screen, isPicked: true) }
        guard let route = plan.routes[index] else { return }
        var place = camera.toView(route.middle)
        // Beside the loop, which stays to be seen.
        if let loop = plan.loop(index, zoom: camera.zoom)?.loop {
            let around = camera.toView(loop.bounds(Loop.radius(zoom: camera.zoom, textSize: plan.textSize))), room = 13 * max(camera.zoom, plan.textSize)
            place = CGPoint(x: around.midX, y: staysInView && around.minY < 2 * room ? around.maxY + room : around.minY - room)
        }
        drawWords(index, plan, camera, look, screen, at: place, width: nil, staysInView: staysInView)
    }

    /// Words that are never cut off, where they found room.
    private func drawWholeWords(_ index: Int, _ plan: Plan, _ camera: Camera, _ look: BoardLook, _ screen: CGFloat, isPicked: Bool) {
        guard let words = plan.wholeWords(index, zoom: camera.zoom) else { return }
        drawWords(index, plan, camera, look, screen, at: camera.toView(words.middle), width: isPicked ? nil : .infinity, scale: words.scale)
    }

    /// - Parameters:
    ///   - place: their middle, in the view.
    ///   - width: what there is room for. Nil for all of them, in front of the things.
    ///   - scale: how large they are, if not as large as the board makes them.
    private func drawWords(
        _ index: Int, _ plan: Plan, _ camera: Camera, _ look: BoardLook, _ screen: CGFloat, at place: CGPoint, width: CGFloat?, scale: CGFloat? = nil, strength: CGFloat = 1,
        staysInView: Bool = false
    ) {
        guard let label = plan.threads[index].label, !label.isEmpty, let context = NSGraphicsContext.current?.cgContext else { return }
        let zoom = scale ?? (width == nil ? max(camera.zoom, plan.textSize) : camera.zoom), style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        let text = NSAttributedString(string: label, attributes: [.font: Self.wordsFont(zoom), .foregroundColor: look.ink, .paragraphStyle: style])
        var size = text.size(), middle = onPixel(camera.toBoard(place), camera, screen)
        let edge = 5 * zoom, whole = size.width
        if let width, width < whole - 1 { size.width = width }
        if staysInView {
            size.width = min(size.width, max(camera.size.width - 2 * edge - 16, 40))
            let half = size.width / 2 + edge + 8
            middle.x = min(max(middle.x, half), max(camera.size.width - half, half))
        }
        let box = CGRect(x: middle.x - size.width / 2 - edge, y: middle.y - size.height / 2 - edge / 4, width: size.width + 2 * edge, height: size.height + edge / 2)
        guard box.intersects(CGRect(origin: .zero, size: camera.size)) else { return }
        context.saveGState()
        context.setAlpha(strength)
        look.groundColor.setFill()
        let plate = NSBezierPath(roundedRect: box, xRadius: box.height / 2, yRadius: box.height / 2)
        plate.fill()
        if width == nil {
            // On a card of the same colour they would have no edge.
            look.ink.withAlphaComponent(0.35).setStroke()
            plate.stroke()
        }
        // A hair more than they need, or the last letter could go for an ellipsis.
        let room = CGRect(x: middle.x - size.width / 2, y: middle.y - size.height / 2, width: size.width + (size.width < whole ? 0 : 1), height: size.height)
        text.draw(with: room, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        context.restoreGState()
    }

    static func wordsFont(_ zoom: CGFloat) -> NSFont { .systemFont(ofSize: 11 * zoom, weight: .medium) }

    /// The nearest whole point of the screen, where words are sharp. Counted from the middle of the board, so it is the same
    /// one wherever the view is.
    func onPixel(_ place: CGPoint, _ camera: Camera, _ screen: CGFloat) -> CGPoint {
        let still = camera.toView(CGPoint.zero)
        func whole(_ place: CGFloat, _ still: CGFloat) -> CGFloat { ((place * camera.zoom * screen).rounded() + (still * screen).rounded()) / screen }
        return CGPoint(x: whole(place.x, still.x), y: whole(place.y, still.y))
    }

    // MARK: Things

    func drawThings(_ shown: [Int], _ plan: Plan, _ camera: Camera, _ board: BoardView, _ context: CGContext, _ sheet: Sheet) {
        let look = board.look, held = board.held, screen = sheet.screen
        let drawing = FaceDrawing(look: look, appearance: appearance, icons: faces.icons, textSize: board.textSize)
        // Lifted off the board. Among many, or from far away, nobody sees it, and it takes long to draw.
        let isLifted = held.count <= Flock.few && camera.zoom > Plan.fine
        func draw(_ index: Int, isHeld: Bool) {
            var thing = board.contents.things[index]
            // While it is made larger or smaller it is drawn at the size it has at this moment.
            if board.sizing?.id == thing.id { thing.frame = plan.frames[index] }
            let shown = camera.toView(plan.frames[index]).size, place = onPixel(plan.frames[index].origin, camera, screen)
            if thing.id != board.workedOn {
                context.saveGState()
                if board.settling.fresh.contains(thing.id) { context.setAlpha(board.settling.strength) }
                if isHeld, isLifted {
                    context.setShadow(offset: CGSize(width: 0, height: -5 * screen), blur: 14 * screen, color: NSColor.black.withAlphaComponent(0.28).cgColor)
                }
                if let image = faces.image(of: thing, Detail(zoom: camera.zoom, shown: shown, textSize: board.textSize), zoom: camera.zoom, sheet, drawing) {
                    let sharp = CGSize(width: CGFloat(image.width) / screen, height: CGFloat(image.height) / screen)
                    let isSharp = abs(sharp.width - shown.width) * screen <= 1 && abs(sharp.height - shown.height) * screen <= 1
                    context.interpolationQuality = isSharp ? .none : .low
                    context.drawUpright(image, in: CGRect(origin: place, size: isSharp ? sharp : shown))
                }
                context.restoreGState()
            }
            if board.picked.contains(thing.id) { Self.ring(CGRect(origin: place, size: shown), camera.zoom, look, isPicked: true) }
        }
        for index in shown where !held.contains(plan.ids[index]) { draw(index, isHeld: false) }
        // What the hand holds is above the rest.
        for index in shown where held.contains(plan.ids[index]) { draw(index, isHeld: true) }
    }

    /// A thing that takes what is held, in front of everything with a ring around it.
    func drawAnswer(_ index: Int, _ camera: Camera, _ board: BoardView, _ screen: CGFloat, _ space: CGColorSpace?) {
        guard let context = NSGraphicsContext.current?.cgContext, let space = space ?? CGColorSpace(name: CGColorSpace.sRGB) else { return }
        let rect = camera.toView(board.plan.frames[index])
        let drawing = FaceDrawing(look: board.look, appearance: appearance, icons: faces.icons, textSize: board.textSize)
        let detail = Detail(zoom: camera.zoom, shown: rect.size, textSize: board.textSize)
        if let image = faces.image(of: board.contents.things[index], detail, zoom: camera.zoom, Sheet(screen: screen, space: space), drawing) {
            context.drawUpright(image, in: rect)
        }
        Self.ring(rect, camera.zoom, board.look, isPicked: true)
    }

    static func ring(_ rect: CGRect, _ zoom: CGFloat, _ look: BoardLook, isPicked: Bool) {
        let gap = isPicked ? look.ringGap + look.ring / 2 : 0
        let corner = min(look.corner * zoom, rect.height / 3, rect.width / 3) + gap
        let ring = NSBezierPath(roundedRect: rect.insetBy(dx: -gap, dy: -gap), xRadius: corner, yRadius: corner)
        ring.lineWidth = isPicked ? look.ring : 1
        (isPicked ? look.accent : look.ink.withAlphaComponent(0.6)).setStroke()
        ring.stroke()
    }
}
