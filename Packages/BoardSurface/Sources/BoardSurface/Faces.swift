import AppKit

/// How much of a thing can be made out at its size on the screen.
enum Detail: Hashable {
    /// Everything on it.
    case full
    /// Its icon and its name, larger than they would be.
    case name
    /// Its colour and its icon.
    case sign

    /// - Parameter shown: its size in the view.
    init(zoom: CGFloat, shown: CGSize, textSize: CGFloat = 1) {
        self = zoom >= 0.62 * textSize ? .full : shown.height >= 18 * textSize && shown.width >= 56 * textSize ? .name : .sign
    }
}

/// Draws one thing at its own size, with its top left corner at zero, into the current graphics context.
@MainActor
struct FaceDrawing {
    let look: BoardLook
    let appearance: NSAppearance
    let icons: Icons
    var textSize: CGFloat = 1

    func draw(_ face: BoardThing.Face, size: CGSize, _ detail: Detail, zoom: CGFloat) {
        let rect = CGRect(origin: .zero, size: size)
        switch face {
        case .drawing(let drawing) where detail != .sign || drawing.isAlwaysDrawn:
            NSGraphicsContext.saveGraphicsState()
            // Words on the ground have no paper, and so no corners that could cut them.
            if !drawing.isDecoration { shape(rect).addClip() }
            drawing.draw(rect)
            NSGraphicsContext.restoreGraphicsState()
        case .drawing(let drawing):
            plain(rect, CardColors(drawing.color, in: appearance), drawing.icon)
        case .card(let card):
            let colors = CardColors(card.color, in: appearance)
            if card.isOpenPlace { openPlace(rect, colors, zoom) } else { paper(rect, colors) }
            if card.ended != nil { cross(rect, detail == .sign) }
            switch detail {
            case .full: words(card, rect, colors)
            case .name: name(card, rect, colors, zoom)
            case .sign: icon(card.icon, in: rect, ink(card, colors), size: min(size.height * 0.6, size.width * 0.6))
            }
            if let mark = card.mark {
                look.color(mark).setFill()
                NSBezierPath(roundedRect: CGRect(x: rect.maxX - 13, y: rect.minY + rect.height * 0.25, width: 5, height: rect.height * 0.5), xRadius: 2.5, yRadius: 2.5).fill()
            }
        }
    }

    private func shape(_ rect: CGRect) -> NSBezierPath {
        let radius = min(look.corner, rect.height / 3, rect.width / 3)
        return NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    }

    private func paper(_ rect: CGRect, _ colors: CardColors) {
        colors.face.setFill()
        shape(rect).fill()
        colors.edge.setStroke()
        shape(rect.insetBy(dx: 0.5, dy: 0.5)).stroke()
    }

    private func plain(_ rect: CGRect, _ colors: CardColors, _ name: String) {
        paper(rect, colors)
        icon(name, in: rect, colors.ink, size: min(rect.height, rect.width) * 0.6)
    }

    private func openPlace(_ rect: CGRect, _ colors: CardColors, _ zoom: CGFloat) {
        let width = max(1.5, 1 / zoom), edge = shape(rect.insetBy(dx: width / 2, dy: width / 2))
        look.groundColor.setFill()
        edge.fill()
        edge.lineWidth = width
        edge.setLineDash([5 * width / 1.5, 4 * width / 1.5], count: 2, phase: 0)
        look.ink.setStroke()
        edge.stroke()
    }

    /// Through the box from corner to corner, below the words so they can be read.
    private func cross(_ rect: CGRect, _ isStrong: Bool) {
        let box = rect.insetBy(dx: 8, dy: 8), cross = NSBezierPath()
        for (from, to) in [(box.minX, box.maxX), (box.maxX, box.minX)] {
            cross.move(to: CGPoint(x: from, y: box.minY))
            cross.line(to: CGPoint(x: to, y: box.maxY))
        }
        cross.lineWidth = 2.5
        cross.lineCapStyle = .round
        // One shape, so it isn't darker where the lines meet.
        look.red.withAlphaComponent(isStrong ? 1 : 0.62).setStroke()
        cross.stroke()
    }

    private func ink(_ card: BoardCard, _ colors: CardColors) -> NSColor { card.isOpenPlace ? look.ink : colors.ink }

