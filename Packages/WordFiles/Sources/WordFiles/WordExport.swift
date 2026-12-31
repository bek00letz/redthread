import Foundation
import ProjectFile
import ProjectModel

/// A Word file made from a project, and what it does not hold.
public struct WordExport: Sendable {
    public struct Options: Hashable, Sendable {
        public enum Page: Hashable, Sendable, CaseIterable { case a4, letter }

        public var page: Page
        /// Notes on sections and scenes. Private, so off unless the author asks for them.
        public var includesPrivateNotes = false
        /// The author's decisions about the story, on a page of their own at the end. Private too.
        public var includesDecisions = false
        /// Scene titles are working names. They are not part of the text a reader sees.
        public var includesSceneTitles = false
        /// Written between two scenes.
        public var sceneBreak = "* * *"

        public init(page: Page = Locale.current.measurementSystem == .us ? .letter : .a4) {
            self.page = page
        }
    }

    /// The complete file.
    public let data: Data
    public let report: WordReport

    /// - Parameter picture: Gives the file of a picture, such as `package.picture`.
    public static func make(
        from project: Project, options: Options = Options(), picture: (AssetName) throws -> Data
    ) throws -> WordExport {
        var writer = WordWriter(project: project, options: options)
        try writer.write(picture)
        return WordExport(data: try writer.finished(), report: writer.report)
    }
}

/// Builds the parts of a Word file. The order of elements inside others is fixed by the format's schema.
private struct WordWriter {
    private enum Part { case text, notes }

    private struct Links {
        var entries: [(id: String, type: String, target: String, isExternal: Bool)] = []
        private var known: [String: String] = [:]

        mutating func id(type: String, target: String, isExternal: Bool) -> String {
            let key = "\(type) \(target)"
            if let id = known[key] { return id }
            let id = "rId\(entries.count + 1)"
            entries.append((id, type, target, isExternal))
            known[key] = id
            return id
        }
    }

    private struct StoredPicture {
        var target: String
        var size: CGSize
    }

    let project: Project
    let options: WordExport.Options
    private(set) var report = WordReport()

    private var text = ""
    private var notes = ""
    private var textLinks = Links()
    private var noteLinks = Links()
    private var media: [(name: String, data: Data)] = []
    private var stored: [AssetName: StoredPicture] = [:]
    private var usedKinds: Set<String> = []
    private var noteCount = 0
    private var pictureCount = 0
    private var markCount = 0
    private var sectionCount = 0
    private var hasWritten = false
    /// Paragraphs of footnotes found inside a footnote. Word has no such thing, so they follow it.
    private var nested: [[TextBlock]] = []
    private var hasQuotationMarks = false

    init(project: Project, options: WordExport.Options) {
        self.project = project
        self.options = options
        // These are always described, so an import can tell that breaks are named here.
        for (type, target) in [("styles", "styles.xml"), ("settings", "settings.xml"), ("footnotes", "footnotes.xml")] {
            _ = textLinks.id(type: type, target: target, isExternal: false)
        }
    }

    // MARK: Text

    mutating func write(_ picture: (AssetName) throws -> Data) throws {
        // Every picture is prepared first, so writing the text cannot fail halfway.
        for name in project.pictures.union(project.nestedPictures).sorted(by: { $0.description < $1.description }) {
            do {
                if let file = store(name, try picture(name)) { stored[name] = file }
            } catch PackageError.pictureWasRemoved {
                report.add(.removedPictures, text: name.description)
            } catch {
                report.add(.missingPictures, text: name.description)
            }
        }
        let hasTitlePage = project.outline[.front].contains { project.sections[$0.section]?.header.role == .titlePage }
        if !hasTitlePage { writeTitles() }
        for zone in [OutlineZone.front, .body, .back] {
            for node in project.outline[zone] { write(node, zone, depth: 0) }
        }
        writeDecisions()
        // The schema asks for at least one paragraph, and Word for one after everything else.
        if !hasWritten { text += "<w:p/>" }

        let unplaced = project.outline[.unplaced].reduce(0) { $0 + $1.count }
        report.add(.unplacedSections, count: unplaced)
        report.add(.storyRecord, count: project.items.count)
    }

    private mutating func writeTitles() {
        guard !project.title.isEmpty || !project.author.isEmpty else { return }
        for (words, style) in [(project.title.string, "Title"), (project.author.string, "Subtitle")] where !words.isEmpty {
            paragraph(plain: words, style: style, marks: [.titles], language: project.language)
        }
    }

