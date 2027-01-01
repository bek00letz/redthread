import Foundation
import ProjectFile
import ProjectModel

/// Turns the text of a Word file into drafts, and writes down everything that does not fit.
///
/// The rule for every element here: it is kept, or it is reported. What this code does not know is reported too,
/// with any words in it, so a new kind of element can never disappear unnoticed. `Leftovers` checks that afterwards.
final class BodyReader {
    /// What the words are for.
    enum Purpose {
        /// A book. Tables and text boxes stay in the report, where the author can read them.
        case book
        /// Something pasted, which has no report to read. Their words come along as ordinary paragraphs.
        case passage
    }

    /// One flow of paragraphs: the text itself, or the inside of a note.
    final class Flow {
        var paragraphs: [DraftParagraph] = []
        /// Words of a paragraph whose end was deleted or that is a drop cap. They belong to the next one.
        var carried: DraftBlock?
        var startsPage = false
        var marks: [Mark] = []
    }

    /// Where the reader is, as far as the words there are concerned.
    private struct Setting {
        var links: [String: WordArchive.Link]
        var link: String?
        var style: StyleSheet.Resolved
        /// A heading or a quote looks the way it does as a whole. Only what differs from that was the author's.
        var looksSpecial = false
    }

    private struct Field {
        enum Kind: Equatable { case code, link(String), contents, other }
        var instruction = ""
        var kind = Kind.code
        /// What a drop-down field shows. The file says it beside the text, not in it.
        var choice: String?
        var hasWords = false
    }

    let archive: WordArchive
    private let styles: StyleSheet
    private let purpose: Purpose
    private var notes: [String: XMLNode] = [:]
    private var endnotes: [String: XMLNode] = [:]
    private var comments: [String: XMLNode] = [:]
    private var usedNotes: Set<String> = []
    private var usedEndnotes: Set<String> = []
    private var commentPlaces: [String: WordReport.Place] = [:]
    private var noteLinks: [String: [String: WordArchive.Link]] = [:]
    private var fields: [Field] = []
    private var contentsText = ""
    private var isInNote = false
    private var languages: [String: LanguageTag?] = [:]
    private var pictureNames: [String: PictureResult] = [:]

    let body = Flow()
    private(set) var report = WordReport()
    private(set) var pictures: [AssetName: Data] = [:]
    /// Words of attributes that are in the book or in the report now.
    private var taken: Set<String> = []
    /// Text boxes of the paragraph being read. They follow it as paragraphs of their own.
    private var boxes: [[XMLNode]] = []
    /// The parts of the file besides its text that hold words.
    private let margins: [XMLNode]

    init(archive: WordArchive, styles: StyleSheet, notes: XMLNode?, endnotes: XMLNode?, comments: XMLNode?,
         noteLinks: [String: WordArchive.Link], endnoteLinks: [String: WordArchive.Link], purpose: Purpose = .book) {
        self.archive = archive
        self.styles = styles
        self.purpose = purpose
        margins = [notes, endnotes, comments].compactMap { $0 }
        self.noteLinks = ["w:footnote": noteLinks, "w:endnote": endnoteLinks]
        func index(_ root: XMLNode?, _ name: String) -> [String: XMLNode] {
            var found: [String: XMLNode] = [:]
            for node in root?.children ?? [] where node.name == name {
                // The lines drawn above notes are kept in the same list.
                if let type = node["w:type"], type != "normal" { continue }
                if let id = node["w:id"], found[id] == nil { found[id] = node }
            }
            return found
        }
        self.notes = index(notes, "w:footnote")
        self.endnotes = index(endnotes, "w:endnote")
        self.comments = index(comments, "w:comment")
    }

    private var place: WordReport.Place {
        WordReport.Place(paragraph: body.paragraphs.count, isInNote: isInNote)
    }
    /// For things that stand between paragraphs.
    private var placeAfter: WordReport.Place {
        WordReport.Place(paragraph: max(0, body.paragraphs.count - 1), isInNote: isInNote)
    }

    // MARK: Blocks

    /// Reads one element of the text itself, and then looks for words in it that nobody asked for.
    func readTop(_ node: XMLNode, links: [String: WordArchive.Link]) throws {
        let place = place
        try readBlock(node, into: body, links: links)
        settle(node, at: place)
    }

    /// Whatever kind of thing it is, known or not: its words are in the book by now, or they go into the report.
    func settle(_ node: XMLNode, at place: WordReport.Place? = nil) {
        let left = Leftovers.words(in: node, taken: taken)
        if !left.isEmpty { report.add(.unrecognised, at: place, text: left.joined(separator: " ")) }
    }

    /// Reads one element that stands on its own: a paragraph, a table, or something holding them.
    func readBlock(_ node: XMLNode, into flow: Flow, links: [String: WordArchive.Link]) throws {
        switch node.name {
        case "w:p":
            // A note is read in the middle of the paragraph around it.
            let outer = boxes
            boxes = []
            try readParagraph(node, into: flow, links: links)
            let own = boxes
            boxes = outer
            for box in own { for child in box { try readBlock(child, into: flow, links: links) } }
        case "w:tbl":
            endContents()
            if purpose == .passage { return try readCells(node, into: flow, links: links) }
            report.add(.tables, at: placeAfter, text: words(in: node))
        case "w:sdt":
            if node.first("w:sdtPr")?.first("w:docPartObj")?.first("w:docPartGallery")?["w:val"] == "Table of Contents" {
                report.add(.tableOfContents, at: placeAfter, text: words(in: node))
                return
            }
            if node.first("w:sdtPr")?.first("w:showingPlcHdr")?.isOn == true {
                report.add(.placeholders, at: placeAfter, text: words(in: node))
                return
            }
            reportChoices(node, at: placeAfter)
            for child in node.first("w:sdtContent")?.children ?? [] { try readBlock(child, into: flow, links: links) }
        case "w:customXml", "w:ins", "w:moveTo", "w:smartTag":
            count(node)
            for child in node.children { try readBlock(child, into: flow, links: links) }
        case "w:del":
            count(node, words: words(in: node, deleted: true))
        case "w:moveFrom":
            count(node)
        case "m:oMathPara", "m:oMath":
            report.add(.equations, at: placeAfter, text: words(in: node))
        case "mc:AlternateContent":
            for child in chosen(node)?.children ?? [] { try readBlock(child, into: flow, links: links) }
        case "w:bookmarkStart":
            if let mark = mark(node) { flow.marks.append(mark) }
        case "w:commentRangeStart":
            if let id = node["w:id"], commentPlaces[id] == nil { commentPlaces[id] = place }
        case "w:sectPr":
            break
        case "w:altChunk":
            try readInserted(node, into: flow, links: links)
        case "w:subDoc":
            report.add(.embeddedObjects, at: placeAfter, text: node["r:id"].flatMap { links[$0]?.target } ?? "")
        default:
            skipped(node, at: placeAfter)
        }
    }

