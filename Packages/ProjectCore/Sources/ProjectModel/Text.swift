import Foundation

/// A language as a standard tag such as "en", "ro" or "ru-Latn".
public struct LanguageTag: OpenName {
    public let name: ExactString
    public init(name: ExactString) { self.name = name }
}

public struct InlineStyle: OpenName {
    public let name: ExactString
    public init(name: ExactString) { self.name = name }

    public static let emphasis: InlineStyle = "emphasis"
    public static let strong: InlineStyle = "strong"
    public static let underline: InlineStyle = "underline"
    public static let strikethrough: InlineStyle = "strikethrough"
    public static let smallCaps: InlineStyle = "small-caps"
    public static let superscript: InlineStyle = "superscript"
    public static let `subscript`: InlineStyle = "subscript"
}

/// What a run of text carries besides its characters.
public struct Marks: Hashable, Sendable {
    public var styles: Set<InlineStyle>
    /// Set only where the run differs from its paragraph.
    public var language: LanguageTag?
    public var link: ExactString?
    public var extras: JSONObject

    public init(
        styles: Set<InlineStyle> = [], language: LanguageTag? = nil,
        link: ExactString? = nil, extras: JSONObject = JSONObject()
    ) {
        self.styles = styles
        self.language = language
        self.link = link
        self.extras = extras
    }

    public static let none = Marks()
}

/// A footnote sits in the text where its number appears and owns its own paragraphs.
/// It therefore moves, copies and disappears with the text around it, and can never be left behind.
public struct Footnote: Hashable, Sendable {
    public var id: FootnoteID
    public private(set) var content: [TextBlock]
    public var extras: JSONObject

    public init(id: FootnoteID, content: [TextBlock], extras: JSONObject = JSONObject()) {
        self.id = id
        self.content = content.isEmpty ? [TextBlock(id: BlockID(id.uuid.derived(1)))] : content
        self.extras = extras
    }
}

/// The name of a picture file: the fingerprint of its bytes, plus its type.
public struct AssetName: Hashable, Sendable, CustomStringConvertible {
    public let fingerprint: String
    public let fileExtension: String

    /// Only lower-case hexadecimal and short plain extensions, so a name can never point outside the package.
    public init?(_ string: String) {
        let parts = string.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0].utf8.count == 64,
              parts[0].utf8.allSatisfy({ (0x30...0x39).contains($0) || (0x61...0x66).contains($0) }),
              (1...8).contains(parts[1].utf8.count),
              parts[1].utf8.allSatisfy({ (0x30...0x39).contains($0) || (0x61...0x7A).contains($0) })
        else { return nil }
        fingerprint = String(parts[0])
        fileExtension = String(parts[1])
    }

    public var description: String { "\(fingerprint).\(fileExtension)" }
}

public struct PicturePlacement: OpenName {
    public let name: ExactString
    public init(name: ExactString) { self.name = name }

    public static let inText: PicturePlacement = "in-text"
    public static let fullPage: PicturePlacement = "full-page"
    public static let spread: PicturePlacement = "spread"
    public static let opening: PicturePlacement = "opening"
    public static let ornament: PicturePlacement = "ornament"
}

public struct Picture: Hashable, Sendable {
    public var id: PictureID
    public var asset: AssetName
    public var placement: PicturePlacement
    /// Read aloud by VoiceOver and written into exported books.
    public var alternativeText: ExactString
    public var caption: [TextBlock]
    public var extras: JSONObject

    public init(
        id: PictureID, asset: AssetName, placement: PicturePlacement = .inText,
        alternativeText: ExactString = "", caption: [TextBlock] = [], extras: JSONObject = JSONObject()
    ) {
        self.id = id
        self.asset = asset
        self.placement = placement
        self.alternativeText = alternativeText
        self.caption = caption
        self.extras = extras
    }
}

/// One piece of a paragraph. Everything except text counts as one character.
public enum Inline: Hashable, Sendable {
    case text(ExactString, Marks)
    case footnote(Footnote)
    case picture(Picture)
    /// An element written by a newer version. Kept in place and written back untouched.
    case unknown(JSONObject)

    public var length: Int {
        if case .text(let text, _) = self { text.length } else { 1 }
    }

    public var isElement: Bool {
        if case .text = self { false } else { true }
    }
}

/// The kinds of text element in the brief. The list stays open.
public struct BlockKind: OpenName {
    public let name: ExactString
    public init(name: ExactString) { self.name = name }

