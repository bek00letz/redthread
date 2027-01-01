import Foundation
import Packing
import PrintedPages
import ProjectModel

/// One part of the book as a page of an e-book: its title, its text and its footnotes.
struct SectionPage {
    /// What is counted and collected through the whole book.
    struct Shared {
        var report: PageReport, pictures: EBookPictures
        /// Footnotes in the text are counted through the book, as on paper. Those elsewhere have a star.
        var numbered = 0
        /// Every footnote, for the links there and back.
        var notes = 0

        init(report: PageReport, pictures: EBookPictures) { (self.report, self.pictures) = (report, pictures) }
    }

    private let section: BookSection, title: String, design: PageDesign, form: ProjectForm
    private(set) var shared: Shared
    private var rules: ParagraphRules
    private var body = "", notes: [String] = []

    init(_ section: BookSection, of title: String, _ design: PageDesign, _ form: ProjectForm, _ shared: Shared) {
        (self.section, self.title, self.design, self.form, self.shared) = (section, title, design, form, shared)
        rules = ParagraphRules(design)
        (rules.isCentred, rules.usual) = (section.isCentred, section.usualKind)
    }

    mutating func write() throws {
        let above = section.name.map { "<span class=\"name\"\(Markup.direction($0))>\(plain($0))</span>" }
        let title = section.title.isEmpty ? nil : "<span class=\"title\"\(Markup.direction(section.title))>\(plain(section.title))</span>"
        if above != nil || title != nil { body += "<h1 id=\"title\">\([above, title].compactMap(\.self).joined(separator: " "))</h1>\n" }
        try add(section.opening)
        for (index, scene) in section.scenes.enumerated() {
            if let name = section.sceneNames[index] {
                body += "<h2 class=\"scene\"\(Markup.direction(name))>\(plain(name))</h2>\n"
                rules.beginPiece()
            } else if index > 0 {
                // A page of an e-book ends anywhere, so an empty line could always be missed.
                body += "<div class=\"break\" role=\"separator\">\(plain(design.sceneSign ?? design.sceneSignAtEdge ?? ""))</div>\n"
                rules.beginPiece()
            }
            try add(scene.blocks)
        }
        if !notes.isEmpty { body += "<div class=\"notes\">\n\(notes.joined())</div>\n" }
    }

    // MARK: The page

    var document: String {
        var about = Self.meaning(section.role)
        if body.hasPrefix("<h1") { about += " aria-labelledby=\"title\"" }
        let looks = (section.isDisplay ? ["display"] : []) + (section.isCentred ? ["centred"] : [])
        if !looks.isEmpty { about += " class=\"\(looks.joined(separator: " "))\"" }
        let name = Markup.line(section.nameInContents)
        return Self.document(name.isEmpty ? title : name, section.language, section.zone, about, body)
    }

    private static func document(_ title: String, _ language: LanguageTag, _ zone: OutlineZone, _ about: String, _ body: String) -> String {
        let place = switch zone {
        case .front: "frontmatter"
        case .back: "backmatter"
        default: "bodymatter"
        }
        return Markup.document(title: title, language, style: "../book.css", body: "<body epub:type=\"\(place)\">\n<section\(about)>\n\(body)</section>\n</body>")
    }

    /// The title page of a book that has none.
    static func titles(_ title: String, _ author: String, _ language: LanguageTag) -> String {
        var body = title.isEmpty ? "" : "<h1><span class=\"title\"\(Markup.direction(title))>\(XMLText.escaped(title))</span></h1>\n"
        if !author.isEmpty { body += "<p class=\"author\"\(Markup.direction(author))>\(XMLText.escaped(author))</p>\n" }
        return document(title, language, .front, " epub:type=\"titlepage\" class=\"display centred\"", body)
    }

    static func empty(_ title: String, _ language: LanguageTag) -> String { document(title, language, .body, "", "<p><br/></p>\n") }

