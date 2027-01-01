import Foundation
import ProjectModel

/// How characters look, as far as anything here cares. Nil means nothing was said.
struct RunFormat {
    var bold: Bool?
    var boldComplex: Bool?
    var italic: Bool?
    var italicComplex: Bool?
    var capitals: Bool?
    var smallCapitals: Bool?
    var strike: Bool?
    var doubleStrike: Bool?
    var hidden: Bool?
    var underline: Bool?
    var position: String?
    var language: String?
    var languageAsian: String?
    var languageComplex: String?
    var isRightToLeft: Bool?
    var colour: String?
    var highlight: String?
    var font: String?
    var fontComplex: String?
    /// Fonts, sizes and other things that only change the look.
    var hasOwnLook = false

    init() {}

    init(_ properties: XMLNode?) {
        for node in properties?.children ?? [] {
            switch node.name {
            case "w:b": bold = node.isOn
            case "w:bCs": boldComplex = node.isOn
            case "w:i": italic = node.isOn
            case "w:iCs": italicComplex = node.isOn
            case "w:caps": capitals = node.isOn
            case "w:smallCaps": smallCapitals = node.isOn
            case "w:strike": strike = node.isOn
            case "w:dstrike": doubleStrike = node.isOn
            case "w:vanish": hidden = node.isOn
            case "w:u": underline = node["w:val"].map { $0 != "none" }
            case "w:vertAlign": position = node["w:val"]
            case "w:rtl": isRightToLeft = node.isOn
            case "w:color": colour = node["w:val"]?.lowercased()
            case "w:highlight": highlight = node["w:val"]?.lowercased()
            case "w:shd": highlight = highlight ?? node["w:fill"]?.lowercased()
            case "w:lang":
                language = node["w:val"]
                languageAsian = node["w:eastAsia"]
                languageComplex = node["w:bidi"]
            case "w:rFonts":
                font = node["w:ascii"] ?? node["w:hAnsi"]
                fontComplex = node["w:cs"]
                hasOwnLook = true
            case "w:sz", "w:spacing", "w:position", "w:w", "w:effect", "w:outline", "w:shadow",
                 "w:emboss", "w:imprint", "w:bdr":
                hasOwnLook = true
            default: break
            }
        }
    }

    /// This format where it says something, the other where it does not.
    func over(_ base: RunFormat) -> RunFormat {
        var result = self
        result.bold = bold ?? base.bold
        result.boldComplex = boldComplex ?? base.boldComplex
        result.italic = italic ?? base.italic
        result.italicComplex = italicComplex ?? base.italicComplex
        result.capitals = capitals ?? base.capitals
        result.smallCapitals = smallCapitals ?? base.smallCapitals
        result.strike = strike ?? base.strike
        result.doubleStrike = doubleStrike ?? base.doubleStrike
        result.hidden = hidden ?? base.hidden
        result.underline = underline ?? base.underline
        result.position = position ?? base.position
        result.language = language ?? base.language
        result.languageAsian = languageAsian ?? base.languageAsian
        result.languageComplex = languageComplex ?? base.languageComplex
        result.isRightToLeft = isRightToLeft ?? base.isRightToLeft
        result.colour = colour ?? base.colour
        result.highlight = highlight ?? base.highlight
        result.font = font ?? base.font
        result.fontComplex = fontComplex ?? base.fontComplex
        return result
    }
}

struct ParagraphFormat {
    /// 1 is the largest. 0 means it was said not to be a heading.
    var headingLevel: Int?
    var startsPage: Bool?
    var isListItem: Bool?
    var alignment: String?
    var indentStart: Int?
    var indentEnd: Int?
    var isDropCap = false
    var hasLineBelow = false
    var hasGapBefore: Bool?
    var hasGapAfter: Bool?
    /// No gap between paragraphs of the same style, whatever else is said.
    var ignoresGaps: Bool?
    /// The first line begins further in or out than the others.
    var hasOwnFirstLine: Bool?
    var hasOwnLook = false

    /// Whether anyone can see where a paragraph ends and the next one begins, other than by the line ending there.
    var showsParagraphs: Bool {
        hasOwnFirstLine == true || ignoresGaps != true && (hasGapBefore == true || hasGapAfter == true)
    }

    init() {}