    /// The cells of a table one after the other, row by row.
    private func readCells(_ node: XMLNode, into flow: Flow, links: [String: WordArchive.Link]) throws {
        for child in node.children {
            switch child.name {
            case "w:tr", "w:tc", "w:sdt", "w:sdtContent", "w:customXml", "w:ins", "w:moveTo": try readCells(child, into: flow, links: links)
            case "w:tblPr", "w:tblGrid", "w:trPr", "w:tcPr", "w:tblPrEx", "w:sdtPr", "w:sdtEndPr", "w:customXmlPr": break
            default: try readBlock(child, into: flow, links: links)
            }
        }
    }

    /// Another file whose text Word shows at this place. It is read by whoever reads such files.
    private func readInserted(_ node: XMLNode, into flow: Flow, links: [String: WordArchive.Link]) throws {
        endContents()
        guard let link = node["r:id"].flatMap({ links[$0] }), !link.isExternal else {
            report.add(.embeddedObjects, at: placeAfter, text: node["r:id"].flatMap { links[$0]?.target } ?? "")
            return
        }
        guard let inside = InsertedFile.read(WordArchive.resolve(link.target, from: archive.mainPart), in: archive) else {
            report.add(.embeddedObjects, at: placeAfter, text: Self.fileName(link.target))
            return
        }
        report.add(.insertedFiles, at: placeAfter, text: Self.fileName(link.target))
        report.add(inside.report, from: flow === body ? body.paragraphs.count : placeAfter.paragraph)
        pictures.merge(inside.pictures) { own, _ in own }
        flow.paragraphs += inside.paragraphs
    }

    private static func fileName(_ target: String) -> String { target.split(separator: "/").last.map(String.init) ?? target }

    /// The choices of a form field that are not the one it shows.
    private func reportChoices(_ control: XMLNode, at place: WordReport.Place) {
        guard let settings = control.first("w:sdtPr"), let list = settings.first("w:dropDownList") ?? settings.first("w:comboBox") else { return }
        let shown = control.first("w:sdtContent")?.all("w:t").map(\.text).joined() ?? ""
        var others: [String] = []
        for item in list.children where item.name == "w:listItem" {
            let words = item["w:displayText"] ?? item["w:value"] ?? ""
            for name in ["w:displayText", "w:value"] { take(item[name]) }
            if !words.isEmpty, words != shown { others.append(words) }
        }
        if !others.isEmpty { report.add(.fieldChoices, at: place, text: others.joined(separator: ", ")) }
    }

    private func take(_ words: String?) { if let words, !words.isEmpty { taken.insert(Leftovers.bare(words)) } }

    private func mark(_ node: XMLNode) -> Mark? {
        styles.isOurs ? node["w:name"].flatMap { Mark($0) } : nil
    }

    private func readParagraph(_ node: XMLNode, into flow: Flow, links: [String: WordArchive.Link]) throws {
        let properties = node.first("w:pPr")
        let style = styles.paragraph(properties?.first("w:pStyle")?["w:val"])
        let own = ParagraphFormat(properties)
        let format = own.over(style.paragraph).over(styles.defaultParagraphs)
        let end = properties?.first("w:rPr")
        let startsInContents = isInContents

        var paragraph = DraftParagraph()
        paragraph.role = style.role
        paragraph.styleName = style.name
        // Said on the paragraph itself, this counts more than its style.
        paragraph.levelFrom = style.levelFrom
        let onItself = "on the paragraph, " + style.name
        if let level = own.headingLevel, case .plain = style.role, level > 0, !styles.ignored.contains(onItself) {
            paragraph.role = .heading(level)
            paragraph.levelFrom = onItself
        }
        if own.headingLevel == 0, case .heading = style.role { (paragraph.role, paragraph.levelFrom) = (.plain, nil) }
        paragraph.startsPage = flow.startsPage || format.startsPage == true
        paragraph.marks = flow.marks
        flow.startsPage = false
        flow.marks = []

        if case .contents = paragraph.role {
            // Its field may begin or end here, so it is still read, and only then set aside.
            let text = words(in: node)
            contentsText += text.isEmpty ? "" : text + "\n"
            followFields(in: node)
            flow.marks = paragraph.marks
            flow.startsPage = paragraph.startsPage
            return
        }
        if case .heading = paragraph.role, isInContents { closeContents() }

        if case .heading(let level) = paragraph.role { paragraph.headingLevel = level }
        let setting = Setting(links: links, link: nil, style: style, looksSpecial: paragraph.role != .plain)

        var block = flow.carried ?? DraftBlock()
        flow.carried = nil
        block.language = language(RunFormat(end).over(style.run).over(styles.defaults), of: "")
        let line = Line(block: block)
        try readInside(node, setting, line)
        block = line.block
        closeFields()

        if end?.first("w:rPrChange") != nil || properties?.first("w:pPrChange") != nil {
            report.add(.trackedFormatting, at: place)
        }
        if end?.first("w:ins") != nil { report.add(.trackedInsertions, at: place) }
        if end?.first("w:moveTo") != nil { report.add(.trackedMoves, at: place) }

        // A break in the middle begins a new page with the words after it.
        paragraph.marks += line.marks
        for piece in line.finished {
            if !piece.inlines.isEmpty {
                var before = paragraph
                before.block = piece
                finish(before, format: format, own: own, isRule: false, in: flow)
                paragraph.marks = []
            }
            paragraph.startsPage = true
        }
        paragraph.block = block
        let endsInBreak = !line.finished.isEmpty && block.inlines.isEmpty

        if let section = properties?.first("w:sectPr") {
            let type = section.first("w:type")?["w:val"] ?? "nextPage"
            if type != "continuous", type != "nextColumn" { flow.startsPage = true }
        }
        if endsInBreak {
            // The break was the last thing in the paragraph, so it is about the next one.
            flow.startsPage = true
            flow.marks = paragraph.marks
            return
        }
        // Without its end, a paragraph runs on into the next.
        if end?.first("w:del") != nil || end?.first("w:moveFrom") != nil {
            if end?.first("w:del") != nil, !block.inlines.isEmpty { report.add(.deletedText, at: place, text: "¶") }
            carry(paragraph, in: flow)
            return
        }
        if own.isDropCap {
            report.add(.dropCaps, at: place)
            carry(paragraph, in: flow)
            return
        }
        // Lines that only held a table of contents, or part of one, leave nothing behind.
        if block.inlines.isEmpty, startsInContents || isInContents || line.touchedContents {
            flow.marks = paragraph.marks
            flow.startsPage = flow.startsPage || paragraph.startsPage
            if !isInContents { endContents() }
            return
        }
        if !isInContents { endContents() }

        finish(paragraph, format: format, own: own, isRule: line.isRule, in: flow)
    }