    /// What a part of the book is, in the words of the format, and for whoever has it read aloud.
    private static func meaning(_ role: SectionRole) -> String {
        switch role {
        case .titlePage: " epub:type=\"titlepage\""
        case .part, .chapter, .prologue, .epilogue, .dedication, .epigraph, .foreword: " epub:type=\"\(role.name.string)\" role=\"doc-\(role.name.string)\""
        case .acknowledgements: " epub:type=\"acknowledgments\" role=\"doc-acknowledgments\""
        default: ""
        }
    }

    // MARK: Paragraphs

    private mutating func add(_ blocks: [TextBlock]) throws {
        var unused = ""
        body += try write(blocks, section.language, start: &unused) { page, block in
            let place = page.rules.place(block)
            return (place, { $1 ? $0.rules.passedPictures() : $0.rules.passed(block, place) })
        }
    }

    private typealias Placing = (inout SectionPage, TextBlock) -> (ParagraphRules.Place, (inout SectionPage, _ isOnlyPictures: Bool) -> Void)

    /// - Parameter start: what the first paragraph begins with. Empty once it is there.
    private mutating func write(
        _ blocks: [TextBlock], _ outer: LanguageTag, isInNote: Bool = false, start: inout String, placing: Placing
    ) throws -> String {
        var result = "", group: BlockKind?
        for (index, (block, quotation)) in zip(blocks, form.marks(around: blocks, in: outer)).enumerated() {
            if index.isMultiple(of: 100) { try Task.checkCancellation() }
            if block.kind != .paragraph, design.looks[block.kind] == nil { shared.report.add(.unknownKinds, block.kind.name.string) }
            let (place, passed) = placing(&self, block), own: BlockKind? = [.quote, .epigraph].contains(place.kind) ? place.kind : nil
            if group != own {
                if group != nil { result += "</blockquote>\n" }
                if own != nil { result += "<blockquote>\n" }
                group = own
            }
            let (words, isOnlyPictures) = try write(block, outer, place, quotation, isInNote: isInNote, start: &start)
            result += words
            passed(&self, isOnlyPictures)
        }
        return group == nil ? result : result + "</blockquote>\n"
    }

    private mutating func write(
        _ block: TextBlock, _ outer: LanguageTag, _ place: ParagraphRules.Place, _ quotation: QuotationMarks?, isInNote: Bool, start: inout String
    ) throws -> (String, isOnlyPictures: Bool) {
        let language = block.header.language ?? outer, look = place.look
        var tag = "p", classes = [place.kind.name.string], result = ""
        if place.kind == .heading {
            // The largest is the title of the chapter.
            tag = "h\(min(6, max(1, block.header.level ?? 1) + 1))"
            if block.header.level ?? 1 > 1 { classes.append("lower") }
        }
        let about = (language == section.language ? "" : Markup.spoken(language)) + Markup.direction(block.plainText)
        var first = (place.indent > 0 ? ["in"] : []) + (place.above > 0 ? [EBookStyle.name(above: place.above)] : [])
        func put(_ words: Words) {
            // Each line of a verse is set in by itself where it is too long for the screen.
            for line in look.turnover > 0 ? words.lines : [words.lines.joined(separator: "<br/>")] {
                let line = start + line
                start = ""
                result += "<\(tag) class=\"\((classes + first).joined(separator: " "))\"\(about)>\(line.isEmpty ? "<br/>" : line)</\(tag)>\n"
                first = []
            }
        }
        var words = Words(language), plates: [String] = [], hasPictures = false, isWritten = false
        for piece in block.pieces(quotation, in: form, language) {
            if case .picture(let picture) = piece {
                hasPictures = true
                let (figure, isShown) = try write(picture, language)
                if picture.isPlate(isShown: isShown) {
                    plates.append(figure)
                } else if picture.partsWords(isShown: isShown) {
                    if words.hasLetters {
                        words.end()
                        put(words)
                        (words, isWritten) = (Words(language), true)
                    } else if !start.isEmpty {
                        // The number of a footnote comes before everything in it.
                        result += "<p>\(start)</p>\n"
                        start = ""
                    }
                    result += figure
                }
            } else {
                try add(piece, to: &words, isInNote: isInNote)
            }
        }
        words.end()
        if words.hasLetters || !hasPictures {
            put(words)
            isWritten = true
        }
        return (result + plates.joined(), hasPictures && !isWritten)
    }