    init(_ properties: XMLNode?) {
        for node in properties?.children ?? [] {
            switch node.name {
            case "w:outlineLvl":
                headingLevel = node["w:val"].flatMap { Int($0) }.map { (0...8).contains($0) ? $0 + 1 : 0 }
            case "w:pageBreakBefore": startsPage = node.isOn
            case "w:numPr": isListItem = node.first("w:numId")?["w:val"] != "0"
            case "w:jc": alignment = node["w:val"]
            case "w:ind":
                indentStart = (node["w:start"] ?? node["w:left"]).flatMap { Int($0) }
                indentEnd = (node["w:end"] ?? node["w:right"]).flatMap { Int($0) }
                hasOwnFirstLine = Self.isAnything(node, ["w:firstLine", "w:hanging", "w:firstLineChars", "w:hangingChars"])
                hasOwnLook = true
            case "w:spacing":
                hasGapBefore = Self.isAnything(node, ["w:before", "w:beforeLines", "w:beforeAutospacing"])
                hasGapAfter = Self.isAnything(node, ["w:after", "w:afterLines", "w:afterAutospacing"])
                hasOwnLook = true
            case "w:contextualSpacing": ignoresGaps = node.isOn
            case "w:framePr": isDropCap = node["w:dropCap"].map { $0 != "none" } ?? false
            case "w:pBdr": hasLineBelow = node.children.contains { $0["w:val"] != "nil" && $0["w:val"] != "none" }
            case "w:shd", "w:tabs": hasOwnLook = true
            default: break
            }
        }
    }

    /// Set in from both sides, which is how a quote looks.
    var isSetIn: Bool { (indentStart ?? 0) >= 360 && (indentEnd ?? 0) >= 360 }

    /// Nil if none of them is there.
    private static func isAnything(_ node: XMLNode, _ names: [String]) -> Bool? {
        let values = names.compactMap { node[$0] }
        return values.isEmpty ? nil : values.contains { !["0", "false", "off"].contains($0) }
    }

    func over(_ base: ParagraphFormat) -> ParagraphFormat {
        var result = self
        result.headingLevel = headingLevel ?? base.headingLevel
        result.startsPage = startsPage ?? base.startsPage
        result.isListItem = isListItem ?? base.isListItem
        result.alignment = alignment ?? base.alignment
        result.indentStart = indentStart ?? base.indentStart
        result.indentEnd = indentEnd ?? base.indentEnd
        result.hasGapBefore = hasGapBefore ?? base.hasGapBefore
        result.hasGapAfter = hasGapAfter ?? base.hasGapAfter
        result.ignoresGaps = ignoresGaps ?? base.ignoresGaps
        result.hasOwnFirstLine = hasOwnFirstLine ?? base.hasOwnFirstLine
        return result
    }
}

/// What a paragraph style is for.
enum StyleRole: Hashable, Sendable {
    case plain
    case heading(Int)
    case title
    case subtitle
    case caption
    case contents
    case block(BlockKind)
    case sceneBreak
    case sceneTitle
    case privateNote
    case privateDecision
}

struct StyleSheet {
    struct Resolved {
        var name = ""
        var role = StyleRole.plain
        var run = RunFormat()
        var paragraph = ParagraphFormat()
    }

    private struct Raw {
        var name: String
        var parent: String?
        var run: RunFormat
        var paragraph: ParagraphFormat
    }

    private(set) var defaults = RunFormat()
    private(set) var defaultParagraphs = ParagraphFormat()
    private var paragraphStyles: [String: Resolved] = [:]
    private var characterStyles: [String: RunFormat] = [:]
    private var defaultParagraph = Resolved()
    /// The file marks its scene breaks with a style made for that, so nothing else has to be guessed at.
    private(set) var namesSceneBreaks = false
    /// Written by this package, and not since taken apart by a program that drops unknown styles.
    private(set) var isOurs = false
    private(set) var isScript = false
    /// Character styles for the marks an export puts around quotes.
    private var quotationMarks: Set<String> = []

    init() {}

    init(_ root: XMLNode) {
        let stated = root.first("w:docDefaults")
        defaults = RunFormat(stated?.first("w:rPrDefault")?.first("w:rPr"))
        defaultParagraphs = ParagraphFormat(stated?.first("w:pPrDefault")?.first("w:pPr"))
        var raw: [String: Raw] = [:]
        var paragraphs: [String] = [], characters: [String] = []
        var defaultID: String?
        for node in root.children where node.name == "w:style" {
            guard let id = node["w:styleId"], raw[id] == nil else { continue }
            raw[id] = Raw(
                name: node.first("w:name")?["w:val"] ?? id, parent: node.first("w:basedOn")?["w:val"],
                run: RunFormat(node.first("w:rPr")), paragraph: ParagraphFormat(node.first("w:pPr"))
            )
            switch node["w:type"] ?? "paragraph" {
            case "paragraph":
                paragraphs.append(id)
                if let mark = node["w:default"], mark != "0", mark != "false" { defaultID = id }
            case "character": characters.append(id)
            default: break
            }
        }
        let names = Set(raw.values.map { StyleSheet.plain($0.name) })
        namesSceneBreaks = names.contains(StyleSheet.plain(StyleName.sceneBreak))
        isOurs = [StyleName.sceneBreak, StyleName.sceneTitle, StyleName.privateNote]
            .allSatisfy { names.contains(StyleSheet.plain($0)) }
        isScript = isOurs || StyleName.kinds.filter {
            !StyleName.proseKinds.contains($0.kind) && names.contains(StyleSheet.plain($0.style))
        }.count >= 3

        quotationMarks = Set(characters.filter { raw[$0].map { StyleSheet.plain($0.name) } == StyleSheet.plain(StyleName.quotationMark) })
        for id in paragraphs { paragraphStyles[id] = resolve(id, raw) }
        for id in characters { characterStyles[id] = resolve(id, raw).run }
        if let defaultID { defaultParagraph = paragraphStyles[defaultID] ?? Resolved() }
    }

