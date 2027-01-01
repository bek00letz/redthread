import AppKit
import BoardSurface
import ProjectEditor
import ProjectModel

/// What the board of storylines is drawn with. Every colour is there once for light, dark and more contrast.
@MainActor
enum StorylinesDrawing {
    private static let look = BoardLook(), ground = BoardLook().groundColor, ink = BoardLook().ink
    private static let page = NSColor(name: "StorylinesPage") { $0.isDark ? NSColor(hex: 0x2D2C35) : NSColor(hex: 0xEFEDF5) }
    private static let length = NSColor(name: "StorylinesLength") { look in
        look.isHighContrast ? look.isDark ? NSColor(hex: 0xC9C5D6) : NSColor(hex: 0x4A4658) : look.isDark ? NSColor(hex: 0x716D80) : NSColor(hex: 0xB3AEC4)
    }
    private static let bar = NSColor(name: "StorylinesBar") { look in
        look.isHighContrast ? look.isDark ? NSColor(hex: 0xC9C5D6) : NSColor(hex: 0x4A4658) : look.isDark ? NSColor(hex: 0x8B8798) : NSColor(hex: 0x8F8B9C)
    }

    // MARK: The colours of the labels

    enum Use: Hashable { case line, words, quiet }
    private struct Key: Hashable { let color: KindColor, use: Use }
    private static var colors: [Key: NSColor] = [:]

    /// A label's colour as a line, as words, and as seen from further off.
    static func color(_ color: KindColor, _ use: Use = .line) -> NSColor {
        let key = Key(color: color, use: use)
        if let known = colors[key] { return known }
        let made = use == .quiet ? LineColors.faded(self.color(color), "Quiet\(color)", on: ground) : mark(color, on: ground, isWords: use == .words)
        colors[key] = made
        return made
    }

    // AppKit may ask for a colour on any thread, so what answers belongs to none.
    private nonisolated static func mark(_ color: KindColor, on ground: NSColor, isWords: Bool) -> NSColor {
        NSColor(name: nil) { @Sendable look in
            var result = color.chosen
            look.performAsCurrentDrawingAppearance {
                result = color.mark(on: ground.usingColorSpace(.sRGB) ?? .white, isHighContrast: isWords || look.isHighContrast)
            }
            return result
        }
    }

    // MARK: Words

    enum Words { case title, scene, quiet, name, action }

    static func font(_ kind: Words) -> NSFont {
        switch kind {
        case .title: .systemFont(ofSize: 12, weight: .semibold)
        case .scene: .systemFont(ofSize: 12)
        case .quiet: .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        case .name: .systemFont(ofSize: 12, weight: .semibold)
        case .action: .systemFont(ofSize: 12, weight: .medium)
        }
    }

    static func width(_ text: String, _ kind: Words) -> CGFloat { NSAttributedString(string: text, attributes: [.font: font(kind)]).size().width.rounded(.up) }

