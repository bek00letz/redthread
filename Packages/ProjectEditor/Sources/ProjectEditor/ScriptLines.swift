import AppKit
import ProjectModel
import ProjectSession

// What the page does in a script, also in a page of one inside a book, and nowhere else: capitals that nobody typed, what Tab and a few signs lead to, and names
// and places in grey behind the caret.

extension NSAttributedString.Key {
    /// Shown in capitals, while the letters are what was typed. Its value is the language they are in.
    static let shownInCapitals = NSAttributedString.Key("PageCapitals")
}

/// Gives the letters of a name or a heading the shapes of capitals. The words don't know.
final class CapitalShapes: NSObject, NSLayoutManagerDelegate, Sendable {
    static let shared = CapitalShapes()

    func layoutManager(
        _ manager: NSLayoutManager, shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>,
        properties: UnsafePointer<NSLayoutManager.GlyphProperty>, characterIndexes: UnsafePointer<Int>, font: NSFont, forGlyphRange range: NSRange
    ) -> Int {
        guard let storage = manager.textStorage, range.length > 0 else { return 0 }
        // Nearly every line of a book. Nobody looks at its letters then.
        let all = NSRange(location: characterIndexes[0], length: characterIndexes[range.length - 1] + 1 - characterIndexes[0])
        var plain = NSRange()
        if storage.attribute(.shownInCapitals, at: all.location, longestEffectiveRange: &plain, in: all) == nil, plain == all { return 0 }
        let text = storage.string as NSString
        var changed: [CGGlyph]?, run = NSRange(location: 0, length: 0), capitals: Capitals?
        for index in 0..<range.length {
            let place = characterIndexes[index]
            if !NSLocationInRange(place, run) {
                let language = storage.attribute(.shownInCapitals, at: place, effectiveRange: &run) as? String
                capitals = language.map { Capitals(LanguageTag(name: ExactString($0))) }
            }
            guard let capitals, !properties[index].contains(.null), let letter = Unicode.Scalar(text.character(at: place)) else { continue }
            let capital = capitals.of(letter)
            guard capital != letter else { continue }
            var unit = UInt16(capital.value), glyph = CGGlyph(0)
            // Without a capital in this font, the letter stays.
            guard CTFontGetGlyphsForCharacters(font, &unit, &glyph, 1) else { continue }
            if changed == nil { changed = Array(UnsafeBufferPointer(start: glyphs, count: range.length)) }
            changed?[index] = glyph
        }
        guard let changed else { return 0 }
        manager.setGlyphs(changed, properties: properties, characterIndexes: characterIndexes, font: font, forGlyphRange: range)
        return range.length
    }
}

// MARK: - What is offered

/// A name or a place in grey behind the caret, and the key that takes it.
struct ShownOffer: Equatable {
    var offer: ScriptOffer
    /// Where the caret is.
    var position: Int
    /// For VoiceOver, which can't see the grey words.
    var spoken: String { "\(offer.words.trimmingCharacters(in: .whitespaces)), Tab to take" }
}

