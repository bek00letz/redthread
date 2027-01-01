import AppKit
import ProjectFile
import ProjectModel

/// Text that arrives by pasting or dropping, ready to go into a book: the words, the files of its pictures, and what
/// could not come along.
///
/// A piece of a Word file goes through the same reader as a whole one. The author has no report to look at here, so tables
/// and text boxes come along as ordinary paragraphs, and only what has no place in a book is left behind and named.
public struct PastedText: Sendable {
    public var fragment: Fragment
    public var pictures: [AssetName: Data]
    public var report: WordReport
    /// Pictures that come without a file because it was removed for good where the text is from.
    public private(set) var removed: Set<AssetName> = []
    /// What a picture is called without its hidden details. That is how it arrives, unless a book has it as it was.
    private var clean: [AssetName: AssetName] = [:]

    /// - Parameters:
    ///   - pictures: the files of its pictures. One that is not there is named as missing.
    ///   - clean: the files of pictures that left their hidden details behind, by what they were called with them.
    ///   - removed: those that were removed for good where the text comes from. They are named as that.
    public init(_ fragment: Fragment, pictures: [AssetName: Data] = [:], clean: [AssetName: Data] = [:], removed: Set<AssetName> = []) {
        self.fragment = fragment
        // Whoever put it on the clipboard says what each file is. Only the file itself can prove it.
        let files = pictures.filter { AssetName(data: $0.value, fileExtension: $0.key.fileExtension) == $0.key }
        self.pictures = files
        for (name, data) in clean where files[name] == nil {
            guard let new = PictureFile.name(of: data) else { continue }
            self.clean[name] = new
            self.pictures[new] = data
        }
        let known = Set(files.keys).union(self.clean.keys)
        report = WordReport()
        for name in fragment.assets.sorted(by: { $0.description < $1.description }) {
            _ = report.file(of: name) { name in
                if let data = files[name] ?? clean[name], known.contains(name) { return data }
                throw removed.contains(name) ? PackageError.pictureWasRemoved : .noSuchPicture
            }
        }
        self.removed = removed.intersection(fragment.assets).subtracting(known)
    }

    /// The same for a book that has some of these pictures itself. It shows them as it has them, so nothing is said about
    /// them.
    public func arriving(where hasPicture: (AssetName) -> Bool) -> PastedText {
        var result = self
        for name in fragment.assets where hasPicture(name) {
            result.report.found(name)
            result.removed.remove(name)
            result.clean[name] = nil
        }
        result.fragment = result.fragment.showing(result.clean)
        // Several pictures can be the same one without their details, so only now is it certain which files nobody needs.
        for name in clean.values where !result.fragment.assets.contains(name) { result.pictures[name] = nil }
        result.clean = [:]
        return result
    }

    /// There is nothing to paste, not even a line break.
    public var isEmpty: Bool { fragment.lines.count < 2 && fragment.lines.allSatisfy(\.inlines.isEmpty) }

    /// The same for a place that holds no scenes, such as a footnote. Their titles and the author's notes about them are no
    /// part of the text, so they are named and don't become words there.
    public var withoutScenes: PastedText {
        var result = self
        for case .whole(let scene)? in fragment.lines.map(\.start) {
            // Scenes that were joined keep what each of them had.
            for record in [scene.record] + scene.absorbed {
                if !record.title.isEmpty { result.report.add(.sceneTitles) }
                if !record.note.isEmpty { result.report.add(.privateNotes) }
            }
        }
        return result
    }

    // MARK: Reading what other apps offer

    public static func word(_ data: Data) -> PastedText? {
        guard let file = try? WordManuscript.read(data, limits: .standard, for: .passage) else { return nil }
        return PastedText(DraftedText(paragraphs: file.drafts, report: file.report, pictures: file.pictures), language: file.language, keepsLooks: true)
    }

    public static func richText(_ data: Data) -> PastedText? { RichText.read(data).map { PastedText($0) } }

    /// The way out for other apps. macOS writes a line break down as the letter U+2028, which not every app takes for one.
    /// Rich text has a word of its own for it.
    public static func richText(from text: NSAttributedString) -> Data? {
        guard let data = text.rtf(from: NSRange(location: 0, length: text.length)) else { return nil }
        guard text.string.contains("\u{2028}"), let pieces = RichPiece.read(data) else { return data }
        func plainer(_ piece: RichPiece) -> RichPiece {
            switch piece {
            case .group(let inside): .group(inside.map(plainer))
            case .word("u", 0x2028): .word("line", nil)
            default: piece
            }
        }
        var bytes: [UInt8] = []
        plainer(.group(pieces)).write(to: &bytes)
        return Data(bytes)
    }

    /// Rich text with its pictures in one piece of data, as macOS puts both on the clipboard.
    /// - Parameter plainer: the rich text offered beside it. macOS makes this kind from what it can show itself, so notes,
    ///   comments and boxes may be in the other one only. Then the words go first, and pictures that are only here are named.
    public static func richTextWithPictures(_ data: Data, beside plainer: Data? = nil) -> PastedText? {
        let whole = RichText.read(flat: data).map { PastedText($0) }
        guard let whole, var other = plainer.flatMap(richText) else { return whole }
        func letters(_ text: PastedText) -> Int {
            text.fragment.lines.reduce(0) { $0 + $1.inlines.plainWords.count { !$0.isWhitespace } }
        }
        guard letters(other) > letters(whole) || other.report.leftBehind != nil && whole.report.leftBehind == nil else { return whole }
        other.report.add(.unreadablePictures, count: whole.pictures.keys.count { other.pictures[$0] == nil })
        return other
    }

