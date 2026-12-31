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
            drawThreads(plan.threads(touching: near).filter { belongs(plan.threads[$0]) }, lets: lets, saysAll: saysAll, plan, camera, board, context, sheet.screen)
        }
        /// All the words of a picked thread, in front of everything.
        func labels(_ belongs: (BoardThread) -> Bool = { _ in true }) {
            guard !board.picked.isEmpty, camera.zoom >= board.readable else { return }
            for index in plan.threads(touching: near) where board.picked.contains(plan.threads[index].id) && belongs(plan.threads[index]) {
                drawLabel(index, plan, camera, board.look, sheet.screen, isPicked: true)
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
            let passed = zoom > 0.3 ? plan.passed(byThread: index).filter { lets(plan.ids[$0]) } : []
            // Dashes as fine as the eye can't tell apart are only slow.
            let dash: [CGFloat] = style.isDashed && zoom > 0.3 ? [5, 4] : []
            // A thread that only passes a card stops a little before it and goes on after it. So it is seen to be tied to
            // nothing there. As a break in the line it costs next to nothing, unlike cutting the cards out.
            let gaps = passed.isEmpty ? [] : route.stretches(in: passed.map { plan.frames[$0].insetBy(dx: -look.threadGap, dy: -look.threadGap) })
            // No thread goes back and forth more than this.
            let length = 3 * (route.bounds.width + route.bounds.height), breaks = Dashes(leaving: gaps, dash: [], length: length)
            if board.picked.contains(thread.id) {
                context.setLineCap(.round)
                context.setLineDash(phase: 0, lengths: breaks.lengths)
                context.setStrokeColor(look.accent.withAlphaComponent(0.45).cgColor)
                context.setLineWidth(width + 8 / zoom)
                context.addPath(route.path)
                context.strokePath()
            }
            context.setStrokeColor(color.cgColor)
            context.setLineWidth(width)
            context.setLineCap(dash.isEmpty ? .round : .butt)
            context.setLineDash(phase: 0, lengths: dash.isEmpty ? breaks.lengths : Dashes(leaving: gaps, dash: dash, length: length).lengths)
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
        guard zoom >= board.readable else { return }
        for index in shown {
            let isPicked = board.picked.contains(plan.threads[index].id)
            if saysAll || !isPicked { drawLabel(index, plan, camera, look, screen, isPicked: isPicked) }
        }
    }

    /// A picked thread says all its words. The others say as much as there is room for between the things.
    func drawLabel(_ index: Int, _ plan: Plan, _ camera: Camera, _ look: BoardLook, _ screen: CGFloat, isPicked: Bool) {
        guard let label = plan.threads[index].label, !label.isEmpty, let route = plan.routes[index] else { return }
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        let text = NSAttributedString(string: label, attributes: [
            .font: NSFont.systemFont(ofSize: 11 * camera.zoom, weight: .medium), .foregroundColor: look.ink, .paragraphStyle: style,
        ])
        var size = text.size(), center = route.middle
        let edge = 5 * camera.zoom, whole = size.width
        if !isPicked {
            guard let place = plan.placeOfLabel(index, width: whole / camera.zoom) else { return }
            center.x = place.middle
            size.width = min(whole, place.width * camera.zoom)
        }
        let middle = onPixel(center, camera, screen)
        let box = CGRect(x: middle.x - size.width / 2 - edge, y: middle.y - size.height / 2 - edge / 4, width: size.width + 2 * edge, height: size.height + edge / 2)
        guard box.intersects(CGRect(origin: .zero, size: camera.size)) else { return }
        look.groundColor.setFill()
        NSBezierPath(roundedRect: box, xRadius: box.height / 2, yRadius: box.height / 2).fill()
        // A hair more than they need, or the last letter could go for an ellipsis.
        let room = CGRect(x: middle.x - size.width / 2, y: middle.y - size.height / 2, width: size.width + (size.width < whole ? 0 : 1), height: size.height)
        text.draw(with: room, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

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
        let isLifted = held.count <= Flock.few && camera.zoom > 0.3
        func draw(_ index: Int, isHeld: Bool) {
            let thing = board.contents.things[index]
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
