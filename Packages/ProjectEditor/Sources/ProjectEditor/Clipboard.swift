import AppKit
import ProjectModel
import ProjectText

/// How words travel through the clipboard: whole, for this app; as rich and as plain text, for every other.
@MainActor
public struct Clipboard {
    /// The app's own type. It comes from the app's configuration, like everything that carries its name.
    public let type: NSPasteboard.PasteboardType

    public init(type: String) { self.type = NSPasteboard.PasteboardType(type) }

    var written: [NSPasteboard.PasteboardType] { [type, .rtf, .string] }
    /// The richest first. Web pages are taken as rich or plain text, so nothing is ever fetched for them.
    var readable: [NSPasteboard.PasteboardType] { [type, .rtf, .string] }

    func write(_ fragment: Fragment, as type: NSPasteboard.PasteboardType, to board: NSPasteboard) -> Bool {
        switch type {
        case self.type: return board.setData(fragment.json.data, forType: type)
        case .string: return board.setString(Self.foreign(fragment).string, forType: type)
        case .rtf:
            let text = Self.foreign(fragment)
            guard let data = text.rtf(from: NSRange(location: 0, length: text.length)) else { return false }
            return board.setData(data, forType: type)
        default: return false
        }
    }

    func read(_ type: NSPasteboard.PasteboardType, from board: NSPasteboard) -> Fragment? {
        switch type {
        case self.type:
            guard let data = board.data(forType: type), let json = try? JSON(data: data) else { return nil }
            return try? Fragment(json: json, place: "clipboard")
        case .rtf:
            guard let data = board.data(forType: type), let text = NSAttributedString(rtf: data, documentAttributes: nil)
            else { return nil }
            return Self.fragment(text)
        case .string: return board.string(forType: type).map { Fragment(plain: $0) }
        default: return nil
        }
    }

    /// For other apps: ordinary fonts they have too, and an empty line where a new scene begins.
    static func foreign(_ fragment: Fragment) -> NSAttributedString {
        let result = NSMutableAttributedString()
        for (index, line) in fragment.lines.enumerated() {
            if index > 0 { result.append(NSAttributedString(string: line.start == nil ? "\n" : "\n\n")) }
            for inline in line.inlines {
                guard case .text(let text, let marks) = inline else { continue }
                var traits: NSFontTraitMask = []
                if marks.styles.contains(.strong) { traits.insert(.boldFontMask) }
                if marks.styles.contains(.emphasis) { traits.insert(.italicFontMask) }
                let plain = NSFont(name: "Times New Roman", size: 12) ?? .systemFont(ofSize: 12)
                let font = NSFontManager.shared.convert(plain, toHaveTrait: traits)
                result.append(NSAttributedString(string: text.string, attributes: [.font: font]))
            }
        }
        return result
    }

    /// Rich text from elsewhere. Italic and bold mean something in a manuscript; fonts, sizes and colours don't.
    static func fragment(_ text: NSAttributedString) -> Fragment {
        var lines: [Fragment.Line] = [Fragment.Line()]
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, range, _ in
            // Pictures and tables from other apps are not taken over yet.
            if attributes[.attachment] != nil { return }
            var marks = Marks()
            if let traits = (attributes[.font] as? NSFont)?.fontDescriptor.symbolicTraits {
                if traits.contains(.italic) { marks.styles.insert(.emphasis) }
                if traits.contains(.bold) { marks.styles.insert(.strong) }
            }
            let piece = Fragment(plain: (text.string as NSString).substring(with: range), marks: marks)
            for (index, line) in piece.lines.enumerated() {
                if index > 0 { lines.append(Fragment.Line()) }
                lines[lines.count - 1].inlines += line.inlines
            }
        }
        return Fragment(lines: lines)
    }
}