    private mutating func write(_ node: OutlineNode, _ zone: OutlineZone, depth: Int) {
        let isThere = project.sections[node.section].map { write($0, zone, depth: depth) } ?? false
        // What was inside a section that is left out moves up into its place, as when it is deleted.
        for child in node.children { write(child, zone, depth: isThere ? depth + 1 : depth) }
    }

    /// False if there was nothing in it to write.
    private mutating func write(_ section: ProjectSection, _ zone: OutlineZone, depth: Int) -> Bool {
        let header = section.header, note = section.headNote
        let language = header.language ?? project.language
        let written = section.scenes.filter { !$0.isUnwritten || (options.includesPrivateNotes && !$0.headNote.isEmpty) }
        report.add(.unwrittenScenes, count: section.scenes.count - written.count)
        // A single empty paragraph only holds the place of text to come.
        let opening = section.opening.count == 1 && section.opening[0].length == 0 ? [] : section.opening
        let hasNote = options.includesPrivateNotes && !note.isEmpty
        if !options.includesPrivateNotes {
            report.add(.privateNotes, count: (note.isEmpty ? 0 : 1) + section.scenes.count { !$0.headNote.isEmpty })
        }
        guard !header.title.isEmpty || !opening.isEmpty || !written.isEmpty || hasNote else {
            report.add(.emptySections)
            return false
        }
        report.add(.sections)
        sectionCount += 1
        let mark = Mark.section(zone: zone, depth: depth, isTitled: !header.title.isEmpty, role: header.role.name.string)
        var marks = [mark]
        var startsPage = hasWritten
        if !header.title.isEmpty {
            let level = min(9, depth + 1)
            if depth >= 9 { report.add(.headingLevels) }
            paragraph(
                plain: header.title.string, style: "Heading\(level)", marks: marks, startsPage: startsPage, language: language
            )
            marks = []
            startsPage = false
        }
        if hasNote {
            paragraph(
                plain: note.string, style: StyleName.identifier(StyleName.privateNote), marks: marks,
                startsPage: startsPage, language: language
            )
            marks = []
            startsPage = false
        }
        for (block, quotation) in zip(opening, QuotationMarks.around(opening, in: language)) {
            write(block, in: .text, language, depth: depth, marks: marks, startsPage: startsPage, quotation: quotation)
            marks = []
            startsPage = false
        }
        for (index, scene) in written.enumerated() {
            if index > 0 {
                paragraph(
                    plain: options.sceneBreak, style: StyleName.identifier(StyleName.sceneBreak), language: project.language
                )
                report.add(.sceneBreaks)
            }
            marks.append(.scene)
            if !scene.title.isEmpty {
                if options.includesSceneTitles {
                    paragraph(
                        plain: scene.title.string, style: StyleName.identifier(StyleName.sceneTitle), marks: marks,
                        startsPage: startsPage, language: language
                    )
                    marks = []
                    startsPage = false
                } else {
                    report.add(.sceneTitles)
                }
            }
            if options.includesPrivateNotes, !scene.headNote.isEmpty {
                paragraph(
                    plain: scene.headNote.string, style: StyleName.identifier(StyleName.privateNote), marks: marks,
                    startsPage: startsPage, language: language
                )
                marks = []
                startsPage = false
            }
            if scene.isUnwritten { continue }
            for (block, quotation) in zip(scene.blocks, QuotationMarks.around(scene.blocks, in: language)) {
                write(block, in: .text, language, depth: depth, marks: marks, startsPage: startsPage, quotation: quotation)
                marks = []
                startsPage = false
            }
        }
        return true
    }

    private mutating func writeDecisions() {
        guard options.includesDecisions else {
            report.add(.privateDecisions, count: project.decisions.count)
            return
        }
        for (index, decision) in project.decisions.enumerated() {
            let words = [decision.kind.name.string] + decision.passages.map { "“\($0.quote.string)”" } + [decision.answer.string]
            paragraph(
                plain: words.filter { !$0.isEmpty }.joined(separator: " · "),
                style: StyleName.identifier(StyleName.privateDecision), startsPage: index == 0, language: project.language
            )
        }
    }

    // MARK: Paragraphs

    private mutating func append(_ xml: String, to part: Part) {
        switch part {
        case .text: text += xml
        case .notes: notes += xml
        }
    }

    /// A paragraph of plain words, such as a title.
    private mutating func paragraph(
        plain words: String, style: String, marks: [Mark] = [], startsPage: Bool = false, language: LanguageTag
    ) {
        let start = opening(style: style, marks: marks, startsPage: startsPage, language: language, isRightToLeft: Direction.startsRightToLeft(words.unicodeScalars))
        append(start + runs(words, Marks(language: language), isLink: false) + "</w:p>", to: .text)
        hasWritten = true
    }