    private func words(_ card: BoardCard, _ rect: CGRect, _ colors: CardColors) {
        let ink = ink(card, colors), quiet = card.isOpenPlace ? look.ink : card.ended == nil ? colors.quiet : colors.ink
        let lines = CardLines(card, in: rect.size), inside = CGRect(x: rect.minX + CardLines.edge, y: rect.minY, width: rect.width - 2 * CardLines.edge - (card.mark == nil ? 0 : CardLines.mark), height: rect.height)
        var top = lines.top
        if lines.showsKind {
            icon(card.icon, in: CGRect(x: inside.minX, y: top, width: 14, height: 14), quiet, size: 11)
            line(card.kind, .systemFont(ofSize: 11, weight: .medium), quiet, CGRect(x: inside.minX + 18, y: top, width: inside.width - 18, height: 14))
            top += 16
        }
        line(card.name, CardLines.nameFont, ink, CGRect(x: inside.minX, y: top, width: inside.width, height: lines.name), wraps: lines.name > 18)
        top += lines.name + 2
        if let below = lines.below { line(below, .systemFont(ofSize: 11), quiet, CGRect(x: inside.minX, y: top, width: inside.width, height: 14)) }
    }

    private func name(_ card: BoardCard, _ rect: CGRect, _ colors: CardColors, _ zoom: CGFloat) {
        let ink = ink(card, colors), size = min(11 * textSize / zoom, rect.height * 0.5), edge = min(12, rect.height * 0.16)
        let sign = size * 1.15, middle = rect.midY
        if card.showsKind { icon(card.icon, in: CGRect(x: rect.minX + edge, y: middle - sign / 2, width: sign, height: sign), ink, size: sign * 0.9) }
        let start = rect.minX + edge + (card.showsKind ? sign * 1.3 : 0), font = NSFont.systemFont(ofSize: size, weight: .semibold), room = rect.maxX - edge - start - (card.mark == nil ? 0 : CardLines.mark)
        var name = card.name
        // A first name says more than a name cut off.
        if let short = card.shortName, NSAttributedString(string: name, attributes: [.font: font]).size().width > room { name = short }
        line(name, font, ink, CGRect(x: start, y: middle - size * 0.65, width: room, height: size * 1.3))
    }

    private func line(_ words: String, _ font: NSFont, _ color: NSColor, _ rect: CGRect, wraps: Bool = false) {
        guard !words.isEmpty, rect.width > 4 else { return }
        let style = NSMutableParagraphStyle()
        // Wrapped words are cut off with dots at the end of the last line all the same.
        style.lineBreakMode = wraps ? .byWordWrapping : .byTruncatingTail
        let text = NSAttributedString(string: words, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
        text.draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    private func icon(_ name: String, in rect: CGRect, _ color: NSColor, size: CGFloat) {
        guard let image = icons.image(name, size: size, color) else { return }
        // Symbols are of many widths. Each gets the same height and stands in the middle.
        let scale = min(rect.width / image.size.width, rect.height / image.size.height, 1)
        let drawn = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        image.draw(
            in: CGRect(x: rect.midX - drawn.width / 2, y: rect.midY - drawn.height / 2, width: drawn.width, height: drawn.height),
            from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil
        )
    }
}

/// What of a card there is room for. The name always, over two lines when it is long, then the kind, then the line below.
struct CardLines: Equatable {
    static let edge: CGFloat = 12, mark: CGFloat = 8
    @MainActor static let nameFont = NSFont.systemFont(ofSize: 14, weight: .semibold)

    var showsKind = false
    /// The height of the name.
    var name: CGFloat = 18
    var below: String?
    var top: CGFloat = 0

    @MainActor init(_ card: BoardCard, in size: CGSize) {
        let room = size.height - 6, last = card.ended ?? card.detail
        var height = name
        if card.showsKind, height + 16 <= room { showsKind = true; height += 16 }
        if !last.isEmpty, height + 16 <= room { below = last; height += 16 }
        let width = NSAttributedString(string: card.name, attributes: [.font: Self.nameFont]).size().width
        if width > size.width - 2 * Self.edge - (card.mark == nil ? 0 : Self.mark), height + 17 <= room { name += 17; height += 17 }
        top = (size.height - height) / 2
    }
}

/// The icons in the sizes and colours they are used in. Finding one takes longer than all the rest of a card.
@MainActor
final class Icons {
    private struct Key: Hashable { var name: String, size: CGFloat, color: NSColor }
    private var kept: [Key: NSImage] = [:]

    func image(_ name: String, size: CGFloat, _ color: NSColor) -> NSImage? {
        let key = Key(name: name, size: size, color: color)
        if let image = kept[key] { return image }
        let shape = NSImage.SymbolConfiguration(pointSize: size, weight: .semibold).applying(.init(paletteColors: [color]))
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil) ?? NSImage(systemSymbolName: "square", accessibilityDescription: nil)
        guard let image = image?.withSymbolConfiguration(shape) else { return nil }
        // Every step of the zoom has a size of its own.
        if kept.count > 200 { forget() }
        kept[key] = image
        return image
    }

    func forget() { kept = [:] }
}

extension BoardThing.Face {
    fileprivate var isAlwaysDrawn: Bool { if case .drawing(let drawing) = self { drawing.isAlwaysDrawn } else { false } }
}

/// What things look like, drawn once and used again while they move or the view does.
@MainActor
final class Faces {
    private struct Looks: Equatable {
        var detail: Detail
        var scale: CGFloat
        var size: CGSize
        var face: Face
    }