    /// Settles a paragraph and the empty lines in it, and puts them where they belong.
    private func finish(_ paragraph: DraftParagraph, format: ParagraphFormat, own: ParagraphFormat, isRule: Bool, in flow: Flow) {
        var paragraph = paragraph
        paragraph.isOnePiece = paragraph.role != .plain || format.isListItem == true || format.isSetIn
        // Files made here say exactly what they mean. A note is small and stays as it is.
        let isWhole = styles.isOurs || flow !== body || paragraph.role == .caption
        let pieces = isWhole ? [paragraph] : paragraph.withEmptyLinesApart
        var own = own
        if pieces.count > 1 { own.hasLineBelow = false }
        for var piece in pieces {
            describe(&piece, format: format, own: own, isRule: isRule && pieces.count == 1)
            append(piece, to: flow)
        }
    }

    /// Puts a finished paragraph where it belongs: a caption with its picture, everything else in the text.
    private func append(_ paragraph: DraftParagraph, to flow: Flow) {
        if case .caption = paragraph.role, var last = flow.paragraphs.last {
            let number = paragraph.marks.lazy.compactMap { mark -> Int? in
                if case .caption(let number) = mark { number } else { nil }
            }.first
            if last.block.addCaption(paragraph.block, picture: number) {
                flow.paragraphs[flow.paragraphs.count - 1] = last
                report.add(.captions, at: placeAfter)
                return
            }
        }
        flow.paragraphs.append(paragraph)
    }

    private func carry(_ paragraph: DraftParagraph, in flow: Flow) {
        flow.carried = paragraph.block
        flow.startsPage = flow.startsPage || paragraph.startsPage
        flow.marks = paragraph.marks
    }

    /// Settles what kind of paragraph it is and reports the looks that do not come along.
    private func describe(
        _ paragraph: inout DraftParagraph, format: ParagraphFormat, own: ParagraphFormat, isRule: Bool
    ) {
        let isBlank = paragraph.block.isBlank
        paragraph.isRule = isBlank && (isRule || own.hasLineBelow)
        switch paragraph.role {
        case .block(let kind):
            paragraph.block.kind = kind
            if !isBlank { report.add(.quotes, at: place) }
        case .heading:
            if !isBlank { report.add(.headings, at: place) }
            if format.isListItem == true {
                paragraph.hasAutomaticNumber = true
                report.add(.headingNumbers, at: place, text: paragraph.block.plain)
            }
        case .plain:
            guard !isBlank else { break }
            if format.isSetIn, format.isListItem != true {
                paragraph.block.kind = .quote
                report.add(.indentedQuotes, at: place)
            } else if let alignment = format.alignment, ["center", "right", "end"].contains(alignment),
                      !Ornament.isOne(paragraph.block.plain) {
                report.add(.alignment, at: place)
            }
        default: break
        }
        if format.isListItem == true, !isBlank {
            if case .heading = paragraph.role {} else { report.add(.listNumbers, at: place) }
        }
        guard !isBlank else { return }
        report.add(.paragraphs)
        var hasEmphasis = false, hasMarks = false, hasBreaks = false, isLooking = own.hasOwnLook
        for case .text(let run) in paragraph.block.inlines {
            if !run.styles.isDisjoint(with: [.strong, .emphasis]) { hasEmphasis = true }
            if !run.styles.subtracting([.strong, .emphasis]).isEmpty { hasMarks = true }
            if run.text.contains("\u{2028}") { hasBreaks = true }
        }
        if ownLook { isLooking = true }
        ownLook = false
        if hasEmphasis { report.add(.emphasis, at: place) }
        if hasMarks { report.add(.otherMarks, at: place) }
        if hasBreaks { report.add(.lineBreaks, at: place) }
        if isLooking { report.add(.appearance, at: place) }
        if Direction.startsRightToLeft(paragraph.block.plain.unicodeScalars) { report.add(.rightToLeft, at: place) }
    }

    /// Set while reading runs that have fonts or sizes of their own.
    private var ownLook = false

    // MARK: Inside a paragraph

    /// The paragraph being read, cut where a new page begins.
    private final class Line {
        var block: DraftBlock
        var finished: [DraftBlock] = []
        var marks: [Mark] = []
        var isRule = false
        var touchedContents = false
        /// The number at the start of a note was just read. Word puts one space after it.
        var isAfterNumber = false
        /// A note was read that shows a mark of its own, which follows it as text.
        var skipsMark = false

        init(block: DraftBlock) { self.block = block }

        func breakPage() {
            var rest = DraftBlock()
            rest.language = block.language
            finished.append(block)
            block = rest
        }
    }

    private func readInside(_ node: XMLNode, _ setting: Setting, _ line: Line) throws {
        for child in node.children { try readPiece(child, setting, line) }
    }

    private func readPiece(_ node: XMLNode, _ setting: Setting, _ line: Line) throws {
        switch node.name {
        case "w:r":
            try readRun(node, setting, line)
        case "w:pPr", "w:sdtPr", "w:sdtEndPr", "w:smartTagPr", "w:customXmlPr", "w:proofErr", "w:bookmarkEnd",
             "w:commentRangeEnd", "w:permStart", "w:permEnd", "w:moveFromRangeStart", "w:moveFromRangeEnd",
             "w:moveToRangeStart", "w:moveToRangeEnd", "w:customXmlInsRangeStart", "w:customXmlInsRangeEnd",
             "w:customXmlDelRangeStart", "w:customXmlDelRangeEnd", "w:customXmlMoveFromRangeStart",
             "w:customXmlMoveFromRangeEnd", "w:customXmlMoveToRangeStart", "w:customXmlMoveToRangeEnd":
            break
        case "w:bookmarkStart":
            if let mark = mark(node) { line.marks.append(mark) }
        case "w:commentRangeStart":
            if let id = node["w:id"], commentPlaces[id] == nil { commentPlaces[id] = place }
        case "w:hyperlink":
            var inner = setting
            if let id = node["r:id"], let link = setting.links[id] {
                inner.link = link.target + (node["w:anchor"].map { "#" + $0 } ?? "")
                take(node["w:tooltip"])
                report.add(.links, at: place, text: (inner.link ?? "") + (node["w:tooltip"].map { $0.isEmpty ? "" : " (\($0))" } ?? ""))
            } else if node["w:anchor"] != nil {
                // Lines of a table of contents are such links too, and go with it.
                if !isInContents { report.add(.internalLinks, at: place, text: words(in: node)) }
            }
            try readInside(node, inner, line)
        case "w:fldSimple":
            let kind = fieldKind(node["w:instr"] ?? "")
            fields.append(Field(instruction: node["w:instr"] ?? "", kind: kind))
            noteField(kind, node["w:instr"] ?? "")
            try readInside(node, setting, line)
            _ = fields.popLast()
        case "w:ins", "w:moveTo":
            count(node)
            try readInside(node, setting, line)
        case "w:del":
            count(node, words: words(in: node, deleted: true))
        case "w:moveFrom":
            count(node)
        case "w:sdt":
            if node.first("w:sdtPr")?.first("w:showingPlcHdr")?.isOn == true {
                report.add(.placeholders, at: place, text: words(in: node))
            } else if let content = node.first("w:sdtContent") {
                reportChoices(node, at: place)
                try readInside(content, setting, line)
            }
        case "w:smartTag", "w:customXml", "w:dir", "w:bdo":
            try readInside(node, setting, line)
        case "m:oMath", "m:oMathPara":
            let words = words(in: node)
            if purpose == .passage { line.block.append(DraftText(text: words)) } else { report.add(.equations, at: place, text: words) }
        case "mc:AlternateContent":
            if let choice = chosen(node) { try readInside(choice, setting, line) }
        case "w:subDoc":
            report.add(.embeddedObjects, at: place)
        default:
            skipped(node, at: place)
        }
    }