    /// The start of a paragraph, up to its words.
    private mutating func opening(
        style: String?, marks: [Mark], startsPage: Bool, language: LanguageTag, isRightToLeft: Bool
    ) -> String {
        var inside = ""
        if let style { inside += "<w:pStyle w:val=\"\(XMLText.escaped(style))\"/>" }
        if startsPage { inside += "<w:pageBreakBefore/>" }
        if isRightToLeft { inside += "<w:bidi/>" }
        if language != project.language { inside += "<w:rPr>\(self.language(language))</w:rPr>" }
        var result = inside.isEmpty ? "<w:p>" : "<w:p><w:pPr>\(inside)</w:pPr>"
        for mark in marks {
            markCount += 1
            result += "<w:bookmarkStart w:id=\"\(markCount)\" w:name=\"\(mark.name(markCount))\"/><w:bookmarkEnd w:id=\"\(markCount)\"/>"
        }
        return result
    }

    private func language(_ tag: LanguageTag) -> String {
        let name = XMLText.escaped(LanguageName.inWord(tag))
        return "<w:lang w:val=\"\(name)\" w:eastAsia=\"\(name)\" w:bidi=\"\(name)\"/>"
    }

    private mutating func write(
        _ block: TextBlock, in part: Part, _ outer: LanguageTag, depth: Int, marks: [Mark] = [], startsPage: Bool = false,
        isCaption: Bool = false, startsNote: Bool = false, quotation: QuotationMarks? = nil
    ) {
        let language = block.header.language ?? outer
        var style: String?
        if isCaption {
            style = "Caption"
            if block.kind != .paragraph { report.add(.textKinds) }
        } else if block.kind == .heading {
            // Inside a note there is no chapter to count from.
            let wanted = (part == .notes ? 0 : depth + 1) + max(1, block.header.level ?? 1)
            if wanted > 9 { report.add(.headingLevels) }
            // A heading may never look like the title of a section, not even in the deepest one.
            if part == .notes || depth < 8 { style = "Heading\(min(9, wanted))" }
        } else if block.kind != .paragraph {
            if let name = StyleName.style(for: block.kind) {
                style = StyleName.identifier(name)
                usedKinds.insert(name)
            } else {
                report.add(.textKinds, text: block.kind.name.string)
            }
        }
        if style == nil, part == .notes { style = "FootnoteText" }

        var xml = opening(
            style: style, marks: marks, startsPage: startsPage, language: language,
            isRightToLeft: Direction.startsRightToLeft(block.plainText.unicodeScalars)
        )
        if startsNote {
            xml += "<w:r><w:rPr><w:rStyle w:val=\"FootnoteReference\"/></w:rPr><w:footnoteRef/></w:r>"
                + "<w:r><w:t xml:space=\"preserve\"> </w:t></w:r>"
        }
        if let before = quotation?.before { xml += quotationMark(before, in: block) }
        var captions: [(number: Int, blocks: [TextBlock])] = []
        var link: ExactString?
        // How far it is to the end of the quoted words, where the closing mark goes.
        var rest = quotation?.after == nil ? nil : quotation?.end
        for inline in block.inlines {
            let own: ExactString? = if case .text(_, let marks) = inline { marks.link } else { nil }
            if own != link {
                if let link { xml += closing(link, part) }
                if let own { xml += beginning(own, part) }
                link = own
            }
            if rest == 0, let after = quotation?.after {
                xml += quotationMark(after, in: block)
                rest = nil
            }
            let length = inline.length
            switch inline {
            case .text(let words, var marks):
                marks.language = marks.language ?? language
                let words = words.string
                if let end = rest, end < length, let after = quotation?.after {
                    let cut = String.Index(utf16Offset: end, in: words)
                    xml += runs(String(words[..<cut]), marks, isLink: link != nil) + quotationMark(after, in: block)
                    xml += runs(String(words[cut...]), marks, isLink: link != nil)
                    rest = nil
                } else {
                    xml += runs(words, marks, isLink: link != nil)
                }
            case .footnote(let note):
                if part == .notes {
                    report.add(.nestedNotes)
                    nested.append(note.content.map { $0.speaking(in: language) })
                } else {
                    xml += write(note, language, depth)
                }
            case .picture(let picture):
                if let (drawing, number) = self.drawing(picture, part) {
                    xml += drawing
                    captions.append((number, picture.caption))
                } else {
                    // The words about a picture are the author's. They stay even without it.
                    captions.append((0, picture.caption))
                }
            case .unknown:
                report.add(.unknownElements)
            }
            if let left = rest { rest = left - length }
        }
        if let link { xml += closing(link, part) }
        if rest != nil, let after = quotation?.after { xml += quotationMark(after, in: block) }
        append(xml + "</w:p>", to: part)
        if part == .text { hasWritten = true }
        for (number, blocks) in captions {
            for caption in blocks {
                write(
                    caption, in: part, language, depth: depth, marks: number > 0 ? [.caption(picture: number)] : [], isCaption: true
                )
            }
        }
    }