    private enum Face: Equatable {
        case card(BoardCard)
        case drawing(AnyHashable)

        init(_ face: BoardThing.Face) {
            switch face {
            case .card(let card): self = .card(card)
            case .drawing(let drawing): self = .drawing(drawing.version)
            }
        }
    }

    /// From far away all cards of a kind look the same, and share one picture.
    private struct Sign: Hashable {
        var icon: String, color: NSColor, isEnded: Bool, isOpenPlace: Bool, size: CGSize, scale: CGFloat, mark: BoardThread.Style.Color?

        init(_ face: BoardThing.Face, _ size: CGSize, _ scale: CGFloat) {
            (self.size, self.scale) = (size, scale)
            if case .card(let card) = face { mark = card.mark }
            switch face {
            case .card(let card): (icon, color, isEnded, isOpenPlace) = (card.icon, card.color, card.ended != nil, card.isOpenPlace)
            case .drawing(let drawing): (icon, color, isEnded, isOpenPlace) = (drawing.icon, drawing.color, false, false)
            }
        }
    }

    let icons = Icons()
    private var kept: [BoardID: (looks: Looks, image: CGImage)] = [:]
    private var signs: [Sign: CGImage] = [:]
    private var appearance: NSAppearance.Name?
    private var asked: Set<BoardID> = []

    func forget() {
        (kept, signs) = ([:], [:])
        icons.forget()
    }

    func begin(in appearance: NSAppearance) {
        if self.appearance != appearance.name { forget() }
        self.appearance = appearance.name
        // As many as fill the view a few times over. What wasn't needed since the last time goes.
        if kept.count > 600 {
            kept = kept.filter { asked.contains($0.key) }
            asked = []
        }
    }

    func image(of thing: BoardThing, _ detail: Detail, zoom: CGFloat, _ sheet: Sheet, _ drawing: FaceDrawing) -> CGImage? {
        let size = thing.frame.standardized.size
        // Nothing on a screen needs more than this, and a large picture seen from close by would take a lot of memory.
        let scale = min(zoom * sheet.screen, 4096 / max(size.width, size.height, 1))
        if detail == .sign, !thing.face.isAlwaysDrawn {
            let sign = Sign(thing.face, size, scale)
            if let image = signs[sign] { return image }
            if signs.count > 200 { signs = [:] }
            let image = picture(of: thing.face, size, scale, detail, zoom, sheet.space, drawing)
            signs[sign] = image
            return image
        }
        asked.insert(thing.id)
        let looks = Looks(detail: detail, scale: scale, size: size, face: Face(thing.face))
        if let old = kept[thing.id], old.looks == looks { return old.image }
        let image = picture(of: thing.face, size, scale, detail, zoom, sheet.space, drawing)
        kept[thing.id] = image.map { (looks, $0) }
        return image
    }

    private func picture(
        of face: BoardThing.Face, _ size: CGSize, _ scale: CGFloat, _ detail: Detail, _ zoom: CGFloat, _ space: CGColorSpace, _ drawing: FaceDrawing
    ) -> CGImage? {
        let width = Int((size.width * scale).rounded(.up)), height = Int((size.height * scale).rounded(.up))
        guard width > 0, height > 0, let context = CGContext.forScreen(width, height, space) else { return nil }
        context.scaleBy(x: CGFloat(width) / size.width, y: CGFloat(height) / size.height)
        let before = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        drawing.draw(face, size: size, detail, zoom: zoom)
        NSGraphicsContext.current = before
        return context.makeImage()
    }
}

extension CGContext {
    /// Memory laid out the way a screen wants it, from the top left.
    /// - Parameter memory: where to draw, for whoever keeps it.
    static func forScreen(_ width: Int, _ height: Int, _ space: CGColorSpace, _ memory: UnsafeMutableRawPointer? = nil, _ row: Int = 0) -> CGContext? {
        let context = CGContext(
            data: memory, width: width, height: height, bitsPerComponent: 8, bytesPerRow: row, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        )
        context?.translateBy(x: 0, y: CGFloat(height))
        context?.scaleBy(x: 1, y: -1)
        return context
    }

    /// An image the right way up where up is down.
    func drawUpright(_ image: CGImage, in rect: CGRect) {
        saveGState()
        translateBy(x: rect.minX, y: rect.maxY)
        scaleBy(x: 1, y: -1)
        draw(image, in: CGRect(origin: .zero, size: rect.size))
        restoreGState()
    }
}