    public static func webPage(_ data: Data) -> PastedText? { WebPage.read(data).map { PastedText($0) } }

    public static func plain(_ words: String) -> PastedText { PastedText(Fragment(plain: words)) }

    /// A picture by itself.
    public static func picture(_ data: Data) -> PastedText? {
        // The Mac's own exchange type is not compressed at all. This one holds the same picture in far less room.
        let file = PictureKind.of(data) == "tiff" ? PictureFile.smaller(data) ?? data : data
        guard let name = PictureFile.name(of: file) else { return nil }
        var ids = IdentityMaker()
        return PastedText(Fragment(lines: [.init(inlines: [.picture(Picture(id: ids.make(), asset: name))])]), pictures: [name: file])
    }

    /// - Parameters:
    ///   - language: what most of it is in. It takes on the language it lands in, and only words in another one say so.
    ///   - keepsLooks: every look a book knows. From elsewhere only bold and italic mean something. The rest is how that
    ///     app or page happens to look.
    private init(_ text: DraftedText, language: LanguageTag? = nil, keepsLooks: Bool = false) {
        var ids = IdentityMaker()
        func plainer(_ block: DraftBlock) -> DraftBlock {
            var result = block
            result.inlines = []
            for inline in block.inlines {
                switch inline {
                case .text(var run):
                    run.styles.formIntersection([.strong, .emphasis])
                    run.link = nil
                    result.append(run)
                case .note(let blocks): result.inlines.append(.note(blocks.map(plainer)))
                case .picture: result.inlines.append(inline)
                }
            }
            return result
        }
        let lines = text.paragraphs.map { paragraph -> Fragment.Line in
            var draft = keepsLooks ? paragraph.block : plainer(paragraph.block)
            switch paragraph.role {
            case .heading(let level):
                draft.kind = .heading
                draft.level = level
            case .title:
                draft.kind = .heading
                draft.level = 1
            default: break
            }
            let block = draft.made(within: language, &ids)
            // An ordinary paragraph takes on what it lands in, as plain text does.
            return Fragment.Line(header: draft.kind == .paragraph && block.header.language == nil ? nil : block.header, inlines: block.inlines)
        }
        // Empty paragraphs alone are what is left of something that could not come along. Real line breaks are in the plain
        // text beside it too.
        fragment = Fragment(lines: lines.allSatisfy(\.inlines.isEmpty) ? [] : lines)
        pictures = text.pictures
        report = text.report
    }
}

extension WordReport {
    /// What stayed behind when something was pasted, in one line. Nil if everything came along.
    public var leftBehind: String? {
        let parts = lines(.leftOut).compactMap { line in
            line.subject.thing.map { line.count == 1 ? "1 \($0.one)" : "\(line.count.formatted(.number)) \($0.many)" }
        }
        let missing = switch count(.missingPictures) {
        case 0: ""
        case 1: "The file of 1 picture is missing, so only its description is here."
        default: "The files of \(count(.missingPictures).formatted(.number)) pictures are missing, so only their descriptions are here."
        }
        let removed = switch count(.removedPictures) {
        case 0: ""
        case 1: "1 picture was removed earlier, so only its description is here."
        default: "\(count(.removedPictures).formatted(.number)) pictures were removed earlier, so only their descriptions are here."
        }
        let pictures = [missing, removed].filter { !$0.isEmpty }.joined(separator: " ")
        guard !parts.isEmpty else { return pictures.isEmpty ? nil : pictures }
        let isOne = parts.count == 1 && parts[0].hasPrefix("1 ")
        // The longest list still has to fit into one line of a bar.
        let shown = parts.count > 4 ? parts.prefix(3) + ["more"] : parts
        return "\(shown.formatted(.list(type: .and))) didn’t come across. \(isOne ? "It’s" : "They’re") still in the original.\(pictures.isEmpty ? "" : " " + pictures)"
    }
}

extension WordReport.Subject {
    /// What it is called when it is one of several things in a sentence. Nil for what nobody misses.
    fileprivate var thing: (one: String, many: String)? {
        switch self {
        case .tables: ("table", "tables")
        case .textBoxes: ("text box", "text boxes")
        case .comments: ("comment", "comments")
        case .equations: ("equation", "equations")
        case .deletedText: ("deleted passage", "deleted passages")
        case .hiddenText: ("hidden passage", "hidden passages")
        // The note is there, at the first of its numbers.
        case .repeatedNotes: ("second number of a note", "second numbers of notes")
        case .unusedNotes: ("note without a number", "notes without a number")
        case .headersAndFooters: ("page header or footer", "page headers and footers")
        case .tableOfContents: ("table of contents", "tables of contents")
        case .linkedPictures: ("linked picture", "linked pictures")
        case .unreadablePictures: ("unreadable picture", "unreadable pictures")
        case .picturesInside: ("picture", "pictures")
        case .drawings: ("drawing or chart", "drawings or charts")
        case .embeddedObjects: ("object from another app", "objects from other apps")
        case .fieldChoices: ("drop-down list", "drop-down lists")
        case .placeholders: ("empty form field", "empty form fields")
        case .readingAids: ("reading aid", "reading aids")
        case .unknownSymbols: ("special symbol", "special symbols")
        case .brokenLetters: ("damaged letter", "damaged letters")
        case .sceneTitles: ("scene title", "scene titles")
        case .privateNotes: ("note about a scene", "notes about scenes")
        case .unrecognised: ("unknown item", "unknown items")
        case .leftOutBefore: ("passage", "passages")
        case .moviesAndSounds: ("movie or sound", "movies or sounds")
        default: nil
        }
    }
}