    private mutating func write(_ note: Footnote, _ language: LanguageTag, _ depth: Int) -> String {
        noteCount += 1
        report.add(.notes)
        let id = noteCount
        notes += "<w:footnote w:id=\"\(id)\">"
        for (index, (block, quotation)) in zip(note.content, QuotationMarks.around(note.content, in: language)).enumerated() {
            write(block, in: .notes, language, depth: depth, startsNote: index == 0, quotation: quotation)
        }
        // Whatever these hold in turn is added while going through them.
        while !nested.isEmpty {
            let blocks = nested.removeFirst()
            for (block, quotation) in zip(blocks, QuotationMarks.around(blocks, in: language)) {
                write(block, in: .notes, language, depth: depth, quotation: quotation)
            }
        }
        notes += "</w:footnote>"
        return "<w:r><w:rPr><w:rStyle w:val=\"FootnoteReference\"/></w:rPr><w:footnoteReference w:id=\"\(id)\"/></w:r>"
    }

    // MARK: Words

    /// Words with the same marks. Cut only where the direction of writing turns.
    private mutating func runs(_ words: String, _ marks: Marks, isLink: Bool) -> String {
        var xml = ""
        for (piece, isRightToLeft) in Direction.pieces(words) {
            xml += "<w:r>\(properties(marks, isLink: isLink, isRightToLeft: isRightToLeft))\(content(piece))</w:r>"
        }
        return xml
    }

    /// A real character, with a style that says who put it there.
    private mutating func quotationMark(_ mark: String, in block: TextBlock) -> String {
        hasQuotationMarks = true
        let direction = Direction.startsRightToLeft(block.plainText.unicodeScalars) ? "<w:rtl/>" : ""
        return "<w:r><w:rPr><w:rStyle w:val=\"\(StyleName.identifier(StyleName.quotationMark))\"/>\(direction)</w:rPr>\(content(mark))</w:r>"
    }

    private mutating func properties(_ marks: Marks, isLink: Bool, isRightToLeft: Bool) -> String {
        let styles = marks.styles
        var inside = ""
        if isLink { inside += "<w:rStyle w:val=\"Hyperlink\"/>" }
        if styles.contains(.strong) { inside += "<w:b/><w:bCs/>" }
        if styles.contains(.emphasis) { inside += "<w:i/><w:iCs/>" }
        if styles.contains(.smallCaps) { inside += "<w:smallCaps/>" }
        if styles.contains(.strikethrough) { inside += "<w:strike/>" }
        if styles.contains(.underline) { inside += "<w:u w:val=\"single\"/>" }
        if styles.contains(.superscript) {
            inside += "<w:vertAlign w:val=\"superscript\"/>"
            if styles.contains(.subscript) { report.add(.clashingStyles) }
        } else if styles.contains(.subscript) {
            inside += "<w:vertAlign w:val=\"subscript\"/>"
        }
        if isRightToLeft { inside += "<w:rtl/>" }
        if let own = marks.language, own != project.language { inside += language(own) }
        let known: Set<InlineStyle> = [
            .strong, .emphasis, .smallCaps, .strikethrough, .underline, .superscript, .subscript,
        ]
        report.add(.unknownStyles, count: styles.subtracting(known).count)
        return inside.isEmpty ? "" : "<w:rPr>\(inside)</w:rPr>"
    }

    private mutating func content(_ words: String) -> String {
        var xml = ""
        var piece = String.UnicodeScalarView()
        func flush() {
            if piece.isEmpty { return }
            xml += "<w:t xml:space=\"preserve\">\(XMLText.escaped(String(piece)))</w:t>"
            piece = String.UnicodeScalarView()
        }
        var previous: Unicode.Scalar?
        for scalar in words.unicodeScalars {
            switch scalar {
            case "\t":
                flush()
                xml += "<w:tab/>"
            case "\n" where previous == "\r":
                break
            case "\u{2028}", "\u{2029}", "\n", "\r":
                flush()
                xml += "<w:br/>"
            default:
                if XMLText.isAllowed(scalar) { piece.append(scalar) } else { report.add(.controlCharacters) }
            }
            previous = scalar
        }
        flush()
        return xml
    }