    private func readRun(_ node: XMLNode, _ setting: Setting, _ line: Line) throws {
        let properties = node.first("w:rPr")
        let direct = RunFormat(properties)
        let character = styles.character(properties?.first("w:rStyle")?["w:val"])
        // The app shows these around every quote and every aside. In a paragraph that is one no longer, they are the author's.
        let isAside = setting.style.role == .block(.parenthetical)
        var isQuotationMark = styles.isQuotationMark(properties?.first("w:rStyle")?["w:val"]) && (isAside || setting.style.role == .block(.quote))
        if properties?.first("w:rPrChange") != nil { report.add(.trackedFormatting, at: place) }
        var text = ""

        func flush() {
            if isQuotationMark {
                // Words typed right beside a mark in Word take on its style. They stay.
                text = isAside ? ProjectForm.removingBracket(from: text) : QuotationMarks.removingMark(from: text)
                isQuotationMark = false
            }
            guard !text.isEmpty else { return }
            add(text, direct, character, setting, line)
            text = ""
        }

        for child in node.children {
            switch child.name {
            case "w:t":
                // A line end inside the file is not one in the text.
                text += child.text.contains(where: \.isNewline)
                    ? String(child.text.map { $0 == "\n" || $0 == "\r" || $0 == "\r\n" ? " " : $0 }) : child.text
            case "w:tab", "w:ptab": text += "\t"
            case "w:cr": text += "\u{2028}"
            case "w:noBreakHyphen": text += "\u{2011}"
            case "w:softHyphen": text += "\u{AD}"
            case "w:br":
                switch child["w:type"] {
                case "page":
                    flush()
                    if !isInCode { line.breakPage() }
                case "column": break
                default: text += "\u{2028}"
                }
            case "w:sym":
                text += symbol(child)
            case "w:instrText":
                if let last = fields.indices.last, fields[last].kind == .code { fields[last].instruction += child.text }
            case "w:fldChar":
                flush()
                followField(child["w:fldCharType"], line)
                if let form = child.first("w:ffData") { readForm(form) }
            case "w:footnoteReference", "w:endnoteReference":
                flush()
                try readNote(child, line)
                line.skipsMark = child["w:customMarkFollows"].map { $0 != "0" && $0 != "false" } ?? false
            case "w:footnoteRef", "w:endnoteRef":
                line.isAfterNumber = true
            case "w:commentReference":
                if let id = child["w:id"], commentPlaces[id] == nil { commentPlaces[id] = place }
            case "w:drawing", "w:pict":
                flush()
                try readDrawing(child, setting, line)
            case "w:object":
                flush()
                let object = child.all("o:OLEObject").first
                if let part = object?["r:id"].flatMap({ setting.links[$0] }), !part.isExternal {
                    archive.pass(WordArchive.resolve(part.target, from: archive.mainPart))
                }
                report.add(.embeddedObjects, at: place, text: object?["ProgID"] ?? "")
                readBoxes(child)
            case "mc:AlternateContent":
                flush()
                guard let choice = chosen(child) else { break }
                for inner in choice.children {
                    if inner.name == "w:drawing" || inner.name == "w:pict" {
                        try readDrawing(inner, setting, line)
                    } else {
                        skipped(inner, at: place)
                    }
                }
            case "w:ruby":
                flush()
                if let aid = child.first("w:rt") { report.add(.readingAids, at: place, text: words(in: aid)) }
                if let base = child.first("w:rubyBase") { try readInside(base, setting, line) }
            case "w:delText":
                report.add(.deletedText, at: place, text: child.text)
            case "w:rPr", "w:lastRenderedPageBreak", "w:annotationRef", "w:separator", "w:continuationSeparator",
                 "w:delInstrText":
                break
            case "w:pgNum", "w:dayShort", "w:dayLong", "w:monthShort", "w:monthLong", "w:yearShort", "w:yearLong":
                report.add(.fields, at: place)
            default:
                skipped(child, at: place)
            }
        }
        flush()
        line.skipsMark = false
    }

