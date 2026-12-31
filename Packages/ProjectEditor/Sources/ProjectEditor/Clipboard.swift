import AppKit
import ProjectFile
import ProjectModel
import WordFiles

/// How words travel through the clipboard and with the mouse: whole, for this app; as rich and as plain text, for every
/// other. What other apps offer is read by `PastedText`, which also says what could not come along.
@MainActor
public struct Clipboard {
    /// The app's own type. It comes from the app's configuration, like everything that carries its name.
    public let type: NSPasteboard.PasteboardType

    public init(type: String) { self.type = NSPasteboard.PasteboardType(type) }

    private static let word = NSPasteboard.PasteboardType("org.openxmlformats.wordprocessingml.document")
    private static let richTextWithPictures = NSPasteboard.PasteboardType("com.apple.flat-rtfd")
    private static let pictures = ["public.png", "public.jpeg", "public.heic", "com.compuserve.gif", "public.tiff"].map { NSPasteboard.PasteboardType($0) }

    var written: [NSPasteboard.PasteboardType] { [type, .rtf, .string] }
    /// The richest first. Nothing is ever fetched for a web page: what is not in it stays where it is.
    var readable: [NSPasteboard.PasteboardType] { [type, Self.word, Self.richTextWithPictures, .rtf, .html] + Self.pictures + [.string] }

    /// - Parameters:
    ///   - project: the book the words are from. `comesFrom` asks for it.
    ///   - form: what that is. Other apps get a script as the page shows it.
    ///   - pictures: the file of a picture, so that it can go to another book, also after this one is closed. Any app can read
    ///     what lies on the clipboard, so its hidden details stay here (`CopiedPictures`). That one was
    ///     removed for good goes along too, because only this book knows it.
    func write(
        _ fragment: Fragment, of project: ProjectID, in form: FormID = .novel, as type: NSPasteboard.PasteboardType, to board: NSPasteboard,
        pictures: (AssetName) throws -> Data
    ) -> Bool {
        switch type {
        case self.type:
            var files: [String: Data] = [:], clean: [String: Data] = [:], removed: [String] = []
            CopiedPictures.shared.forget()
            for name in fragment.assets {
                do {
                    guard let picture = CopiedPictures.shared.leaving(try pictures(name)) else { continue }
                    if picture.lostDetails { clean[name.description] = picture.data } else { files[name.description] = picture.data }
                } catch PackageError.pictureWasRemoved {
                    removed.append(name.description)
                } catch {
                    // Whoever pastes it says that it is missing.
                }
            }
            let parcel: [String: Any] = [
                Parcel.text: fragment.json.data, Parcel.pictures: files, Parcel.clean: clean, Parcel.removed: removed, Parcel.project: "\(project)",
            ]
            guard let data = try? PropertyListSerialization.data(fromPropertyList: parcel, format: .binary, options: 0) else { return false }
            return board.setData(data, forType: type)
        case .string: return board.setString(Self.foreign(fragment, in: form).string, forType: type)
        case .rtf:
            let text = Self.foreign(fragment, in: form)
            guard let data = text.rtf(from: NSRange(location: 0, length: text.length)) else { return false }
            return board.setData(data, forType: type)
        default: return false
        }
    }

    private enum Parcel { static let text = "text", pictures = "pictures", clean = "clean", removed = "removed", project = "project" }

