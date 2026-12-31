import AppKit
import BoardSurface
import ProjectEditor
import ProjectModel

/// How one pin looks and how much room it takes. What is drawn on the board, written in and shown in a small panel all comes
/// from here.
@MainActor
struct PinFace {
    /// Whom it belongs to, as far as there is room to say it.
    struct Strip: Equatable {
        let first: SubjectLook
        let others: Int
        static let height: CGFloat = 26

        init?(_ owners: [SubjectLook]) {
            guard let first = owners.first else { return nil }
            (self.first, others) = (first, owners.count - 1)
        }

        var words: String { others == 0 ? first.name : "\(first.name) and \(others) more" }
    }

    let shows: Pin.Content
    let strip: Strip?
    /// The room for what it shows, without the strip.
    let size: CGSize
    let picture: PinPictures.Shown

    static let noteWidth: CGFloat = 210, clippingWidth: CGFloat = 250, linkSize = CGSize(width: 240, height: 66), otherSize = CGSize(width: 184, height: 76)
    static let noteMargin = NSSize(width: 14, height: 12), clippingMargin = NSSize(width: 16, height: 14)
    /// Longer ones are cut off on the board, and whole once they are opened.
    static let longest: CGFloat = 420
    private static let sourceRoom: CGFloat = 26

    init(_ pin: Pin, owners: [SubjectLook], picture: PinPictures.Shown = .waiting) {
        shows = pin.shows
        strip = Strip(owners)
        self.picture = picture
        size = Self.size(pin.shows, pin.size)
    }

    /// For a note that isn't pinned yet.
    init(new words: ExactString) {
        shows = .note(words)
        strip = nil
        picture = .waiting
        size = Self.size(shows, nil)
    }

    /// Stands for it when it is too small to make out.
    var color: NSColor {
        switch shows {
        case .note: Pastel.butter.choice.chosen
        case .picture, .pdf: Pastel.sky.choice.chosen
        case .clipping, .link: Pastel.peach.choice.chosen
        case .card, .unknown: Pastel.sand.choice.chosen
        }
    }

    /// With the strip.
    var whole: CGSize { CGSize(width: size.width, height: size.height + (strip == nil ? 0 : Strip.height)) }

    private static let widths: ClosedRange<CGFloat> = 60...2000, heights: ClosedRange<CGFloat> = 44...4000

    /// How large the author can make it on the board. Nil for what is as large as its words, or always the same.
    var sizing: BoardSizing? {
        switch shows {
        case .picture, .pdf: break
        case .note, .clipping, .link, .card, .unknown: return nil
        }
        // Both sides stay within what can be seen and held.
        let shape = size.height / size.width, least = max(Self.widths.lowerBound, Self.heights.lowerBound / shape), most = min(Self.widths.upperBound, Self.heights.upperBound / shape)
        return least < most ? BoardSizing(widths: least...most, foot: strip == nil ? 0 : Strip.height) : nil
    }

    static func size(_ content: Pin.Content, _ chosen: PinSize?) -> CGSize {
        // Something drawn by another program may be any size. This is what can be seen and held.
        func within(_ value: Double, _ range: ClosedRange<CGFloat>) -> CGFloat { min(max(value, range.lowerBound), range.upperBound) }
        let width = chosen.map { within($0.width, widths) }, height = chosen.map { within($0.height, heights) }
        switch content {
        case .note(let words):
            let width = max(width ?? noteWidth, 120)
            return CGSize(width: width, height: max(min(room(noteWords(words.string), width - noteMargin.width * 2) + noteMargin.height * 2, longest), height ?? 64))
        case .clipping(let words, let source):
            let width = max(width ?? clippingWidth, 120), foot = source.isEmpty ? 0 : sourceRoom
            return CGSize(width: width, height: max(min(room(clippingWords(words.string), width - clippingMargin.width * 2) + clippingMargin.height * 2 + foot, longest), height ?? 64))
        case .picture: return CGSize(width: width ?? 250, height: height ?? 188)
        case .pdf: return CGSize(width: width ?? 170, height: height ?? 234)
        case .link: return linkSize
        case .card: return BoardCard.size
        case .unknown: return otherSize
        }
    }