    public static let paragraph: BlockKind = "paragraph"
    public static let heading: BlockKind = "heading"
    public static let quote: BlockKind = "quote"
    public static let epigraph: BlockKind = "epigraph"
    public static let letter: BlockKind = "letter"
    public static let verse: BlockKind = "verse"
    public static let sceneHeading: BlockKind = "scene-heading"
    public static let action: BlockKind = "action"
    public static let cue: BlockKind = "cue"
    public static let dialogue: BlockKind = "dialogue"
    public static let parenthetical: BlockKind = "parenthetical"
    public static let transition: BlockKind = "transition"
    public static let stageDirection: BlockKind = "stage-direction"
}

/// Everything about a paragraph except its text.
public struct BlockHeader: Hashable, Sendable {
    public var id: BlockID
    public var kind: BlockKind
    /// For headings: 1 is the largest.
    public var level: Int?
    /// Set only where the paragraph differs from its section.
    public var language: LanguageTag?
    public var extras: JSONObject

    public init(
        id: BlockID, kind: BlockKind = .paragraph, level: Int? = nil,
        language: LanguageTag? = nil, extras: JSONObject = JSONObject()
    ) {
        self.id = id
        self.kind = kind
        self.level = level
        self.language = language
        self.extras = extras
    }

    package func with(id: BlockID) -> BlockHeader {
        var copy = self
        copy.id = id
        return copy
    }
}

/// One paragraph, heading, line of verse, cue and so on.
///
/// Its pieces are always in one canonical shape: no empty text, no two neighbours with the same marks,
/// and no paragraph break inside. Two blocks that read the same are therefore equal.
public struct TextBlock: Hashable, Sendable, Identifiable {
    public var header: BlockHeader
    public private(set) var inlines: [Inline]

    public init(header: BlockHeader, inlines: [Inline]) {
        self.header = header
        self.inlines = TextBlock.canonical(inlines)
    }

    public init(id: BlockID, kind: BlockKind = .paragraph, text: ExactString = "", language: LanguageTag? = nil) {
        self.init(header: BlockHeader(id: id, kind: kind, language: language), inlines: [.text(text, .none)])
    }

    public var id: BlockID { header.id }
    public var kind: BlockKind { header.kind }

    /// Length in UTF-16 units, without the paragraph break that follows.
    public var length: Int { inlines.reduce(0) { $0 + $1.length } }

    /// The characters alone. Elements appear as U+FFFC, the standard stand-in.
    public var plainText: String {
        inlines.reduce(into: "") { result, inline in
            if case .text(let text, _) = inline { result += text.string } else { result += "\u{FFFC}" }
        }
    }

    package mutating func setInlines(_ new: [Inline]) {
        inlines = TextBlock.canonical(new)
    }

    package static func canonical(_ inlines: [Inline]) -> [Inline] {
        var result: [Inline] = []
        result.reserveCapacity(inlines.count)
        for inline in inlines.contains(where: isOrdinaryBracket) ? inlines.flatMap(withoutStrayMarks) : inlines {
            guard case .text(let raw, let marks) = inline else {
                result.append(inline)
                continue
            }
            let text = withoutParagraphBreaks(raw)
            if text.isEmpty { continue }
            if case .text(let previous, let previousMarks)? = result.last, previousMarks == marks {
                result[result.count - 1] = .text(ExactString(previous.string + text.string), marks)
            } else {
                result.append(.text(text, marks))
            }
        }
        return result
    }

    /// A paragraph break inside a paragraph can only come from a damaged or hand-made file.
    /// It becomes a line break, which reads the same and loses no words.
    private static func withoutParagraphBreaks(_ text: ExactString) -> ExactString {
        guard text.string.unicodeScalars.contains(where: ParagraphBreak.isBreak) else { return text }
        return ExactString(ParagraphBreak.split(text.string).joined(separator: "\u{2028}"))
    }

    /// The pieces between two positions, which must not fall inside a character's surrogate pair.
    package func slice(_ range: Range<Int>) -> [Inline] {
        var result: [Inline] = []
        var offset = 0
        for inline in inlines {
            let end = offset + inline.length
            let low = max(range.lowerBound, offset), high = min(range.upperBound, end)
            if low < high {
                if case .text(let text, let marks) = inline {
                    let units = text.string.utf16
                    let from = units.index(units.startIndex, offsetBy: low - offset)
                    let to = units.index(units.startIndex, offsetBy: high - offset)
                    result.append(.text(ExactString(String(text.string[from..<to])), marks))
                } else {
                    result.append(inline)
                }
            }
            offset = end
        }
        return result
    }