extension WritingView {
    /// Where everything of an offer goes, or nil if there is no room for it behind the caret.
    func place(of shown: ShownOffer) -> OfferPlace? {
        guard let owner, let layoutManager, let textStorage, shown.position < textStorage.length else { return nil }
        // The caret stands before the line break, which is always there.
        let glyph = layoutManager.glyphIndexForCharacter(at: shown.position)
        let line = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil), point = layoutManager.location(forGlyphAt: glyph)
        let looks = textStorage.attributes(at: shown.position, effectiveRange: nil), origin = textContainerOrigin
        let isRightToLeft = (looks[.paragraphStyle] as? NSParagraphStyle)?.baseWritingDirection == .rightToLeft
        let capitals = (looks[.shownInCapitals] as? String).map { Capitals(LanguageTag(name: ExactString($0))) }
        let font = looks[.font] as? NSFont ?? PageLook.font(owner.look.size)
        let color: NSColor = effectiveAppearance.isHighContrast ? .secondaryLabelColor : .tertiaryLabelColor
        let words = NSAttributedString(string: capitals?.of(shown.offer.rest) ?? shown.offer.rest, attributes: [.font: font, .foregroundColor: color])
        let caret = origin.x + line.minX + point.x, width = words.size().width
        // Hebrew goes on to the left.
        let baseline = NSPoint(x: isRightToLeft ? caret - width : caret, y: origin.y + line.minY + point.y)
        let key = NSAttributedString(string: "tab", attributes: [
            .font: NSFont.systemFont(ofSize: max(10, (owner.look.size * 0.65).rounded()), weight: .medium), .foregroundColor: NSColor.secondaryLabelColor,
        ])
        let size = key.size(), cap = NSSize(width: ceil(size.width) + 12, height: ceil(size.height) + 4)
        let middle = baseline.y - font.xHeight / 2 - font.ascender * 0.08
        let room = 8...max(8, bounds.width - 8)
        guard room.contains(baseline.x), room.contains(baseline.x + width) else { return nil }
        // Without room for the key the words are enough. It works all the same.
        let keycap = NSRect(x: isRightToLeft ? baseline.x - 12 - cap.width : baseline.x + width + 12, y: (middle - cap.height / 2).rounded(), width: cap.width, height: cap.height)
        let text = NSRect(x: baseline.x, y: baseline.y - font.ascender, width: width, height: font.ascender - font.descender)
        return OfferPlace(words: words, baseline: baseline, text: text, key: key, keycap: room.contains(keycap.minX) && room.contains(keycap.maxX) ? keycap : nil)
    }

    /// All that can be drawn for it: its line, from edge to edge.
    func strip(of shown: ShownOffer) -> NSRect {
        guard let layoutManager, let textStorage, textStorage.length > 0 else { return bounds }
        let glyph = layoutManager.glyphIndexForCharacter(at: min(shown.position, textStorage.length - 1))
        let line = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        return NSRect(x: 0, y: textContainerOrigin.y + line.minY - 4, width: bounds.width, height: line.height + 8)
    }

    func drawOffer() {
        guard let shown = owner?.offered, let place = place(of: shown) else { return }
        place.words.draw(with: NSRect(origin: place.baseline, size: .zero), options: [])
        guard let keycap = place.keycap else { return }
        (effectiveAppearance.isHighContrast ? NSColor.labelColor : NSColor.quaternaryLabelColor).setStroke()
        let edge = NSBezierPath(roundedRect: keycap.insetBy(dx: 0.5, dy: 0.5), xRadius: 5, yRadius: 5)
        edge.lineWidth = 1
        edge.stroke()
        let size = place.key.size()
        place.key.draw(at: NSPoint(x: keycap.midX - size.width / 2, y: keycap.midY - size.height / 2))
    }

    /// Whether a click means what is offered. All of it counts, and a little around it.
    func isOffer(at point: NSPoint) -> Bool {
        guard let shown = owner?.offered, let place = place(of: shown) else { return false }
        return place.all.insetBy(dx: 0, dy: -6).contains(point)
    }
}

struct OfferPlace {
    var words: NSAttributedString
    var baseline: NSPoint
    var text: NSRect
    var key: NSAttributedString
    var keycap: NSRect?
    var all: NSRect { keycap.map(text.union) ?? text }
}

// MARK: - Reading aloud

extension BlockKind {
    /// What VoiceOver says about a line of a script. In one, what happens is told in most of them and needs no word. In a
    /// book it does, because it isn't the book's own text.
    func spokenName(in form: ProjectForm) -> String? {
        if form.isScript ? [.paragraph, .heading, form.telling].contains(self) : !form.passage.contains(where: { $0.kind == self }) { return nil }
        return form.element(self)?.title.lowercased()
    }
}

extension WritingViewOwner {
    // Only the page has any of this. A footnote is ordinary text, also in a script.
    func pressTab() -> Bool { false }
    func isShownAlready(_ text: String) -> Bool { false }
    func viewDidType(_ text: String) {}
    var offered: ShownOffer? { nil }
    func takeOffer() -> Bool { false }
    func forgetOffer() {}
    func spokenLines(in range: NSRange) -> [(Range<Int>, String)] { [] }
}

extension SectionEditor {
    /// What is only drawn about a paragraph, in words: the three dots before a new scene, and what a line of a script is. In a
    /// script a heading begins every scene, so that says enough.
    func spokenLines(in range: NSRange) -> [(Range<Int>, String)] {
        guard let blocks = session.project.sections[section]?.blocks else { return [] }
        let scenes = Set(sceneStarts)
        var start = 0, found: [(Range<Int>, String)] = []
        for block in blocks {
            let end = start + block.length
            if start >= range.upperBound { break }
            if end > range.location {
                let isSaid = look.form.isScript && block.kind == .sceneHeading
                let scene = !scenes.contains(start) || isSaid ? nil : shownMarks?.sceneBreaks[start].map { "scene break \($0.word)" } ?? "new scene"
                let words = [scene, block.kind.spokenName(in: look.form)].compactMap(\.self)
                if !words.isEmpty { found.append((start..<end, words.joined(separator: ", "))) }
            }
            start = end + 1
        }
        return found
    }
}