    // MARK: Links

    /// Only plain web and mail addresses go into the file's list of links. Programs refuse a whole file over one
    /// address they cannot read, so everything else is written as a field, which may hold any words.
    private static func isPlainAddress(_ link: String) -> Bool {
        let lower = link.lowercased()
        guard let start = ["https://", "http://", "mailto:"].first(where: { lower.hasPrefix($0) }) else { return false }
        let rest = Array(link.utf8.dropFirst(start.utf8.count))
        let signs = Set("-._~/?#&=+,;:@!$'()*%".utf8)
        func isLetterOrDigit(_ byte: UInt8) -> Bool {
            (0x30...0x39).contains(byte) || (0x41...0x5A).contains(byte) || (0x61...0x7A).contains(byte)
        }
        guard let first = rest.first, isLetterOrDigit(first), rest.allSatisfy({ isLetterOrDigit($0) || signs.contains($0) }),
              rest.count(where: { $0 == UInt8(ascii: "#") }) <= 1 else { return false }
        if start != "mailto:" {
            // Between the slashes only a name, without a port or a user.
            let host = rest.prefix { !"/?#".utf8.contains($0) }
            let name = String(decoding: host, as: UTF8.self)
            guard host.allSatisfy({ isLetterOrDigit($0) || $0 == 0x2D || $0 == 0x2E }), !name.contains(".."), !name.hasSuffix("-"),
                  !name.contains(".-"), !name.contains("-.") else { return false }
        }
        for index in rest.indices where rest[index] == UInt8(ascii: "%") {
            guard index + 2 < rest.count, rest[(index + 1)...(index + 2)].allSatisfy({ Character(UnicodeScalar($0)).isHexDigit })
            else { return false }
        }
        return true
    }

    private mutating func beginning(_ link: ExactString, _ part: Part) -> String {
        report.add(.links)
        let address = link.string
        if Self.isPlainAddress(address) {
            let id = part == .text
                ? textLinks.id(type: "hyperlink", target: address, isExternal: true)
                : noteLinks.id(type: "hyperlink", target: address, isExternal: true)
            return "<w:hyperlink r:id=\"\(id)\" w:history=\"1\">"
        }
        var quoted = ""
        for scalar in address.unicodeScalars {
            if !XMLText.isAllowed(scalar) { report.add(.controlCharacters); continue }
            if scalar == "\\" || scalar == "\"" { quoted.unicodeScalars.append("\\") }
            quoted.unicodeScalars.append(scalar)
        }
        return "<w:r><w:fldChar w:fldCharType=\"begin\"/></w:r><w:r><w:instrText xml:space=\"preserve\"> HYPERLINK "
            + XMLText.escaped("\"\(quoted)\"") + " </w:instrText></w:r><w:r><w:fldChar w:fldCharType=\"separate\"/></w:r>"
    }

    private func closing(_ link: ExactString, _ part: Part) -> String {
        Self.isPlainAddress(link.string) ? "</w:hyperlink>" : "<w:r><w:fldChar w:fldCharType=\"end\"/></w:r>"
    }

    // MARK: Pictures

    private mutating func store(_ name: AssetName, _ data: Data) -> StoredPicture? {
        guard let ready = PictureFile.prepared(data) else {
            report.add(.missingPictures, text: name.description)
            return nil
        }
        if ready.wasConverted { report.add(.convertedPictures) }
        if ready.lostDetails { report.add(.pictureDetails) }
        let target = "media/image\(media.count + 1).\(ready.type)"
        media.append((target, ready.data))
        return StoredPicture(target: target, size: ready.size)
    }