    /// Decides what the words of a run look like and puts them where they belong.
    private func add(
        _ raw: String, _ direct: RunFormat, _ character: RunFormat, _ setting: Setting, _ line: Line
    ) {
        var text = raw
        if isInContents {
            contentsText += text
            line.touchedContents = true
            return
        }
        for index in fields.indices { fields[index].hasWords = true }
        if isInCode {
            // Words can only be here if the field was put together in an unusual way.
            report.add(.unrecognised, at: place, text: text)
            return
        }
        if line.skipsMark {
            line.skipsMark = false
            report.add(.noteMarks, at: place, text: text)
            return
        }
        if line.isAfterNumber {
            line.isAfterNumber = false
            if text.first == " " || text.first == "\t" { text.removeFirst() }
            if text.isEmpty { return }
        }
        let style = setting.style.run, defaults = styles.defaults
        let look = direct.over(character).over(style).over(defaults)
        // Word's rule: said by both the paragraph's and the character style, such a property cancels out.
        func shown(_ key: KeyPath<RunFormat, Bool?>) -> Bool {
            direct[keyPath: key]
                ?? ((style[keyPath: key] ?? false) != (character[keyPath: key] ?? false) || defaults[keyPath: key] ?? false)
        }
        // A font can be italic or bold by itself, also where the file says that the text is not.
        func face(_ format: RunFormat) -> Typeface {
            Typeface(format.isRightToLeft == true ? format.fontComplex ?? format.font : format.font)
        }
        func marked(_ key: KeyPath<RunFormat, Bool?>, or isInFace: KeyPath<Typeface, Bool>? = nil) -> Bool {
            let own = shown(key) || isInFace.map { face(look)[keyPath: $0] } ?? false
            let usual = style[keyPath: key] ?? false || defaults[keyPath: key] ?? false
                || isInFace.map { face(style.over(defaults))[keyPath: $0] } ?? false
            return own != (setting.looksSpecial && usual)
        }
        if shown(\.hidden) {
            report.add(.hiddenText, at: place, text: text)
            return
        }
        let isComplex = look.isRightToLeft == true
        var run = DraftText(text: text)
        if isComplex, direct.boldComplex ?? character.boldComplex ?? style.boldComplex != nil {
            if marked(\.boldComplex, or: \.isBold) { run.styles.insert(.strong) }
        } else if marked(\.bold, or: \.isBold) { run.styles.insert(.strong) }
        if isComplex, direct.italicComplex ?? character.italicComplex ?? style.italicComplex != nil {
            if marked(\.italicComplex, or: \.isItalic) { run.styles.insert(.emphasis) }
        } else if marked(\.italic, or: \.isItalic) { run.styles.insert(.emphasis) }
        if marked(\.smallCapitals) { run.styles.insert(.smallCaps) }
        if marked(\.strike) || marked(\.doubleStrike) { run.styles.insert(.strikethrough) }

        run.link = setting.link
        for field in fields { if case .link(let target) = field.kind { run.link = target } }
        // Links are underlined by custom. Only in our own files is it known that the author asked for it.
        let isUnderlined = look.underline == true
            && !(setting.looksSpecial && direct.underline == nil && style.underline == true)
        let hasUnderline = run.link == nil ? isUnderlined : styles.isOurs && direct.underline == true
        if hasUnderline { run.styles.insert(.underline) }
        switch look.position {
        case "superscript": run.styles.insert(.superscript)
        case "subscript": run.styles.insert(.subscript)
        default: break
        }
        run.language = language(look, of: text)
        if !styles.isOurs, !text.unicodeScalars.contains(where: \.properties.isAlphabetic) {
            // Word marks spaces and signs with whatever keyboard was active. That means nothing.
            if case .text(let last)? = line.block.inlines.last { run.language = last.language }
        }

        let isVisible = !text.allSatisfy(\.isWhitespace)
        if isVisible {
            if marked(\.capitals) { report.add(.capitals, at: place, text: text) }
            let plain: Set<String> = ["none", "auto", "ffffff", "white"]
            if let highlight = direct.highlight ?? character.highlight, !plain.contains(highlight) {
                addPassage(.highlights, text)
            }
            if let colour = direct.colour ?? character.colour, run.link == nil,
               !["auto", "000000", "windowtext"].contains(colour) { addPassage(.colours, text) }
            if direct.hasOwnLook { ownLook = true }
        }
        line.block.append(run)
    }

    /// Word cuts text into runs for reasons of its own, so neighbours count as one passage.
    private var lastPassage: [WordReport.Subject: Int] = [:]
    private func addPassage(_ subject: WordReport.Subject, _ text: String) {
        let paragraph = body.paragraphs.count
        if lastPassage[subject] == paragraph {
            report.extendLast(subject, with: text)
        } else {
            lastPassage[subject] = paragraph
            report.add(subject, at: place, text: text)
        }
    }

    /// Some of the most used signs of Wingdings and Symbol, which Word inserts by itself for "-->" or ":-)".
    private static let signs: [String: String] = [
        "wingdings F0E0": "→", "wingdings F0DF": "←", "wingdings F0E8": "➔", "wingdings F04A": "☺",
        "wingdings F04B": "😐", "wingdings F04C": "☹", "wingdings F0FC": "✓", "wingdings F0A7": "▪",
        "symbol F0B7": "•", "symbol F0AE": "→", "symbol F0AC": "←", "symbol F02D": "−",
    ]

    private func symbol(_ node: XMLNode) -> String {
        let font = node["w:font"] ?? "", code = (node["w:char"] ?? "").uppercased()
        if let sign = BodyReader.signs["\(font.lowercased()) \(code)"] {
            report.add(.symbols, at: place, text: sign)
            return sign
        }
        // Outside the private range the number is an ordinary character.
        if let value = UInt32(code, radix: 16), !(0xE000...0xF8FF).contains(value), value >= 0x20,
           let scalar = Unicode.Scalar(value) {
            report.add(.symbols, at: place, text: String(scalar))
            return String(scalar)
        }
        report.add(.unknownSymbols, at: place, text: "\(font) \(code)")
        return ""
    }

    // MARK: Languages

    /// Files made here say exactly which language the project is in. Word's name for it is only close.
    func setBookLanguage(_ language: LanguageTag) {
        if let name = styles.defaults.language { languages[name] = .some(language) }
    }

    /// The language of some words, or nil if the file does not say or says something impossible.
    private func language(_ look: RunFormat, of text: String) -> LanguageTag? {
        var script: String?
        for scalar in text.unicodeScalars where scalar.properties.isAlphabetic {
            script = BodyReader.script(of: scalar)
            break
        }
        let name: String? = if look.isRightToLeft == true {
            look.languageComplex ?? look.language
        } else if script == "Hani" || script == "Kana" || script == "Hang" {
            look.languageAsian ?? look.language
        } else {
            look.language
        }
        guard let name else { return nil }
        // A Mac in English marks everything as English, Russian too. Such a mark is not worth keeping.
        if !styles.isOurs, let script, let expected = LanguageName.script(of: name),
           !BodyReader.fits(script, expected) { return nil }
        if let known = languages[name] { return known }
        let tag = LanguageName.inProject(name)
        languages[name] = .some(tag)
        return tag
    }

    private static func fits(_ found: String, _ expected: String) -> Bool {
        switch found {
        case "Hani": ["Hans", "Hant", "Jpan", "Kore", "Hani"].contains(expected)
        case "Kana": expected == "Jpan"
        case "Hang": expected == "Kore"
        case "Latn", "Cyrl", "Grek", "Hebr", "Arab": expected == found
        default: true
        }
    }

    private static func script(of scalar: Unicode.Scalar) -> String {
        switch scalar.value {
        case 0x41...0x24F, 0x1E00...0x1EFF: "Latn"
        case 0x370...0x3FF, 0x1F00...0x1FFF: "Grek"
        case 0x400...0x52F: "Cyrl"
        case 0x590...0x5FF, 0xFB1D...0xFB4F: "Hebr"
        case 0x600...0x6FF, 0x750...0x77F, 0xFB50...0xFDFF, 0xFE70...0xFEFF: "Arab"
        case 0x3040...0x30FF: "Kana"
        case 0x3400...0x9FFF, 0x20000...0x3FFFF: "Hani"
        case 0xAC00...0xD7AF, 0x1100...0x11FF: "Hang"
        default: "Zyyy"
        }
    }