    // MARK: Words

    /// The words of a paragraph, line by line, with everything a page needs to say about them.
    private struct Words {
        private(set) var lines = [""]
        private(set) var hasLetters = false
        let language: LanguageTag
        private var link: String?, isOpen = false, endsInSpace = true

        init(_ language: LanguageTag) { self.language = language }

        mutating func add(_ element: String) {
            follow(nil)
            put(element)
            (hasLetters, endsInSpace) = (true, false)
        }

        /// - Returns: how many characters were left out.
        mutating func add(_ words: String, _ marks: Marks, isTheAuthors: Bool = true) -> Int {
            var piece = "", spaces = 0, dropped = 0
            let (open, close) = tags(marks)
            // Several spaces in a row, and those a line begins with, would become one or none.
            func settle() {
                if spaces == 0 { return }
                let all = String(repeating: "\u{A0}", count: spaces - 1) + (endsInSpace ? "\u{A0}" : " ")
                (piece, endsInSpace, spaces) = (piece + all, true, 0)
            }
            func flush() {
                settle()
                if piece.isEmpty { return }
                if isTheAuthors, !piece.allSatisfy(\.isWhitespace) { hasLetters = true }
                put(open + XMLText.escaped(piece) + close)
                piece = ""
            }
            for scalar in words.unicodeScalars {
                switch Letter(scalar) {
                case .itself where scalar == " ": spaces += 1
                case .itself:
                    settle()
                    piece.unicodeScalars.append(scalar)
                    endsInSpace = false
                case .wideSpace:
                    settle()
                    piece.append("\u{2003}")
                    endsInSpace = false
                case .lineBreak:
                    flush()
                    closeLink()
                    lines.append("")
                    endsInSpace = true
                case .nothing: dropped += 1
                }
            }
            flush()
            return dropped
        }

        /// What follows leads to this address, or nowhere.
        mutating func follow(_ address: String?) {
            if link != address { closeLink() }
            link = address
        }

        mutating func end() { follow(nil) }

        private mutating func put(_ text: String) {
            if let link, !isOpen {
                lines[lines.count - 1] += "<a href=\"\(XMLText.escaped(link))\">"
                isOpen = true
            }
            lines[lines.count - 1] += text
        }

        private mutating func closeLink() {
            if isOpen { lines[lines.count - 1] += "</a>" }
            isOpen = false
        }

        private func tags(_ marks: Marks) -> (open: String, close: String) {
            var open = "", close = ""
            func wrap(_ name: String, _ about: String = "") { (open, close) = (open + "<\(name)\(about)>", "</\(name)>" + close) }
            if let own = marks.language, own != language, Markup.tag(own) != nil { wrap("span", Markup.spoken(own)) }
            for (style, name) in [(InlineStyle.strong, "strong"), (.emphasis, "em"), (.underline, "u"), (.strikethrough, "s")] where marks.styles.contains(style) { wrap(name) }
            if marks.styles.contains(.smallCaps) { wrap("span", " class=\"small\"") }
            if marks.styles.contains(.superscript) { wrap("sup") } else if marks.styles.contains(.subscript) { wrap("sub") }
            return (open, close)
        }
    }

    private static let known: Set<InlineStyle> = [.strong, .emphasis, .underline, .strikethrough, .smallCaps, .subscript, .superscript]

