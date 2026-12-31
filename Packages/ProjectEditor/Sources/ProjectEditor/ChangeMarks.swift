import AppKit
import ProjectModel
import ProjectSession

/// How what was cut and added since an older version looks. Cut words are crossed out and added words stand on a
/// highlight with a line under it, so nobody has to tell colours apart.
///
/// The marks are looks of the layout and never of the text, so what is on the page stays what the project says.
extension SectionEditor {
    func showMarks() {
        let whole = NSRange(location: 0, length: storage.length)
        for key in ChangeLook.keys { layout.removeTemporaryAttribute(key, forCharacterRange: whole) }
        for stretch in shownMarks?.stretches ?? [] {
            let range = NSRange(stretch.range).intersection(whole) ?? NSRange()
            layout.addTemporaryAttributes(ChangeLook.attributes(stretch.mark), forCharacterRange: range)
        }
        page.needsDisplay = true
    }

    /// Goes to the next change, or the one before, and says whether there was one.
    @discardableResult
    public func showChange(after isForward: Bool) -> Bool {
        let starts = ((shownMarks?.stretches ?? []).map(\.range.lowerBound) + (shownMarks?.sceneBreaks ?? [:]).keys).sorted(), caret = page.selectedRange().location
        guard let next = isForward ? starts.first(where: { $0 > caret }) : starts.last(where: { $0 < caret }) else { return false }
        go(to: Place(section: section, range: next..<next))
        return true
    }
}

@MainActor
enum ChangeLook {
    static let cut = NSColor(name: "PageCut") { appearance in
        if appearance.isHighContrast { return .labelColor }
        return appearance.isDark ? NSColor(srgbRed: 0xF0 / 255, green: 0x9A / 255, blue: 0x93 / 255, alpha: 1)
            : NSColor(srgbRed: 0xA8 / 255, green: 0x36 / 255, blue: 0x30 / 255, alpha: 1)
    }
    static let added = NSColor(name: "PageAdded") { appearance in
        appearance.isDark ? NSColor(srgbRed: 0x2C / 255, green: 0x4A / 255, blue: 0x36 / 255, alpha: 1)
            : NSColor(srgbRed: 0xDC / 255, green: 0xF0 / 255, blue: 0xDF / 255, alpha: 1)
    }
    static let addedLine = NSColor(name: "PageAddedLine") { appearance in
        if appearance.isHighContrast { return .labelColor }
        return appearance.isDark ? NSColor(srgbRed: 0x86 / 255, green: 0xCB / 255, blue: 0x98 / 255, alpha: 1)
            : NSColor(srgbRed: 0x3B / 255, green: 0x82 / 255, blue: 0x4F / 255, alpha: 1)
    }

    static let keys: [NSAttributedString.Key] = [
        .foregroundColor, .backgroundColor, .strikethroughStyle, .strikethroughColor, .underlineStyle, .underlineColor,
    ]

    /// Under the dots of a scene break, which can't be crossed out.
    static func note(_ mark: MarkedSection.Mark, _ look: PageLook) -> NSAttributedString {
        NSAttributedString(string: "Scene break \(mark.word)", attributes: [
            .font: NSFont.systemFont(ofSize: max(11, (look.size * 0.7).rounded()), weight: .medium),
            .foregroundColor: mark == .cut ? cut : addedLine,
        ])
    }

    /// The looks of text mean nothing to what is no letter. A footnote gets a line through or under its number, a
    /// picture a line above and below and the word, and something from a newer version an outline.
    static func draw(_ mark: MarkedSection.Mark, on content: PageElement.Content, in frame: NSRect, _ look: PageLook) {
        let color = mark == .cut ? cut : addedLine, line = max(1, (look.size / 14).rounded())
        color.set()
        if case .note = content {
            let y = mark == .cut ? frame.midY - line / 2 : frame.maxY
            return NSRect(x: frame.minX - 1, y: y, width: frame.width + 1, height: line).fill()
        }
        guard case .picture = content else {
            let edge = NSBezierPath(roundedRect: frame.insetBy(dx: line / 2, dy: line / 2), xRadius: 6, yRadius: 6)
            edge.lineWidth = line
            if mark == .cut { edge.setLineDash([4, 3], count: 2, phase: 0) }
            return edge.stroke()
        }
        // Outside the picture, so that they are seen whatever is in it, and clear of its caption.
        for y in [frame.minY - 4 - line * 2, frame.maxY + 4] { NSRect(x: frame.minX, y: y, width: frame.width, height: line * 2).fill() }
        let word = NSAttributedString(string: mark.word.capitalized, attributes: [
            .font: NSFont.systemFont(ofSize: max(11, (look.size * 0.7).rounded()), weight: .semibold), .foregroundColor: NSColor.textBackgroundColor,
        ])
        let size = word.size(), gap: CGFloat = 8
        let tag = NSRect(x: frame.minX + gap, y: frame.minY + gap, width: size.width + 14, height: size.height + 6)
        NSBezierPath(roundedRect: tag, xRadius: tag.height / 2, yRadius: tag.height / 2).fill()
        word.draw(at: NSPoint(x: tag.minX + 7, y: tag.minY + 3))
    }

    static func attributes(_ mark: MarkedSection.Mark) -> [NSAttributedString.Key: Any] {
        switch mark {
        case .cut: [.foregroundColor: cut, .strikethroughStyle: NSUnderlineStyle.single.rawValue, .strikethroughColor: cut]
        case .added: [.backgroundColor: added, .underlineStyle: NSUnderlineStyle.single.rawValue, .underlineColor: addedLine]
        }
    }
}