    /// Moves a position that falls inside a surrogate pair to just before it.
    package func aligned(_ position: Int) -> Int {
        var offset = 0
        for inline in inlines {
            let end = offset + inline.length
            if position > offset, position < end {
                guard case .text(let text, _) = inline else { return position }
                let units = text.string.utf16
                let index = units.index(units.startIndex, offsetBy: position - offset)
                return UTF16.isTrailSurrogate(units[index]) ? position - 1 : position
            }
            offset = end
        }
        return position
    }

    /// Marks of the character before a position, which typed text continues.
    package func marks(before position: Int) -> Marks {
        var offset = 0
        var found = Marks.none
        for inline in inlines {
            if offset >= max(position, 1) { break }
            if case .text(_, let marks) = inline { found = marks }
            offset += inline.length
        }
        found.styles.remove(.notAHole)
        return found
    }
}

/// The characters AppKit treats as the end of a paragraph.
package enum ParagraphBreak {
    package static func isBreak(_ scalar: Unicode.Scalar) -> Bool {
        scalar == "\n" || scalar == "\r" || scalar == "\u{2029}"
    }

    /// Splits at every paragraph break. "\r\n" is one break.
    package static func split(_ text: String) -> [String] {
        var pieces: [String] = []
        var piece = String.UnicodeScalarView()
        var previousWasReturn = false
        for scalar in text.unicodeScalars {
            if scalar == "\n", previousWasReturn {
                previousWasReturn = false
                continue
            }
            previousWasReturn = scalar == "\r"
            if isBreak(scalar) {
                pieces.append(String(piece))
                piece = String.UnicodeScalarView()
            } else {
                piece.append(scalar)
            }
        }
        pieces.append(String(piece))
        return pieces
    }
}

// MARK: - Language

extension Inline {
    /// Marks everything that does not name a language itself as being in this one.
    package func speaking(_ language: LanguageTag) -> Inline {
        switch self {
        case .text(let text, var marks):
            if marks.language == nil { marks.language = language }
            return .text(text, marks)
        case .footnote(let footnote):
            let content = footnote.content.map { $0.speaking(language) }
            return .footnote(Footnote(id: footnote.id, content: content, extras: footnote.extras))
        case .picture(var picture):
            picture.caption = picture.caption.map { $0.speaking(language) }
            return .picture(picture)
        case .unknown:
            return self
        }
    }
}

extension TextBlock {
    package func speaking(_ language: LanguageTag) -> TextBlock {
        var copy = self
        if copy.header.language == nil { copy.header.language = language }
        return copy
    }
}

// MARK: - Storage

extension TextBlock: Storable {
    public init(json: JSON, place: String) throws {
        var fields = try FieldReader(json, place: place)
        let id: BlockID = try fields.requiredIdentity("id")
        let kind: BlockKind = try fields.name("kind") ?? .paragraph
        let level = try fields.integer("level")
        let language: LanguageTag? = try fields.name("language")
        let inlines: [Inline] = try fields.list("content")
        self.init(
            header: BlockHeader(id: id, kind: kind, level: level, language: language, extras: fields.rest),
            inlines: inlines
        )
    }

    public var json: JSON {
        var fields = FieldWriter()
        fields.set("id", id)
        fields.set("kind", name: kind)
        fields.set("level", header.level.map(JSON.integer))
        fields.set("language", name: header.language)
        fields.set("content", inlines)
        return fields.finish(header.extras)
    }
}

extension Inline: Storable {
    public init(json: JSON, place: String) throws {
        var fields = try FieldReader(json, place: place)
        if let text = try fields.text("text") {
            let styles = try fields.values("styles").map { style in
                guard case .string(let name) = style else {
                    throw FormatError(place: "\(place).styles", reason: "expected text")
                }
                return InlineStyle(name: name)
            }
            let language: LanguageTag? = try fields.name("language")
            let link = try fields.text("link")
            self = .text(text, Marks(styles: Set(styles), language: language, link: link, extras: fields.rest))
            return
        }
        guard case .object(let object) = json else { throw FormatError(place: place, reason: "expected an object") }
        switch object["element"] {
        case .string("footnote")?: self = .footnote(try Footnote(json: json, place: place))
        case .string("picture")?: self = .picture(try Picture(json: json, place: place))
        default: self = .unknown(object)
        }
    }

    public var json: JSON {
        switch self {
        case .text(let text, let marks):
            var fields = FieldWriter()
            fields.set("text", .string(text))
            if !marks.styles.isEmpty {
                let names = marks.styles.map(\.name).sorted { $0.precedes($1) }
                fields.set("styles", .array(names.map(JSON.string)))
            }
            fields.set("language", name: marks.language)
            fields.set("link", text: marks.link)
            return fields.finish(marks.extras)
        case .footnote(let footnote):
            return footnote.json
        case .picture(let picture):
            return picture.json
        case .unknown(let object):
            return .object(object)
        }
    }
}

