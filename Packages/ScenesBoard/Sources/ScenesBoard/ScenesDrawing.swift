import AppKit
import BoardSurface

/// Everything on the board that isn't a card: the stops, and the words above them.
@MainActor
enum ScenesDrawing {
    private static let ground = BoardLook().groundColor, ink = BoardLook().ink

    /// - Parameters:
    ///   - color: of whoever is there alone. Nil where people meet.
    ///   - thin: see `ScenesLayout`.
    static func stop(_ name: String, color: NSColor?, isQuiet: Bool, isLoose: Bool, thin: CGFloat) -> BoardDrawing {
        struct Look: Hashable { let color: NSColor?, isQuiet: Bool, isLoose: Bool, thin: CGFloat }
        let edge = color ?? (isQuiet ? LineColors.quietInk : .labelColor)
        var drawing = BoardDrawing(name, icon: "circle", color: edge, version: Look(color: color, isQuiet: isQuiet, isLoose: isLoose, thin: thin)) { rect in
            let width = 2.25 * thin, inside = rect.insetBy(dx: width / 2, dy: width / 2), radius = inside.width / 2
            let shape = NSBezierPath(roundedRect: inside, xRadius: radius, yRadius: radius)
            ground.setFill()
            shape.fill()
            edge.setStroke()
            shape.lineWidth = width
            // It has no place in the book yet.
            if isLoose { shape.setLineDash([4, 3], count: 2, phase: 0) }
            shape.stroke()
        }
        (drawing.kind, drawing.isAlwaysDrawn) = ("stop", true)
        return drawing
    }

    enum Words { case chapter, scene, time, quiet }

    static func font(_ kind: Words) -> NSFont {
        switch kind {
        case .chapter: .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        case .scene: .systemFont(ofSize: 11)
        case .time: .systemFont(ofSize: 11, weight: .medium)
        case .quiet: .systemFont(ofSize: 12)
        }
    }

    static func width(_ text: String, _ kind: Words) -> CGFloat { NSAttributedString(string: text, attributes: [.font: font(kind)]).size().width.rounded(.up) }

    /// Words on the ground, which are said with the stop below them.
    static func words(_ text: String, _ kind: Words, accent: NSColor) -> BoardDrawing {
        struct Look: Hashable { let text: String, kind: Words }
        let color: NSColor = switch kind {
        case .chapter: .labelColor
        case .scene, .quiet: ink
        case .time: accent
        }
        var drawing = BoardDrawing(text, icon: "textformat", color: ink, version: Look(text: text, kind: kind)) { rect in
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byWordWrapping
            NSAttributedString(string: text, attributes: [.font: font(kind), .foregroundColor: color, .paragraphStyle: style]).draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        }
        (drawing.isAlwaysDrawn, drawing.isDecoration) = (true, true)
        return drawing
    }

    /// Below the lines: who else there is.
    /// - Parameter isMenu: whether it opens one, or does what it says at once.
    static func more(_ text: String, isMenu: Bool) -> BoardDrawing {
        var drawing = BoardDrawing(text, icon: "ellipsis.circle", color: ink, version: text) { rect in
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byTruncatingTail
            let words = NSAttributedString(string: text, attributes: [.font: font(.quiet), .foregroundColor: ink, .paragraphStyle: style])
            words.draw(with: CGRect(x: rect.minX + 12, y: rect.midY - 8, width: rect.width - 34, height: 16), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            guard isMenu else { return }
            let arrow = NSBezierPath()
            arrow.move(to: CGPoint(x: rect.maxX - 18, y: rect.midY - 2))
            arrow.line(to: CGPoint(x: rect.maxX - 14, y: rect.midY + 2))
            arrow.line(to: CGPoint(x: rect.maxX - 10, y: rect.midY - 2))
            (arrow.lineWidth, arrow.lineCapStyle, arrow.lineJoinStyle) = (1.5, .round, .round)
            ink.setStroke()
            arrow.stroke()
        }
        (drawing.kind, drawing.isAlwaysDrawn) = (isMenu ? "menu" : "button", true)
        return drawing
    }
}