    // MARK: Fields

    private var isInCode: Bool { fields.contains { $0.kind == .code } }
    private var isInContents: Bool { fields.contains { $0.kind == .contents } }

    private func followField(_ type: String?, _ line: Line?) {
        switch type {
        case "begin":
            fields.append(Field())
        case "separate":
            guard let last = fields.indices.last, fields[last].kind == .code else { return }
            fields[last].kind = fieldKind(fields[last].instruction)
            noteField(fields[last].kind, fields[last].instruction)
        case "end":
            guard let field = fields.popLast() else { return }
            if let choice = field.choice {
                // Some programs write the choice into the text as well.
                if !field.hasWords, let line { line.block.append(DraftText(text: choice)) } else { taken.insert(Leftovers.bare(choice)) }
            }
            if field.kind == .contents { line?.touchedContents = true }
            // A field without a result, such as an index entry, shows nothing on the page.
            if field.kind == .code { report.add(.fields, at: place, text: field.instruction) }
        default: break
        }
    }

    /// In lines whose words are set aside, fields still begin and end.
    private func followFields(in node: XMLNode) {
        for child in node.children {
            if child.name == "w:fldChar" { followField(child["w:fldCharType"], nil) }
            if child.name == "w:instrText", let last = fields.indices.last, fields[last].kind == .code {
                fields[last].instruction += child.text
            }
            followFields(in: child)
        }
    }

    /// A drop-down field as older documents have them. The one that is chosen belongs to the text.
    private func readForm(_ form: XMLNode) {
        guard let list = form.first("w:ddList"), let last = fields.indices.last else { return }
        let choices = list.children.filter { $0.name == "w:listEntry" }.map { $0["w:val"] ?? "" }
        let chosen = (list.first("w:result") ?? list.first("w:default"))?["w:val"].flatMap { Int($0) } ?? 0
        for choice in choices { take(choice) }
        if choices.indices.contains(chosen) { fields[last].choice = choices[chosen] }
        let others = choices.enumerated().filter { $0.offset != chosen && !$0.element.isEmpty }.map(\.element)
        if !others.isEmpty { report.add(.fieldChoices, at: place, text: others.joined(separator: ", ")) }
    }

    /// Instructions and links end with their paragraph at the latest. A damaged file may never say where they
    /// end, and then the rest of the book would be taken for part of them.
    private func closeFields() {
        for field in fields where field.kind == .code { report.add(.fields, at: place, text: field.instruction) }
        for index in fields.indices {
            guard let choice = fields[index].choice else { continue }
            fields[index].choice = nil
            if !fields[index].hasWords { report.add(.fieldChoices, at: place, text: choice) }
        }
        fields.removeAll { field in
            if case .link = field.kind { return true }
            return field.kind == .code
        }
    }

    private func noteField(_ kind: Field.Kind, _ instruction: String) {
        guard !isInContents || kind == .contents else { return }
        switch kind {
        case .link(let target): report.add(.links, at: place, text: target)
        case .other: report.add(.fields, at: place, text: instruction.trimmingCharacters(in: .whitespaces))
        case .code, .contents: break
        }
    }

    private func fieldKind(_ instruction: String) -> Field.Kind {
        let words = BodyReader.fieldWords(instruction)
        switch words.first?.text.uppercased() {
        case "TOC": return .contents
        case "HYPERLINK":
            var target: String?, anchor: String?
            var index = 1
            while index < words.count {
                let word = words[index]
                switch word.isQuoted ? "" : word.text {
                case "\\l": anchor = index + 1 < words.count ? words[index + 1].text : nil; index += 2
                case "\\o", "\\t": index += 2
                case "\\n", "\\m", "\\h": index += 1
                default: target = target ?? word.text; index += 1
                }
            }
            if let target { return .link(target + (anchor.map { "#" + $0 } ?? "")) }
            return .other
        default: return .other
        }
    }

    /// Words of a field instruction. Those in quotation marks may hold anything, with \ before \ and ".
    static func fieldWords(_ instruction: String) -> [(text: String, isQuoted: Bool)] {
        var words: [(text: String, isQuoted: Bool)] = []
        var word: String?
        var isQuoted = false, isEscaped = false
        for character in instruction.unicodeScalars {
            if isEscaped {
                isEscaped = false
                if character != "\\", character != "\"" { word?.unicodeScalars.append("\\") }
                word?.unicodeScalars.append(character)
            } else if character == "\\", isQuoted {
                isEscaped = true
            } else if character == "\"" {
                if isQuoted { words.append((word ?? "", true)); word = nil } else if word == nil { word = "" }
                isQuoted.toggle()
            } else if !isQuoted, character == " " || character == "\t" || character == "\n" {
                if let done = word { words.append((done, false)) }
                word = nil
            } else {
                word = (word ?? "")
                word?.unicodeScalars.append(character)
            }
        }
        if let word { words.append((word, isQuoted)) }
        return words
    }

    /// Ends a table of contents that never says where it ends, so it cannot swallow the book.
    private func closeContents() {
        fields.removeAll { $0.kind == .contents }
        endContents()
    }

    private func endContents() {
        guard !contentsText.isEmpty else { return }
        report.add(.tableOfContents, at: placeAfter, text: contentsText.trimmingCharacters(in: .newlines))
        contentsText = ""
    }

    // MARK: Notes and comments

    private func readNote(_ reference: XMLNode, _ line: Line) throws {
        guard let id = reference["w:id"] else { return }
        let isEndnote = reference.name == "w:endnoteReference"
        guard let source = isEndnote ? endnotes[id] : notes[id] else {
            report.add(.unrecognised, at: place)
            return
        }
        if isInNote {
            report.add(.unusedNotes, at: place, text: words(in: source))
            return
        }
        let isNew = isEndnote ? usedEndnotes.insert(id).inserted : usedNotes.insert(id).inserted
        guard isNew else {
            report.add(.repeatedNotes, at: place)
            return
        }
        // A note is read as if nothing around it were there.
        let outerFields = fields, outerContents = contentsText, outerLook = ownLook
        fields = []
        contentsText = ""
        isInNote = true
        defer {
            fields = outerFields
            contentsText = outerContents
            ownLook = outerLook
            isInNote = false
        }
        let flow = Flow()
        let links = noteLinks[source.name] ?? [:]
        for child in source.children { try readBlock(child, into: flow, links: links) }
        finish(flow)
        line.block.inlines.append(.note(flow.paragraphs.map { paragraph in
            var block = paragraph.block
            if let level = paragraph.headingLevel {
                block.kind = .heading
                block.level = level
            }
            return block
        }))
        report.add(.notes, at: place)
        if isEndnote { report.add(.endnotes, at: place) }
    }

