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

    static func attributes(_ mark: MarkedSection.Mark) -> [NSAttributedString.Key: Any] {
        switch mark {
        case .cut: [.foregroundColor: cut, .strikethroughStyle: NSUnderlineStyle.single.rawValue, .strikethroughColor: cut]
        case .added: [.backgroundColor: added, .underlineStyle: NSUnderlineStyle.single.rawValue, .underlineColor: addedLine]
        }
    }
}