    private static func room(_ words: NSAttributedString, _ width: CGFloat) -> CGFloat {
        words.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading]).height.rounded(.up)
    }

    // MARK: Words

    static let noteFont = NSFont.systemFont(ofSize: 13)

    private static func set(_ words: String, _ font: NSFont, _ color: NSColor, spacing: CGFloat = 0, wraps: Bool = true) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = spacing
        if !wraps { style.lineBreakMode = .byTruncatingTail }
        return NSAttributedString(string: words, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
    }

    private static func noteWords(_ words: String) -> NSAttributedString { set(words.isEmpty ? " " : words, noteFont, PinColor.noteInk, spacing: 3) }
    private static func clippingWords(_ words: String) -> NSAttributedString { set(words.isEmpty ? " " : words, PageLook.font(14), PinColor.ink, spacing: 3) }

    /// The website, which says more than the rest of an address.
    static func site(_ address: String) -> String {
        guard let host = URL(string: address)?.host() else { return address }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    // MARK: Drawing

    func draw(_ rect: CGRect) {
        let inside = CGRect(origin: rect.origin, size: CGSize(width: rect.width, height: rect.height - (strip == nil ? 0 : Strip.height)))
        ground.setFill()
        rect.fill()
        NSGraphicsContext.saveGraphicsState()
        inside.clip()
        drawContent(inside)
        NSGraphicsContext.restoreGraphicsState()
        if let strip { Self.draw(strip, CGRect(x: rect.minX, y: inside.maxY, width: rect.width, height: Strip.height)) }
        Self.drawEdge(rect)
    }

    static func drawEdge(_ rect: CGRect) {
        PinColor.edge.setStroke()
        NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 12, yRadius: 12).stroke()
    }

    static func draw(_ strip: Strip, _ rect: CGRect) {
        let colors = CardColors(strip.first.color, in: NSAppearance.currentDrawing())
        colors.face.setFill()
        rect.fill()
        symbol(strip.first.icon, CGRect(x: rect.minX + 10, y: rect.minY + 6, width: 14, height: 14), colors.quiet)
        line(strip.words, CGRect(x: rect.minX + 29, y: rect.minY + 6, width: rect.width - 38, height: 15), .systemFont(ofSize: 11, weight: .medium), colors.ink)
    }

    private var ground: NSColor { if case .note = shows { PinColor.note } else { PinColor.paper } }

    private func drawContent(_ rect: CGRect) {
        switch shows {
        case .note(let words): Self.text(Self.noteWords(words.string), rect.insetBy(dx: Self.noteMargin.width, dy: Self.noteMargin.height))
        case .clipping(let words, let source):
            var room = rect.insetBy(dx: Self.clippingMargin.width, dy: Self.clippingMargin.height)
            if !source.isEmpty {
                Self.line(source.string, CGRect(x: room.minX, y: room.maxY - 16, width: room.width, height: 16), .systemFont(ofSize: 11), PinColor.quiet)
                room.size.height -= Self.sourceRoom
            }
            Self.text(Self.clippingWords(words.string), room)
        case .link(let address, let title):
            Self.symbol("link", CGRect(x: rect.minX + 14, y: rect.minY + 15, width: 14, height: 14), PinColor.quiet)
            let site = Self.site(address.string)
            Self.line(title.isEmpty ? site : title.string, CGRect(x: rect.minX + 36, y: rect.minY + 13, width: rect.width - 48, height: 18), .systemFont(ofSize: 13, weight: .medium), PinColor.ink)
            Self.line(title.isEmpty ? address.string : site, CGRect(x: rect.minX + 36, y: rect.minY + 34, width: rect.width - 48, height: 16), .systemFont(ofSize: 11), PinColor.quiet)
        case .picture: drawPicture(rect, "photo")
        case .pdf(_, let page, _):
            drawPicture(rect, "doc")
            guard case .page(_, let count) = picture, count > 1 else { return }
            // On a plate of its own: what is on the page can be any colour.
            let words = Self.set("Page \(page) of \(count)", .systemFont(ofSize: 11, weight: .medium), .white), room = words.size()
            let plate = CGRect(x: rect.midX - room.width / 2 - 8, y: rect.maxY - room.height - 14, width: room.width + 16, height: room.height + 6)
            NSColor(white: 0, alpha: 0.62).setFill()
            NSBezierPath(roundedRect: plate, xRadius: plate.height / 2, yRadius: plate.height / 2).fill()
            words.draw(at: CGPoint(x: plate.minX + 8, y: plate.minY + 3))
        case .card(_, let name): drawPlain(name.isEmpty ? "No longer in the book" : name.string, name.isEmpty ? "" : "No longer in the book", rect)
        case .unknown: drawPlain("Something newer", "This version can’t show it", rect)
        }
    }

    private func drawPlain(_ name: String, _ line: String, _ rect: CGRect) {
        Self.line(name, CGRect(x: rect.minX + 12, y: rect.midY - (line.isEmpty ? 9 : 17), width: rect.width - 24, height: 18), .systemFont(ofSize: 13, weight: .medium), PinColor.ink)
        Self.line(line, CGRect(x: rect.minX + 12, y: rect.midY + 3, width: rect.width - 24, height: 14), .systemFont(ofSize: 11), PinColor.quiet)
    }

    private func drawPicture(_ rect: CGRect, _ icon: String) {
        switch picture {
        case .page(let image, _), .picture(let image):
            // As a whole and in its own shape, also where another program chose a room of another shape.
            let scale = min(rect.width / max(image.size.width, 1), rect.height / max(image.size.height, 1))
            let drawn = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            NSGraphicsContext.current?.imageInterpolation = .high
            image.draw(
                in: CGRect(x: rect.midX - drawn.width / 2, y: rect.midY - drawn.height / 2, width: drawn.width, height: drawn.height),
                from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil
            )
        case .waiting: break
        case .gone(let why):
            Self.symbol(icon, CGRect(x: rect.midX - 10, y: rect.midY - 24, width: 20, height: 20), PinColor.quiet)
            let words = NSMutableAttributedString(attributedString: Self.set(why, .systemFont(ofSize: 11), PinColor.quiet)), style = NSMutableParagraphStyle()
            style.alignment = .center
            words.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: words.length))
            Self.text(words, CGRect(x: rect.minX + 12, y: rect.midY + 4, width: rect.width - 24, height: 44))
        }
    }

    private static func text(_ words: NSAttributedString, _ rect: CGRect) {
        words.draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine])
    }

    private static func line(_ words: String, _ rect: CGRect, _ font: NSFont, _ color: NSColor) {
        set(words, font, color, wraps: false).draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    static func symbol(_ name: String, _ rect: CGRect, _ color: NSColor) {
        let look = NSImage.SymbolConfiguration(pointSize: 11, weight: .medium).applying(.init(paletteColors: [color]))
        let known = NSImage(systemSymbolName: name, accessibilityDescription: nil) ?? NSImage(systemSymbolName: "square.dashed", accessibilityDescription: nil)
        guard let image = known?.withSymbolConfiguration(look) else { return }
        let scale = min(rect.width / image.size.width, rect.height / image.size.height), size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        image.draw(
            in: CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height),
            from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil
        )
    }

    // MARK: In words

    /// What it is, for a list and for someone who can't see it.
    static func name(_ content: Pin.Content) -> String {
        switch content {
        case .picture(_, let name): name.isEmpty ? "Picture" : name.string
        case .pdf(_, let page, let name): "\(name.isEmpty ? "PDF" : name.string), page \(page)"
        case .note(let words): words.string
        case .clipping(let words, _): words.string
        case .link(let address, let title): title.isEmpty ? address.string : title.string
        case .card(_, let name): name.isEmpty ? "Card" : name.string
        case .unknown: "Something newer"
        }
    }

    /// A title for it by itself, without a page number.
    static func label(_ content: Pin.Content) -> String { if case .pdf(_, _, let name) = content { name.isEmpty ? "PDF" : name.string } else { name(content) } }

    static func kind(_ content: Pin.Content) -> String {
        switch content {
        case .picture: "Picture"
        case .pdf: "PDF"
        case .note: "Note"
        case .clipping: "Clipping"
        case .link: "Link"
        case .card: "Card"
        case .unknown: "Pin"
        }
    }

    static func icon(_ content: Pin.Content) -> String {
        switch content {
        case .picture: "photo"
        case .pdf: "doc.richtext"
        case .note: "note.text"
        case .clipping: "text.quote"
        case .link: "link"
        case .card: "person.crop.rectangle"
        case .unknown: "square.dashed"
        }
    }

    var spoken: String {
        let kind = Self.kind(shows), name = Self.name(shows)
        return [name == kind ? "" : kind, name, strip.map { "belongs to \($0.words)" } ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// Everything that is drawn depends on these.
    var version: AnyHashable {
        struct Version: Hashable { let shows: Pin.Content, owner: String, icon: String, color: NSColor?, picture: ObjectIdentifier?, gone: String }
        var image: ObjectIdentifier?, gone = ""
        switch picture {
        case .page(let shown, _), .picture(let shown): image = ObjectIdentifier(shown)
        case .gone(let why): gone = why
        case .waiting: break
        }
        return Version(shows: shows, owner: strip?.words ?? "", icon: strip?.first.icon ?? "", color: strip?.first.color, picture: image, gone: gone)
    }
}

/// The colours of what is pinned. Paper is paper in the dark too, only deeper.
enum PinColor {
    static let note = color("PinNote", 0xFFF6D6, dark: 0x5B4F27)
    static let noteInk = color("PinNoteInk", 0x2A2833, dark: 0xFBF4DC)
    static let paper = color("PinPaper", 0xFFFFFF, dark: 0x35333E)
    static let ink = color("PinInk", 0x2A2833, dark: 0xF2F0F7)
    static let quiet = NSColor(name: "PinQuiet") { look in
        look.isHighContrast ? ink : look.isDark ? hex(0xB4B0C0) : hex(0x625E70)
    }
    static let edge = NSColor(name: "PinEdge") { look in
        look.isHighContrast ? ink : look.isDark ? NSColor(white: 1, alpha: 0.16) : NSColor(white: 0, alpha: 0.12)
    }

    private static func color(_ name: String, _ light: UInt32, dark: UInt32) -> NSColor { NSColor(name: name) { hex($0.isDark ? dark : light) } }
    private static func hex(_ rgb: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat(rgb >> 16 & 0xFF) / 255, green: CGFloat(rgb >> 8 & 0xFF) / 255, blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
    }
}