    /// Settles what was still waiting for a next paragraph.
    private func finish(_ flow: Flow) {
        endContents()
        guard let rest = flow.carried else { return }
        flow.carried = nil
        guard !rest.inlines.isEmpty else { return }
        var paragraph = DraftParagraph(block: rest)
        paragraph.startsPage = flow.startsPage
        paragraph.marks = flow.marks
        flow.paragraphs.append(paragraph)
    }

    /// Call once, after the whole text, with everything else that holds words. Reports what nothing in the text led to.
    func finish(margins: [XMLNode]) {
        finish(body)
        for id in comments.keys.sorted(by: numerically) {
            report.add(.comments, at: commentPlaces[id], text: words(in: comments[id]!))
        }
        var seen: Set<String> = []
        for margin in margins {
            let text = words(in: margin)
            // Page numbers alone are not worth a mention, and the same words are often there several times.
            if text.contains(where: \.isLetter), seen.insert(text).inserted { report.add(.headersAndFooters, text: text) }
            settle(margin)
        }
        // A note can hold another, which then counts as found.
        for id in notes.keys.sorted(by: numerically) where usedNotes.insert(id).inserted { reportUnused(notes[id]!) }
        for id in endnotes.keys.sorted(by: numerically) where usedEndnotes.insert(id).inserted { reportUnused(endnotes[id]!) }
        // Last of all, because words can be moved out of or into any of these.
        for (text, place) in movedAway where !text.isEmpty && !movedHere.contains(text) {
            report.add(.deletedText, at: place, text: text)
        }
        for margin in self.margins { settle(margin) }
    }

    private func reportUnused(_ note: XMLNode) {
        let text = words(in: note)
        if !text.isEmpty { report.add(.unusedNotes, text: text) }
    }

    private func numerically(_ left: String, _ right: String) -> Bool {
        (Int(left) ?? .max, left) < (Int(right) ?? .max, right)
    }

    /// Reports words that stand outside the text, unless they are in the book or in the report anyway. Word keeps the
    /// title of a book in up to four places.
    func leaveOut(_ subject: WordReport.Subject, _ words: String) {
        if known == nil {
            known = Leftovers.bare(body.paragraphs.map(\.block.everyWord).joined() + report.lines.flatMap(\.items).map(\.text).joined())
        }
        let bare = Leftovers.bare(words)
        if bare.isEmpty || known?.contains(bare) == true { return }
        known? += bare
        report.add(subject, text: words)
    }
    private var known: String?

    func addMacros() { report.add(.macros) }

    // MARK: Pictures

    private enum PictureResult {
        case found(AssetName)
        case linked(String)
        case unreadable(String)
    }

    /// The words in text boxes and in lettering that is drawn as a picture. False if there are none.
    @discardableResult
    private func readBoxes(_ node: XMLNode) -> Bool {
        var found = false
        for box in node.outermost("w:txbxContent", except: ["mc:Fallback"]) {
            found = true
            if purpose == .passage { boxes.append(box.children) } else { report.add(.textBoxes, at: place, text: words(in: box)) }
        }
        for letters in node.all("v:textpath", except: ["mc:Fallback", "w:txbxContent"]) {
            guard let words = letters["string"], !words.isEmpty else { continue }
            found = true
            take(words)
            if purpose == .passage { boxes.append([XMLNode.paragraph(words)]) } else { report.add(.drawings, at: place, text: words) }
        }
        return found
    }