    func paragraph(_ id: String?) -> Resolved {
        guard let id else { return defaultParagraph }
        if let known = paragraphStyles[id] { return known }
        // Named but never described, as some converters leave it. The name is all there is.
        var result = defaultParagraph
        result.name = id
        result.role = role(named: id) ?? .plain
        return result
    }

    func character(_ id: String?) -> RunFormat { id.flatMap { characterStyles[$0] } ?? RunFormat() }

    func isQuotationMark(_ id: String?) -> Bool { id.map(quotationMarks.contains) ?? false }

    private func resolve(_ id: String, _ raw: [String: Raw]) -> Resolved {
        var result = Resolved()
        var seen: Set<String> = []
        var next: String? = id
        var role: StyleRole?
        // Styles that lead back to themselves are only followed once.
        while let current = next, seen.insert(current).inserted, let style = raw[current] {
            if seen.count == 1 { result.name = style.name }
            if role == nil { role = self.role(named: style.name) }
            if role == nil, let level = style.paragraph.headingLevel { role = level == 0 ? .plain : .heading(level) }
            result.run = result.run.over(style.run)
            result.paragraph = result.paragraph.over(style.paragraph)
            next = style.parent
        }
        result.role = role ?? .plain
        return result
    }

    // MARK: What a name means

    private static func plain(_ name: String) -> String {
        String(name.lowercased().filter { $0 != " " && $0 != "-" && $0 != "_" })
    }

    /// Word stores the names of its own styles in English in every language, so "heading 1" is Word's first
    /// heading everywhere. Other programs do translate, and those names are listed here. Most headings never
    /// need this list, because a heading also says that it is one through its outline level.
    private static let headingWords: Set<String> = [
        "heading", "überschrift", "titre", "título", "titulo", "titolo", "titlu", "titel", "kop", "rubrik", "overskrift",
        "otsikko", "nagłówek", "nadpis", "címsor", "başlık", "заголовок", "επικεφαλίδα", "כותרת", "عنوان", "العنوان",
        "標題", "标题", "見出し", "제목",
    ]
    private static let titleWords: Set<String> = [
        "title", "titel", "titre", "título", "titulo", "titolo", "titlu", "tytuł", "název", "cím", "название", "назва",
        "τίτλος", "表題", "标题", "標題", "제목",
    ]

    private func role(named name: String) -> StyleRole? {
        let plain = StyleSheet.plain(name)
        if let digit = plain.last?.wholeNumberValue, (1...9).contains(digit),
           StyleSheet.headingWords.contains(String(plain.dropLast())) { return .heading(digit) }
        switch plain {
        case "heading": return .heading(1)
        case "subtitle": return .subtitle
        case "caption": return .caption
        case "quote", "intensequote", "blocktext", "quotations", "blockquote": return .block(.quote)
        case "tocheading", "contentsheading": return .contents
        case StyleSheet.plain(StyleName.sceneBreak): return .sceneBreak
        case StyleSheet.plain(StyleName.sceneTitle): return .sceneTitle
        case StyleSheet.plain(StyleName.privateNote): return .privateNote
        case StyleSheet.plain(StyleName.privateDecision): return .privateDecision
        default: break
        }
        if plain.hasPrefix("toc"), Int(plain.dropFirst(3)) != nil { return .contents }
        if plain.hasPrefix("contents"), Int(plain.dropFirst(8)) != nil { return .contents }
        if StyleSheet.titleWords.contains(plain) { return .title }
        if let kind = StyleName.kinds.first(where: { StyleSheet.plain($0.style) == plain })?.kind {
            return StyleName.proseKinds.contains(kind) || isScript ? .block(kind) : nil
        }
        if isOurs, name.hasPrefix(StyleName.otherPrefix) {
            let kind = String(name.dropFirst(StyleName.otherPrefix.count))
            return kind.isEmpty ? nil : .block(BlockKind(name: ExactString(kind)))
        }
        return nil
    }
}