    /// One line, in the middle of this height.
    private static func write(_ text: String, _ kind: Words, _ color: NSColor, _ x: CGFloat, _ width: CGFloat, middle: CGFloat, _ side: NSTextAlignment = .left) {
        let style = NSMutableParagraphStyle()
        (style.alignment, style.lineBreakMode) = (side, .byTruncatingTail)
        let font = font(kind), height = ceil(font.ascender - font.descender)
        NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
            .draw(with: CGRect(x: x, y: middle - height / 2, width: width, height: height), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    private static func drawing(_ name: String, _ kind: String, _ color: NSColor, _ version: AnyHashable, isDecoration: Bool = false, _ draw: @escaping @MainActor (CGRect) -> Void) -> BoardDrawing {
        var drawing = BoardDrawing(name, icon: "circle", color: color, version: version, draw: draw)
        (drawing.kind, drawing.isAlwaysDrawn, drawing.isDecoration) = (kind, true, isDecoration)
        return drawing
    }

    static func words(_ text: String, _ kind: Words, isQuiet: Bool = false, _ side: NSTextAlignment = .left) -> BoardDrawing {
        struct Look: Hashable { let text: String, kind: Words, isQuiet: Bool, side: Int }
        return drawing(text, "heading", ink, Look(text: text, kind: kind, isQuiet: isQuiet, side: side.rawValue), isDecoration: true) { rect in
            write(text, kind, isQuiet ? ink : .labelColor, rect.minX, rect.width, middle: rect.midY, side)
        }
    }

    // MARK: The book

    /// A chapter, as tall as it is long. Where it had to be taller than that, the bar at its side is as long as it should be.
    static func chapter(_ chapter: StorylinesBook.Chapter, _ block: StorylinesLayout.Block, title: CGRect, words: CGRect) -> BoardDrawing {
        struct Look: Hashable { let number: String, title: String, words: Int, length: CGFloat, across: [CGFloat] }
        let size = block.frame.size, count = chapter.words.formatted()
        return drawing(
            chapter.name, "chapter", ink, Look(number: chapter.number, title: chapter.title, words: chapter.words, length: block.length, across: [title.minX, title.width]), isDecoration: true
        ) { rect in
            let middle = rect.minY + min(size.height, StorylinesLayout.line) / 2
            if chapter.isHeading { return write(chapter.title, .title, ink, rect.minX + StorylinesLayout.pad, rect.width - StorylinesLayout.pad, middle: middle) }
            // Straight where the bar is: a round corner would hide the shortest ones, which it is there for.
            page.setFill()
            NSGraphicsContext.saveGraphicsState()
            rect.clip()
            NSBezierPath(roundedRect: CGRect(x: rect.minX - 6, y: rect.minY, width: rect.width + 6, height: rect.height), xRadius: 6, yRadius: 6).fill()
            NSGraphicsContext.restoreGraphicsState()
            if block.length > 0 {
                length.setFill()
                CGRect(x: rect.minX, y: rect.minY, width: 4, height: max(block.length, 1)).fill()
            }
            if !chapter.number.isEmpty { write(chapter.number, .quiet, ink, rect.minX + 6, title.minX - 16, middle: middle, .right) }
            write(chapter.title, .title, .labelColor, rect.minX + title.minX, title.width, middle: middle)
            write(count, .quiet, ink, rect.minX + words.minX, words.width, middle: middle, .right)
        }
    }

    /// The name of a scene. A chapter that isn't divided has only its room, because it says its own name.
    static func stop(_ name: String, _ title: String?, time: String?, isUnwritten: Bool) -> BoardDrawing {
        struct Look: Hashable { let title: String?, time: String?, isUnwritten: Bool }
        return drawing(name, title == nil ? "chapter" : "scene", .clear, Look(title: title, time: time, isUnwritten: isUnwritten)) { rect in
            guard let title else { return }
            let middle = rect.minY + min(rect.height, StorylinesLayout.line) / 2, inner = rect.insetBy(dx: 8, dy: 0)
            let beside = time.map { min(width($0, .quiet), inner.width * 0.45) + 12 } ?? 0
            write(title, .scene, isUnwritten ? ink : .labelColor, inner.minX, inner.width - beside, middle: middle)
            if let time { write(time, .quiet, ink, inner.maxX - beside + 12, beside - 12, middle: middle, .right) }
        }
    }

    /// From a scene to its dots: thin to the first one, and stronger between those it joins.
    /// - Parameter gaps: where a line passes over it.
    static func row(first: CGFloat, last: CGFloat, gaps: [CGFloat], thin: CGFloat, isQuiet: Bool) -> BoardDrawing {
        struct Look: Hashable { let places: [CGFloat], thin: CGFloat, isQuiet: Bool }
        let gaps = gaps.sorted()
        return drawing("", "row", ink, Look(places: [first, last] + gaps, thin: thin, isQuiet: isQuiet), isDecoration: true) { rect in
            func draw(_ from: CGFloat, _ to: CGFloat, _ width: CGFloat, _ color: NSColor) {
                color.setFill()
                var start = from
                for gap in gaps.filter({ $0 > from && $0 < to }) + [to + 4] {
                    if gap - 4 > start { CGRect(x: rect.minX + start, y: rect.midY - width / 2, width: gap - 4 - start, height: width).fill() }
                    start = gap + 4
                }
            }
            draw(0, first - 8, 1, bar.withAlphaComponent(isQuiet ? 0.25 : 0.45))
            if last > first { draw(first + 8, last - 8, max(1.25, 2.5 * thin), isQuiet ? bar.withAlphaComponent(0.3) : bar) }
        }
    }

    // MARK: The storylines

    enum Dot: Hashable { case on, end, ring, open }

    static func dot(_ name: String, _ dot: Dot, _ color: KindColor, size: CGFloat, isQuiet: Bool) -> BoardDrawing {
        struct Look: Hashable { let dot: Dot, color: KindColor, size: CGFloat, isQuiet: Bool }
        let fill = self.color(color, isQuiet ? .quiet : .line)
        return drawing(name, dot == .open ? "open end" : "scene", fill, Look(dot: dot, color: color, size: size, isQuiet: isQuiet), isDecoration: dot == .open) { rect in
            func circle(_ size: CGFloat) -> NSBezierPath { NSBezierPath(ovalIn: CGRect(x: rect.midX - size / 2, y: rect.midY - size / 2, width: size, height: size)) }
            let large = dot == .end || dot == .open ? max(size + 5, 12) : size
            ground.setFill()
            circle(large + (dot == .ring ? 0 : 3)).fill()
            if dot == .on || dot == .end {
                fill.setFill()
                circle(large).fill()
            } else {
                let ring = circle(large - 1.5)
                ring.lineWidth = dot == .open ? 2.25 : 1.25
                fill.setStroke()
                ring.stroke()
            }
            guard dot == .end else { return }
            let tick = NSBezierPath(), unit = large / 15
            tick.move(to: CGPoint(x: rect.midX - 3.5 * unit, y: rect.midY + 0.2 * unit))
            tick.line(to: CGPoint(x: rect.midX - 1 * unit, y: rect.midY + 2.8 * unit))
            tick.line(to: CGPoint(x: rect.midX + 3.6 * unit, y: rect.midY - 2.8 * unit))
            (tick.lineWidth, tick.lineCapStyle, tick.lineJoinStyle) = (1.8 * unit, .round, .round)
            ground.setStroke()
            tick.stroke()
        }
    }

    /// The name at the top of a line, on a plate, because other lines pass behind it.
    static func name(_ spoken: String, _ text: String, _ color: KindColor, isQuiet: Bool) -> BoardDrawing {
        struct Look: Hashable { let text: String, color: KindColor, isQuiet: Bool }
        let tone = isQuiet ? ink : self.color(color, .words)
        return drawing(spoken, "storyline", tone, Look(text: text, color: color, isQuiet: isQuiet)) { rect in
            // No taller than the words, or it would hide the ring around the name above.
            plate(rect.insetBy(dx: 2, dy: 4))
            write(text, .name, tone, rect.minX + 6, rect.width - 12, middle: rect.midY)
        }
    }

    /// What the scene is called that is picked, where there is no room for all the names.
    static func called(_ text: String) -> BoardDrawing {
        drawing(text, "scene", ink, text, isDecoration: true) { rect in
            let box = rect.insetBy(dx: 0.5, dy: 0.5), shape = NSBezierPath(roundedRect: box, xRadius: 6, yRadius: 6)
            ground.setFill()
            shape.fill()
            ink.withAlphaComponent(0.35).setStroke()
            shape.stroke()
            write(text, .scene, .labelColor, rect.minX + 8, rect.width - 16, middle: rect.midY)
        }
    }

    /// Something to press that isn't there otherwise.
    static func action(_ text: String, _ accent: NSColor, isRaised: Bool) -> BoardDrawing {
        struct Look: Hashable { let text: String, isRaised: Bool }
        return drawing(text, "button", accent, Look(text: text, isRaised: isRaised)) { rect in
            if isRaised {
                let box = rect.insetBy(dx: 0.5, dy: 0.5), shape = NSBezierPath(roundedRect: box, xRadius: box.height / 2, yRadius: box.height / 2)
                ground.setFill()
                shape.fill()
                accent.withAlphaComponent(0.55).setStroke()
                shape.stroke()
            } else {
                plate(rect.insetBy(dx: 2, dy: 1))
            }
            write(text, .action, accent, rect.minX + (isRaised ? 12 : 6), rect.width - (isRaised ? 24 : 12), middle: rect.midY)
        }
    }

    private static func plate(_ rect: CGRect) {
        ground.setFill()
        NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4).fill()
    }
}