    /// The words of a chart or a diagram, which are in parts of their own.
    private func wordsBehind(_ node: XMLNode, _ links: [String: WordArchive.Link]) -> String {
        var found: [String] = []
        func follow(_ node: XMLNode) {
            for (name, id) in node.attributes.sorted(by: { $0.key < $1.key }) where name.hasPrefix("r:") {
                guard node.name != "a:blip", let link = links[id], !link.isExternal else { continue }
                let part = WordArchive.resolve(link.target, from: archive.mainPart)
                guard !PartKind.isPlumbing(link.type, part), let root = try? archive.xml(part) else { continue }
                found.append(words(in: root))
                // The numbers behind a chart are left out with it.
                for inner in ((try? archive.links(of: part)) ?? [:]).values where !inner.isExternal {
                    archive.pass(WordArchive.resolve(inner.target, from: part))
                }
            }
            for child in node.children { follow(child) }
        }
        follow(node)
        return found.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func readDrawing(_ node: XMLNode, _ setting: Setting, _ line: Line) throws {
        var isEmpty = !readBoxes(node)
        if node.all("v:rect").contains(where: { $0["o:hr"] == "t" || $0["o:hr"] == "true" }) {
            line.isRule = true
            return
        }
        let inside: Set<String> = ["mc:Fallback", "w:txbxContent"]
        let frame = node.children.first { $0.name == "wp:inline" || $0.name == "wp:anchor" }
        let about = frame?.first("wp:docPr")
        let sources = node.all("pic:pic", except: inside).map { picture -> (String?, String, Bool) in
            let blip = picture.all("a:blip").first
            let own = picture.first("pic:nvPicPr")?.first("pic:cNvPr")
            let crop = picture.first("pic:blipFill")?.first("a:srcRect")?.attributes.values
                .contains { Int($0) != 0 } ?? false
            let turn = picture.first("pic:spPr")?.first("a:xfrm")
            let isTurned = (turn?["rot"]).map { Int($0) != 0 } ?? false || turn?["flipH"] == "1" || turn?["flipV"] == "1"
            let alternative = [about?["descr"], own?["descr"], about?["title"]].lazy.compactMap { $0 }.first { !$0.isEmpty } ?? ""
            return (blip?["r:embed"] ?? blip?["r:link"], alternative, crop || isTurned)
        } + node.all("v:imagedata", except: inside).map { data in
            (data["r:id"] ?? data["r:pict"], node.all("v:shape").first?["alt"] ?? "", false)
        }
        for (id, alternative, isCropped) in sources {
            isEmpty = false
            take(alternative)
            switch try picture(id, setting.links) {
            case .found(let name):
                if isInContents || isInCode {
                    report.add(.drawings, at: place, text: alternative)
                    continue
                }
                var picture = DraftPicture(asset: name, alternativeText: alternative)
                picture.number = about?["id"].flatMap { Int($0) }
                if styles.isOurs, let title = about?["name"], title.hasSuffix(")"), let open = title.lastIndex(of: "(") {
                    picture.placement = PicturePlacement(
                        name: ExactString(String(title[title.index(after: open)...].dropLast()))
                    )
                }
                line.block.inlines.append(.picture(picture))
                report.add(.pictures, at: place)
                if !alternative.isEmpty { report.add(.alternativeText, at: place, text: alternative) }
                if isCropped { report.add(.croppedPictures, at: place) }
                if about?.first("a:hlinkClick") != nil { report.add(.pictureLinks, at: place) }
            case .linked(let address):
                report.add(.linkedPictures, at: place, text: alternative.isEmpty ? address : "\(address): \(alternative)")
            case .unreadable(let name):
                report.add(.unreadablePictures, at: place, text: alternative.isEmpty ? name : "\(name): \(alternative)")
            }
        }
        guard isEmpty else { return }
        take(about?["descr"])
        let words = [about?["descr"] ?? "", Leftovers.words(in: node, taken: taken).joined(separator: " "), wordsBehind(node, setting.links)]
        for word in words { take(word) }
        report.add(.drawings, at: place, text: words.filter { !$0.isEmpty }.joined(separator: "\n"))
    }

    private func picture(_ id: String?, _ links: [String: WordArchive.Link]) throws -> PictureResult {
        guard let id, let link = links[id] else { return .unreadable("") }
        if link.isExternal { return .linked(link.target) }
        let part = WordArchive.resolve(link.target, from: archive.mainPart)
        if let known = pictureNames[part] { return known }
        let result: PictureResult
        let name = part.split(separator: "/").last.map(String.init) ?? part
        // One bad picture must not keep the whole book out.
        if let data = try? archive.read(part, limit: archive.limits.pictureBytes),
           let asset = PictureFile.name(of: data) {
            pictures[asset] = data
            result = .found(asset)
        } else {
            result = .unreadable(name)
        }
        pictureNames[part] = result
        return result
    }

    // MARK: What is left out

    /// Newer Word files say some things twice: once for themselves and once for older programs.
    private func chosen(_ node: XMLNode) -> XMLNode? {
        let known: Set<String> = ["wps", "wpg", "wpc", "wp14", "w14", "w15", "wpi", "pic"]
        let choice = node.children.first { child in
            child.name == "mc:Choice"
                && (child["Requires"] ?? "").split(separator: " ").allSatisfy { known.contains(String($0)) }
        }
        return choice ?? node.first("mc:Fallback")
    }

    private func count(_ node: XMLNode, words: String? = nil) {
        switch node.name {
        case "w:ins": report.add(.trackedInsertions, at: place)
        case "w:moveTo":
            report.add(.trackedMoves, at: place)
            movedHere += typed(node)
        case "w:del": if let words, !words.isEmpty { report.add(.deletedText, at: place, text: words) }
        case "w:moveFrom": movedAway.append((typed(node), place))
        default: break
        }
    }

    /// Moved words are in the file twice, where they were and where they are. Checked at the end, so words that
    /// left and never arrived are not lost.
    private var movedAway: [(text: String, place: WordReport.Place)] = []
    private var movedHere = ""

    private func typed(_ node: XMLNode) -> String { node.all("w:t").map(\.text).joined() }

    private func skipped(_ node: XMLNode, at place: WordReport.Place) {
        // Purely for the word processor's own use.
        if ["w:bookmarkEnd", "w:proofErr", "w:permStart", "w:permEnd", "w:commentRangeEnd", "w:tcPr", "w:tblPr",
            "w:trPr", "w:tblGrid"].contains(node.name) || node.name.hasSuffix("RangeStart")
            || node.name.hasSuffix("RangeEnd") { return }
        report.add(.unrecognised, at: place, text: words(in: node))
    }

    /// All words inside something that is left out, laid out so they can be read: cells apart, rows on lines.
    /// Notes and comments met on the way are counted as found here.
    func words(in node: XMLNode, deleted: Bool = false) -> String {
        var result = ""
        gather(node, deleted, &result)
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func gather(_ node: XMLNode, _ deleted: Bool, _ result: inout String) {
        switch node.name {
        case "w:t", "m:t": result += node.text
        case "w:delText": if deleted { result += node.text }
        case "w:tab", "w:ptab": result += "\t"
        case "w:br", "w:cr": result += "\n"
        case "w:noBreakHyphen": result += "\u{2011}"
        case "w:softHyphen": result += "\u{AD}"
        case "w:sym": result += "[\(node["w:font"] ?? "") \(node["w:char"] ?? "")]"
        case "w:instrText", "w:delInstrText", "w:pPr", "w:rPr", "w:tblPr", "w:tcPr", "w:trPr", "w:sdtPr":
            break
        case "w:sdt":
            reportChoices(node, at: placeAfter)
            for child in node.children { gather(child, deleted, &result) }
        case "w:ddList":
            let choices = node.children.filter { $0.name == "w:listEntry" }.compactMap { $0["w:val"] }.filter { !$0.isEmpty }
            for choice in choices { take(choice) }
            if !choices.isEmpty { result += "[\(choices.joined(separator: ", "))]" }
        case "v:textpath":
            take(node["string"])
            result += node["string"] ?? ""
        case "w:altChunk":
            // Links are only known for the text itself. Where the reader can't follow, the part is found at the end.
            report.add(.embeddedObjects, at: placeAfter)
        case "w:moveFrom": count(node)
        case "w:del":
            if deleted {
                for child in node.children { gather(child, true, &result) }
            } else {
                count(node, words: words(in: node, deleted: true))
            }
        case "w:footnoteReference", "w:endnoteReference":
            guard let id = node["w:id"] else { break }
            let isEndnote = node.name == "w:endnoteReference"
            guard let source = isEndnote ? endnotes[id] : notes[id],
                  isEndnote ? usedEndnotes.insert(id).inserted : usedNotes.insert(id).inserted else { break }
            result += " [\(words(in: source))] "
        case "w:commentReference", "w:commentRangeStart":
            if let id = node["w:id"], commentPlaces[id] == nil { commentPlaces[id] = placeAfter }
        case "mc:AlternateContent":
            for child in chosen(node)?.children ?? [] { gather(child, deleted, &result) }
        case "wp:docPr":
            if let words = node["descr"], !words.isEmpty {
                take(words)
                result += "[\(words)]"
            }
        case "a:t": result += node.text + " "
        case "pic:pic", "v:imagedata": report.add(.picturesInside, at: placeAfter)
        case "w:ins", "w:moveTo":
            if !deleted { count(node) }
            for child in node.children { gather(child, deleted, &result) }
        default:
            if Leftovers.holdsWords(node), !node.text.isEmpty { result += node.text + " " }
            for child in node.children { gather(child, deleted, &result) }
            if node.name == "w:p" || node.name == "w:tr" { result += "\n" }
            if node.name == "w:tc" {
                while result.last == "\n" { result.removeLast() }
                result += "\t"
            }
        }
    }
}

extension WordReport {
    /// Adds words to the last item of a line.
    mutating func extendLast(_ subject: Subject, with text: String) {
        updateLast(subject) { $0.text += text }
    }
}