    private mutating func drawing(_ picture: Picture, _ part: Part) -> (xml: String, number: Int)? {
        guard let file = stored[picture.asset] else { return nil }
        pictureCount += 1
        report.add(.pictures)
        let id = part == .text
            ? textLinks.id(type: "image", target: file.target, isExternal: false)
            : noteLinks.id(type: "image", target: file.target, isExternal: false)
        // As wide as the text at most, and never taller than most of a page. 12,700 units are one point.
        let scale = min(1, 432 / file.size.width, 560 / file.size.height)
        let width = max(1, Int(file.size.width * scale * 12_700)), height = max(1, Int(file.size.height * scale * 12_700))
        let placement = picture.placement.name.string
        var name = "Picture \(pictureCount)"
        if picture.placement != .inText {
            if StyleName.isPlainName(placement, limit: 40) { name += " (\(placement))" } else { report.add(.unknownStyles, text: placement) }
        }
        let words = picture.alternativeText.string
        report.add(.controlCharacters, count: words.unicodeScalars.count { !XMLText.isAllowed($0) })
        let about = "id=\"\(pictureCount)\" name=\"\(name)\"" + (words.isEmpty ? "" : " descr=\"\(XMLText.escaped(words))\"")
        let xml = "<w:r><w:drawing><wp:inline distT=\"0\" distB=\"0\" distL=\"0\" distR=\"0\">"
            + "<wp:extent cx=\"\(width)\" cy=\"\(height)\"/><wp:docPr \(about)/>"
            + "<wp:cNvGraphicFramePr><a:graphicFrameLocks noChangeAspect=\"1\"/></wp:cNvGraphicFramePr>"
            + "<a:graphic><a:graphicData uri=\"http://schemas.openxmlformats.org/drawingml/2006/picture\"><pic:pic>"
            + "<pic:nvPicPr><pic:cNvPr id=\"\(pictureCount)\" name=\"\(name)\"/><pic:cNvPicPr/></pic:nvPicPr>"
            + "<pic:blipFill><a:blip r:embed=\"\(id)\"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill>"
            + "<pic:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"\(width)\" cy=\"\(height)\"/></a:xfrm>"
            + "<a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom></pic:spPr></pic:pic></a:graphicData></a:graphic>"
            + "</wp:inline></w:drawing></w:r>"
        return (xml, pictureCount)
    }

    // MARK: The file

    private static let start = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
    private static let words = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
    private static let names = "xmlns:w=\"\(words)\""
        + " xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\""
        + " xmlns:wp=\"http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing\""
        + " xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\""
        + " xmlns:pic=\"http://schemas.openxmlformats.org/drawingml/2006/picture\""

    func finished() throws -> Data {
        var zip = ZipWriter()
        func add(_ name: String, _ xml: String) throws { try zip.add(name, Data((Self.start + xml).utf8)) }
        try add("[Content_Types].xml", contentTypes)
        try add("_rels/.rels", Self.relationships([
            ("rId1", "http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument", "word/document.xml", false),
            ("rId2", "http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties", "docProps/core.xml", false),
        ]))
        try add("docProps/core.xml", about)
        let page = options.page == .a4 ? (11906, 16838) : (12240, 15840)
        try add("word/document.xml", "<w:document \(Self.names)><w:body>\(text)<w:sectPr><w:pgSz w:w=\"\(page.0)\" w:h=\"\(page.1)\"/>"
            + "<w:pgMar w:top=\"1440\" w:right=\"1440\" w:bottom=\"1440\" w:left=\"1440\" w:header=\"720\" w:footer=\"720\" w:gutter=\"0\"/>"
            + "</w:sectPr></w:body></w:document>")
        try add("word/_rels/document.xml.rels", Self.links(textLinks))
        try add("word/styles.xml", styles)
        try add("word/settings.xml", "<w:settings \(Self.names)><w:defaultTabStop w:val=\"720\"/>"
            + "<w:footnotePr><w:footnote w:id=\"-1\"/><w:footnote w:id=\"0\"/></w:footnotePr>"
            + "<w:compat><w:compatSetting w:name=\"compatibilityMode\" w:uri=\"http://schemas.microsoft.com/office/word\" w:val=\"15\"/></w:compat>"
            + "</w:settings>")
        try add("word/footnotes.xml", "<w:footnotes \(Self.names)>"
            + "<w:footnote w:type=\"separator\" w:id=\"-1\"><w:p><w:r><w:separator/></w:r></w:p></w:footnote>"
            + "<w:footnote w:type=\"continuationSeparator\" w:id=\"0\"><w:p><w:r><w:continuationSeparator/></w:r></w:p></w:footnote>"
            + notes + "</w:footnotes>")
        if !noteLinks.entries.isEmpty { try add("word/_rels/footnotes.xml.rels", Self.links(noteLinks)) }
        for (name, data) in media { try zip.add("word/" + name, data, packed: name.hasSuffix(".bmp") || name.hasSuffix(".tiff")) }
        return zip.finished()
    }

    private static func links(_ links: Links) -> String {
        relationships(links.entries.map {
            ($0.id, "http://schemas.openxmlformats.org/officeDocument/2006/relationships/\($0.type)", $0.target, $0.isExternal)
        })
    }

    private static func relationships(_ entries: [(String, String, String, Bool)]) -> String {
        "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">"
            + entries.map { id, type, target, isExternal in
                "<Relationship Id=\"\(id)\" Type=\"\(type)\" Target=\"\(XMLText.escaped(target))\""
                    + (isExternal ? " TargetMode=\"External\"/>" : "/>")
            }.joined() + "</Relationships>"
    }