extension Footnote: Storable {
    public init(json: JSON, place: String) throws {
        var fields = try FieldReader(json, place: place)
        _ = fields.value("element")
        let id: FootnoteID = try fields.requiredIdentity("id")
        let content: [TextBlock] = try fields.list("blocks")
        self.init(id: id, content: content, extras: fields.rest)
    }

    public var json: JSON {
        var fields = FieldWriter()
        fields.set("element", .string("footnote"))
        fields.set("id", id)
        fields.set("blocks", content)
        return fields.finish(extras)
    }
}

extension Picture: Storable {
    public init(json: JSON, place: String) throws {
        var fields = try FieldReader(json, place: place)
        _ = fields.value("element")
        let id: PictureID = try fields.requiredIdentity("id")
        guard let asset = AssetName(try fields.requiredText("asset").string) else {
            throw FormatError(place: "\(place).asset", reason: "is not a picture name")
        }
        let placement: PicturePlacement = try fields.name("placement") ?? .inText
        let alternativeText = try fields.text("alternativeText") ?? ""
        let caption: [TextBlock] = try fields.list("caption")
        self.init(
            id: id, asset: asset, placement: placement,
            alternativeText: alternativeText, caption: caption, extras: fields.rest
        )
    }

    public var json: JSON {
        var fields = FieldWriter()
        fields.set("element", .string("picture"))
        fields.set("id", id)
        fields.set("asset", .string(ExactString(asset.description)))
        fields.set("placement", name: placement)
        fields.set("alternativeText", text: alternativeText)
        fields.set("caption", caption)
        return fields.finish(extras)
    }
}

// MARK: - Identities inside text

extension TextBlock {
    /// Every identity in this block, including those inside footnotes and captions.
    package func collectIdentities(into found: inout [UUID]) {
        found.append(id.uuid)
        for inline in inlines { inline.collectIdentities(into: &found) }
    }

    /// Keeps identities that are free and replaces the rest, all the way down.
    package func claimed(_ claims: inout IdentityClaims, _ ids: inout IdentityMaker) -> TextBlock {
        var copy = self
        copy.header.id = claims.keepOrReplace(id, &ids)
        copy.inlines = inlines.map { $0.claimed(&claims, &ids) }
        return copy
    }
}

extension TextBlock {
    /// This block or one inside its footnotes and captions, however deep.
    package func paragraph(_ id: BlockID) -> TextBlock? {
        if self.id == id { return self }
        for inline in inlines {
            let inner: [TextBlock]
            switch inline {
            case .text, .unknown: continue
            case .footnote(let footnote): inner = footnote.content
            case .picture(let picture): inner = picture.caption
            }
            for block in inner {
                if let found = block.paragraph(id) { return found }
            }
        }
        return nil
    }
}

extension Inline {
    package func collectIdentities(into found: inout [UUID]) {
        switch self {
        case .text: break
        case .footnote(let footnote):
            found.append(footnote.id.uuid)
            for block in footnote.content { block.collectIdentities(into: &found) }
        case .picture(let picture):
            found.append(picture.id.uuid)
            for block in picture.caption { block.collectIdentities(into: &found) }
        case .unknown(let object):
            if let id = Inline.identity(in: object) { found.append(id) }
        }
    }

    /// The identity of a footnote, picture or unknown element. Nil for text.
    package var elementID: UUID? {
        switch self {
        case .text: nil
        case .footnote(let footnote): footnote.id.uuid
        case .picture(let picture): picture.id.uuid
        case .unknown(let object): Inline.identity(in: object)
        }
    }

    private static func identity(in object: JSONObject) -> UUID? {
        guard case .string(let text)? = object["id"] else { return nil }
        return UUID(uuidString: text.string)
    }

    package func claimed(_ claims: inout IdentityClaims, _ ids: inout IdentityMaker) -> Inline {
        switch self {
        case .text:
            return self
        case .footnote(let footnote):
            let id = claims.keepOrReplace(footnote.id, &ids)
            let content = footnote.content.map { $0.claimed(&claims, &ids) }
            return .footnote(Footnote(id: id, content: content, extras: footnote.extras))
        case .picture(var picture):
            picture.id = claims.keepOrReplace(picture.id, &ids)
            picture.caption = picture.caption.map { $0.claimed(&claims, &ids) }
            return .picture(picture)
        case .unknown(var object):
            guard let old = Inline.identity(in: object) else { return self }
            let new = claims.keepOrReplace(old, &ids)
            if new != old { object["id"] = .string(ExactString(new.uuidString.lowercased())) }
            return .unknown(object)
        }
    }
}