    private func parcel(on board: NSPasteboard) -> [String: Any]? {
        board.data(forType: type).flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] }
    }

    /// Whether the words were in this book already, so that pasting only moves or repeats them. That is so whichever way
    /// they are taken, with their looks or without.
    func comesFrom(_ project: ProjectID, _ board: NSPasteboard) -> Bool {
        parcel(on: board)?[Parcel.project] as? String == "\(project)"
    }

    /// The best of what is offered. Which that is depends on what is in each of them, so it is not the first one that is
    /// there: a copied web page can hold nothing but a link to the picture that is offered beside it.
    func read(from board: NSPasteboard) -> PastedText? {
        var nothing: PastedText?
        for type in readable where board.availableType(from: [type]) != nil {
            guard let text = read(type, from: board) else { continue }
            if !text.isEmpty { return text }
            if nothing?.report.leftBehind == nil { nothing = text }
        }
        return nothing
    }

    private func read(_ type: NSPasteboard.PasteboardType, from board: NSPasteboard) -> PastedText? {
        if type == .string { return board.string(forType: type).map(PastedText.plain) }
        if type == self.type {
            guard let parcel = parcel(on: board), let text = parcel[Parcel.text] as? Data, let json = try? JSON(data: text),
                  let fragment = try? Fragment(json: json, place: "clipboard") else { return nil }
            func files(_ key: String) -> [AssetName: Data] {
                Dictionary((parcel[key] as? [String: Data] ?? [:]).compactMap { name, data in AssetName(name).map { ($0, data) } }) { first, _ in first }
            }
            var pictures = files(Parcel.pictures), clean = files(Parcel.clean)
            for (name, data) in clean {
                guard let original = CopiedPictures.shared.original(of: data), AssetName(data: original, fileExtension: name.fileExtension) == name else { continue }
                (pictures[name], clean[name]) = (original, nil)
            }
            let removed = (parcel[Parcel.removed] as? [String] ?? []).compactMap { AssetName($0) }
            return PastedText(fragment, pictures: pictures, clean: clean, removed: Set(removed))
        }
        guard let data = board.data(forType: type) else { return nil }
        switch type {
        case Self.word: return PastedText.word(data)
        case Self.richTextWithPictures: return PastedText.richTextWithPictures(data, beside: board.data(forType: .rtf))
        case .rtf: return PastedText.richText(data)
        case .html: return PastedText.webPage(data)
        default: return PastedText.picture(data)
        }
    }

    /// The words alone, for a place that takes nothing else, or because the author wants no more. What other apps offer as
    /// plain text has their own way with lists and tables, so it is taken as it is, unless words are missing in it.
    func plain(from board: NSPasteboard) -> (words: String, leftBehind: String?)? {
        let string = board.string(forType: .string)
        guard let whole = read(from: board)?.withoutScenes else { return string.map { ($0, nil) } }
        let words = whole.fragment.lines.map(\.inlines.plainWords).joined(separator: "\n")
        var report = whole.report
        // Whoever asks for words alone does not wait for the files of pictures.
        report.forget(.missingPictures)
        report.forget(.removedPictures)
        func pieces(_ text: String) -> Set<Substring> { Set(text.split { !$0.isLetter && !$0.isNumber }) }
        if let string, pieces(words).isSubset(of: pieces(string)) { return (string, report.leftBehind) }
        return words.isEmpty ? nil : (words, report.leftBehind)
    }

    /// For other apps: ordinary fonts they have too, and an empty line where a new scene begins. Notes and the captions of
    /// pictures stand in brackets, because no kind of text that every app takes can hold them.
    /// The capitals and brackets of a script come along, because there they are nobody's to add.
    static func foreign(_ fragment: Fragment, in form: FormID) -> NSAttributedString {
        let result = NSMutableAttributedString(), form = ProjectForm.named(form)
        for (index, line) in fragment.lines.enumerated() {
            if index > 0 { result.append(NSAttributedString(string: line.start == nil ? "\n" : "\n\n")) }
            // A part of an aside is no aside.
            let isShown = line.header.map { line.isWhole || form.shown($0.kind) == .inCapitals } ?? false
            let inlines = isShown ? line.header.map { form.shown(TextBlock(header: $0, inlines: line.inlines), language: fragment.language) } : nil
            for inline in (inlines ?? line.inlines).withNotesInBrackets {
                var words = [inline].plainWords, marks = Marks.none
                if case .text(let text, let own) = inline { (words, marks) = (text.string, own) }
                if words.isEmpty { continue }
                var traits: NSFontTraitMask = []
                if marks.styles.contains(.strong) { traits.insert(.boldFontMask) }
                if marks.styles.contains(.emphasis) { traits.insert(.italicFontMask) }
                let plain = NSFont(name: "Times New Roman", size: 12) ?? .systemFont(ofSize: 12)
                let font = NSFontManager.shared.convert(plain, toHaveTrait: traits)
                result.append(NSAttributedString(string: words, attributes: [.font: font]))
            }
        }
        return result
    }
}