    private var contentTypes: String {
        let base = "application/vnd.openxmlformats-officedocument.wordprocessingml."
        let pictures = Set(media.compactMap { $0.name.split(separator: ".").last.map(String.init) }).sorted()
        var xml = "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\">"
        xml += "<Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/>"
        xml += "<Default Extension=\"xml\" ContentType=\"application/xml\"/>"
        for type in pictures {
            xml += "<Default Extension=\"\(type)\" ContentType=\"\(PictureFile.shownByWord[type] ?? "image/png")\"/>"
        }
        xml += "<Override PartName=\"/word/document.xml\" ContentType=\"\(base)document.main+xml\"/>"
        for part in ["styles", "settings", "footnotes"] {
            xml += "<Override PartName=\"/word/\(part).xml\" ContentType=\"\(base)\(part)+xml\"/>"
        }
        return xml + "<Override PartName=\"/docProps/core.xml\" ContentType=\"application/vnd.openxmlformats-package.core-properties+xml\"/></Types>"
    }

    /// Title, author and language, as the author entered them in the project. Nothing about this Mac, its owner,
    /// the time or the app.
    private var about: String {
        var xml = "<cp:coreProperties xmlns:cp=\"http://schemas.openxmlformats.org/package/2006/metadata/core-properties\""
            + " xmlns:dc=\"http://purl.org/dc/elements/1.1/\">"
        if !project.title.isEmpty { xml += "<dc:title>\(XMLText.escaped(project.title.string))</dc:title>" }
        if !project.author.isEmpty { xml += "<dc:creator>\(XMLText.escaped(project.author.string))</dc:creator>" }
        return xml + "<dc:language>\(XMLText.escaped(project.language.name.string))</dc:language></cp:coreProperties>"
    }