    private mutating func add(_ piece: TextBlock.Piece, to words: inout Words, isInNote: Bool) throws {
        switch piece {
        case .sign(let sign): _ = words.add(sign, .none, isTheAuthors: false)
        case .words(let text, let marks, _):
            let address = marks.link?.string, isPlain = address.map(WebAddress.isPlain) ?? false
            if let address, !isPlain { shared.report.add(.links, address) }
            words.follow(isPlain ? address : nil)
            shared.report.add(.invisibleCharacters, count: words.add(text, marks))
            shared.report.add(.unknownStyles, count: marks.styles.count { $0.isLook && !Self.known.contains($0) })
        case .footnote(let footnote):
            if !isInNote { shared.numbered += 1 }
            shared.notes += 1
            let mark = isInNote ? "*" : "\(shared.numbered)", number = shared.notes
            words.add("<sup><a id=\"ref\(number)\" href=\"#note\(number)\" epub:type=\"noteref\" role=\"doc-noteref\">\(mark)</a></sup>")
            try add(footnote, mark, number, words.language)
        case .unknown: shared.report.add(.unknownElements)
        case .picture: break
        }
    }

    private mutating func add(_ footnote: Footnote, _ mark: String, _ number: Int, _ outer: LanguageTag) throws {
        // Its place is kept, because it may have others inside.
        let place = notes.count
        notes.append("")
        let back = "<a href=\"#ref\(number)\" epub:type=\"backlink\" role=\"doc-backlink\">\(mark)</a>\u{2002}"
        var start = back, text = try write(footnote.content, outer, isInNote: true, start: &start) { page, block in
            // As on paper, every paragraph of a footnote stands by itself.
            let kind = page.design.looks[block.kind] == nil ? .paragraph : block.kind
            return (.init(kind: kind, look: page.design.look(kind, level: 1)), { _, _ in })
        }
        if !start.isEmpty { text = "<p>\(back)</p>\n" + text }
        notes[place] = "<aside id=\"note\(number)\" epub:type=\"footnote\" role=\"doc-footnote\">\n\(text)</aside>\n"
    }

    /// Words that are only words, such as a title.
    private mutating func plain(_ text: String) -> String {
        var words = Words(section.language)
        shared.report.add(.invisibleCharacters, count: words.add(text, .none))
        return words.lines.joined(separator: "<br/>")
    }

    // MARK: Pictures

    /// A picture with its caption. Without its file there is only the caption.
    private mutating func write(_ picture: Picture, _ language: LanguageTag) throws -> (String, isShown: Bool) {
        var image: String?, captions = "", inner = ""
        switch shared.pictures.find(picture.asset) {
        case .size(let size):
            let words = XMLText.escaped(Markup.line(picture.alternativeText.string))
            image = "<img src=\"\(try shared.pictures.place(picture))\" alt=\"\(words)\"\(width(picture, size))/>"
        case .removed: shared.report.add(.removedPictures, picture.alternativeText.string)
        case .unreadable: shared.report.add(.unreadablePictures, picture.alternativeText.string)
        }
        for caption in picture.caption {
            let own = caption.header.language ?? language
            var words = Words(own)
            for piece in caption.pieces(nil, in: form, own) {
                if case .picture(let other) = piece { inner += try write(other, own).0 } else { try add(piece, to: &words, isInNote: true) }
            }
            words.end()
            if !words.hasLetters { continue }
            let about = (own == section.language ? "" : Markup.spoken(own)) + Markup.direction(caption.plainText)
            captions += "<p class=\"caption\"\(about)>\(words.lines.joined(separator: "<br/>"))</p>\n"
        }
        guard let image else { return ((captions.isEmpty ? "" : "<div class=\"picture\">\n\(captions)</div>\n") + inner, false) }
        let look = picture.isPlate(isShown: true) ? "picture plate" : "picture"
        return ("<figure class=\"\(look)\">\n\(image)\n\(captions.isEmpty ? "" : "<figcaption>\n\(captions)</figcaption>\n")</figure>\n" + inner, true)
    }

    /// As wide as on a page of a printed book. An ornament goes with the size of the text, everything else with the screen.
    private func width(_ picture: Picture, _ size: CGSize) -> String {
        if picture.isPlate(isShown: true) { return "" }
        let room = design.room(for: picture), width = size.width * min(1, room.width / size.width, room.height / size.height)
        if picture.placement == .ornament { return " style=\"width: \(EBookStyle.em(width / design.textSize))\"" }
        return " style=\"width: \(Int((width / design.textWidth * 100).rounded(.up)))%\""
    }
}