    /// None of these may set bold, italic and the like, or an import could not tell them from the author's own.
    private var styles: String {
        func style(
            _ name: String, id: String? = nil, basedOn: String? = "Normal", next: String? = nil, isCustom: Bool = false,
            paragraph: String = "", run: String = ""
        ) -> String {
            let custom = isCustom ? " w:customStyle=\"1\"" : ""
            var xml = "<w:style w:type=\"paragraph\"\(custom) w:styleId=\"\(id ?? StyleName.identifier(name))\">"
            xml += "<w:name w:val=\"\(name)\"/>"
            if let basedOn { xml += "<w:basedOn w:val=\"\(basedOn)\"/>" }
            if let next { xml += "<w:next w:val=\"\(next)\"/>" }
            xml += "<w:qFormat/>"
            if !paragraph.isEmpty { xml += "<w:pPr>\(paragraph)</w:pPr>" }
            if !run.isEmpty { xml += "<w:rPr>\(run)</w:rPr>" }
            return xml + "</w:style>"
        }
        let centered = "<w:ind w:firstLine=\"0\"/><w:jc w:val=\"center\"/>"
        func size(_ halfPoints: Int) -> String { "<w:sz w:val=\"\(halfPoints)\"/><w:szCs w:val=\"\(halfPoints)\"/>" }
        var xml = "<w:styles \(Self.names)><w:docDefaults><w:rPrDefault><w:rPr>"
            + "<w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\" w:eastAsia=\"Times New Roman\" w:cs=\"Times New Roman\"/>"
            + size(24) + language(project.language) + "</w:rPr></w:rPrDefault><w:pPrDefault/></w:docDefaults>"
        xml += "<w:style w:type=\"paragraph\" w:default=\"1\" w:styleId=\"Normal\"><w:name w:val=\"Normal\"/><w:qFormat/>"
            + "<w:pPr><w:spacing w:line=\"360\" w:lineRule=\"auto\"/><w:ind w:firstLine=\"432\"/></w:pPr></w:style>"
        xml += "<w:style w:type=\"character\" w:default=\"1\" w:styleId=\"DefaultParagraphFont\"><w:name w:val=\"Default Paragraph Font\"/></w:style>"
        for level in 1...9 {
            let sizes = [40, 32, 28, 26, 24, 24, 24, 24, 24]
            xml += style(
                "heading \(level)", id: "Heading\(level)", next: "Normal",
                paragraph: "<w:keepNext/><w:spacing w:before=\"480\" w:after=\"240\" w:line=\"240\" w:lineRule=\"auto\"/>"
                    + "<w:ind w:firstLine=\"0\"/><w:outlineLvl w:val=\"\(level - 1)\"/>",
                run: size(sizes[level - 1])
            )
        }
        xml += style("Title", next: "Normal", paragraph: "<w:spacing w:before=\"2880\" w:after=\"240\" w:line=\"240\" w:lineRule=\"auto\"/>" + centered, run: size(56))
        xml += style("Subtitle", next: "Normal", paragraph: centered, run: size(28))
        xml += style("caption", id: "Caption", next: "Normal", paragraph: "<w:spacing w:after=\"240\" w:line=\"240\" w:lineRule=\"auto\"/>" + centered, run: size(20))
        xml += style("footnote text", id: "FootnoteText", paragraph: "<w:spacing w:line=\"240\" w:lineRule=\"auto\"/><w:ind w:firstLine=\"0\"/>", run: size(20))
        xml += style(StyleName.sceneBreak, next: "Normal", isCustom: true, paragraph: "<w:spacing w:before=\"240\" w:after=\"240\"/>" + centered)
        xml += style(StyleName.sceneTitle, next: "Normal", isCustom: true, paragraph: "<w:keepNext/><w:spacing w:before=\"240\" w:after=\"120\"/><w:ind w:firstLine=\"0\"/>", run: size(24))
        xml += style(StyleName.privateNote, isCustom: true, paragraph: "<w:ind w:firstLine=\"0\"/>", run: "<w:color w:val=\"6E6E73\"/>")
        xml += style(StyleName.privateDecision, isCustom: true, paragraph: "<w:ind w:firstLine=\"0\"/>", run: "<w:color w:val=\"6E6E73\"/>")
        let inset = "<w:ind w:left=\"720\" w:right=\"720\" w:firstLine=\"0\"/>"
        let looks = [
            "Quote": inset, "Epigraph": inset, "Letter": "<w:ind w:left=\"432\" w:firstLine=\"0\"/>",
            "Verse": "<w:ind w:left=\"720\" w:firstLine=\"0\"/>", "Cue": "<w:keepNext/><w:ind w:left=\"3168\" w:firstLine=\"0\"/>",
            "Dialogue": "<w:ind w:left=\"1440\" w:right=\"1440\" w:firstLine=\"0\"/>",
            "Parenthetical": "<w:ind w:left=\"2304\" w:right=\"2304\" w:firstLine=\"0\"/>",
            "Transition": "<w:ind w:firstLine=\"0\"/><w:jc w:val=\"right\"/>",
        ]
        for name in usedKinds.sorted() {
            xml += style(name, isCustom: name != "Quote", paragraph: looks[name] ?? "<w:ind w:firstLine=\"0\"/>")
        }
        xml += "<w:style w:type=\"character\" w:styleId=\"FootnoteReference\"><w:name w:val=\"footnote reference\"/>"
            + "<w:basedOn w:val=\"DefaultParagraphFont\"/><w:rPr><w:vertAlign w:val=\"superscript\"/></w:rPr></w:style>"
        xml += "<w:style w:type=\"character\" w:styleId=\"Hyperlink\"><w:name w:val=\"Hyperlink\"/>"
            + "<w:basedOn w:val=\"DefaultParagraphFont\"/><w:rPr><w:color w:val=\"0563C1\"/><w:u w:val=\"single\"/></w:rPr></w:style>"
        if hasQuotationMarks {
            xml += "<w:style w:type=\"character\" w:customStyle=\"1\" w:styleId=\"\(StyleName.identifier(StyleName.quotationMark))\">"
                + "<w:name w:val=\"\(StyleName.quotationMark)\"/><w:basedOn w:val=\"DefaultParagraphFont\"/></w:style>"
        }
        return xml + "</w:styles>"
    }
}

extension OutlineNode {
    fileprivate var count: Int { children.reduce(1) { $0 + $1.count } }
}

extension TextBlock {
    /// The same paragraph, naming the language it had from what was around it.
    fileprivate func speaking(in language: LanguageTag) -> TextBlock {
        var copy = self
        copy.header.language = copy.header.language ?? language
        return copy
    }
}

extension Project {
    /// Pictures inside notes and captions as well.
    fileprivate var nestedPictures: Set<AssetName> {
        var found: Set<AssetName> = []
        func look(_ blocks: [TextBlock]) {
            for inline in blocks.flatMap(\.inlines) {
                switch inline {
                case .picture(let picture):
                    found.insert(picture.asset)
                    look(picture.caption)
                case .footnote(let note): look(note.content)
                case .text, .unknown: break
                }
            }
        }
        for section in sections.values { look(section.blocks) }
        return found
    }
}
