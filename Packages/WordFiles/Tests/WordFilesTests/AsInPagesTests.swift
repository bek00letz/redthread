import AppKit
import Foundation
import ProjectModel
import Testing
@testable import WordFiles

/// What somebody wrote in Pages or Word arrives as they meant it, whichever way it comes in. All of it was invented.
@Suite("As it was written")
struct AsInPagesTests {
    /// The words in italics, in order.
    static func italics(_ inlines: some Sequence<Inline>) -> [String] {
        inlines.compactMap { if case .text(let text, let marks) = $0, marks.styles.contains(.emphasis) { text.string } else { nil } }
    }

    static func italics(_ file: HandMadeFile) throws -> [String] {
        italics(try file.imported().project.inOrder.flatMap(\.blocks).flatMap(\.inlines))
    }

    static func font(_ name: String) -> String { "<w:rFonts w:ascii=\"\(name)\" w:hAnsi=\"\(name)\" w:cs=\"\(name)\"/>" }

    // MARK: Text that says it is a title

    private static let told = [
        "The lamp had gone out again, and nobody on the whole of the long grey quay could say who was meant to have filled it that evening.",
        "“Not this week,” said Mika.", "“Then when?”",
        "The ferry came in late. It had been late all winter, and the people on the landing had stopped asking anybody why that should be.",
    ]

    /// Every paragraph in this style, the lines in `titled` in that one.
    private static func file(_ style: String, _ titles: [Int: String] = [:], title: String = "Heading", own: String = "", styles: String) -> HandMadeFile {
        var body = ""
        for (index, line) in told.enumerated() {
            if let words = titles[index] { body += "<w:p><w:pPr><w:pStyle w:val=\"\(title)\"/></w:pPr>" + r(words) + "</w:p>" }
            body += "<w:p><w:pPr><w:pStyle w:val=\"\(style)\"/>\(own)</w:pPr>" + r(line) + "</w:p>"
        }
        var file = HandMadeFile(body)
        file.styles! += styles
        return file
    }

    private static func style(_ id: String, _ inside: String) -> String { "<w:style w:type=\"paragraph\" w:styleId=\"\(id)\"><w:name w:val=\"\(id)\"/>\(inside)</w:style>" }
    private static let first = "<w:pPr><w:outlineLvl w:val=\"0\"/></w:pPr>"

    private static func chapters(_ file: HandMadeFile) throws -> [(title: String, paragraphs: [String])] {
        try file.imported().project.inOrder.map { ($0.title.string, $0.blocks.map(\.plainText)) }
    }

    /// As a copy from Pages had it: the text itself is at the first level of the outline.
    @Test("text whose style, or that by itself, has a level of the outline is one chapter of text")
    func textWithALevel() throws {
        let files = [
            Self.file("Body", styles: Self.style("Body", Self.first)),
            Self.file("Body", own: "<w:outlineLvl w:val=\"0\"/>", styles: Self.style("Body", "")),
            // The level comes from the style it is based on.
            Self.file("Body A", styles: Self.style("Body", Self.first) + Self.style("Body A", "<w:basedOn w:val=\"Body\"/>")),
        ]
        for file in files {
            let found = try Self.chapters(file)
            #expect(found.count == 1 && found.first?.title == "" && found.first?.paragraphs == Self.told)
        }
    }

    @Test("the titles among such text are still found, by name or by level")
    func titlesAmongTextWithALevel() throws {
        for (name, look) in [("Heading", Self.first), ("Opening", Self.first)] {
            let found = try Self.chapters(Self.file("Body", [0: "The quay", 2: "The ferry"], title: name, styles: Self.style("Body", Self.first) + Self.style(name, look)))
            #expect(found.map(\.title) == ["The quay", "The ferry"], "\(name)")
            #expect(found.flatMap(\.paragraphs) == Self.told, "\(name)")
        }
    }

    @Test("a plan of nothing but titles keeps them, and so does a file whose long titles have text below")
    func plansKeepTheirTitles() throws {
        let plan = ["The quay", "A late ferry", "What Mika saw"].map { "<w:p><w:pPr><w:pStyle w:val=\"Opening\"/></w:pPr>" + r($0) + "</w:p>" }.joined()
        var file = HandMadeFile(plan)
        file.styles! += Self.style("Opening", Self.first)
        #expect(try Self.chapters(file).map(\.title) == ["The quay", "A late ferry", "What Mika saw"])
        let titled = Self.file("Body", [0: "In which the lamp goes out. Nobody is to blame.", 3: "In which the ferry is late."], title: "Opening", styles: Self.style("Body", "") + Self.style("Opening", Self.first))
        #expect(try Self.chapters(titled).count == 2)
    }

    // MARK: Italics

    /// Each way of writing down that a word is in italics. Pages says every look outright, also the ones that are off.
    @Test("italics in a Word file, however they are said", arguments: [
        "<w:i w:val=\"1\"/><w:iCs w:val=\"1\"/><w:rtl w:val=\"0\"/>",
        "<w:rStyle w:val=\"Leaning\"/>",
        "<w:rStyle w:val=\"Leaning\"/><w:rtl w:val=\"0\"/><w:lang w:val=\"de-DE\"/>",
        "<w:i w:val=\"1\"/><w:iCs w:val=\"1\"/><w:rtl w:val=\"0\"/><w:lang w:val=\"it-IT\"/>",
        font("Helvetica Neue Italic"), font("HelveticaNeue-Italic"), font("HelveticaNeue-LightItalic"), font("Helvetica-Oblique"),
        font("Helvetica Neue Light Italic") + "<w:i w:val=\"0\"/><w:iCs w:val=\"0\"/>",
        font("Nowhere Text Italic"), font("NowhereText-BoldIt"), font("HelveticaNeue-Italic") + "<w:i/>",
        "<w:rStyle w:val=\"Face\"/>",
    ])
    func italicsInAFile(_ look: String) throws {
        let upright = Self.font("Helvetica Neue") + "<w:rtl w:val=\"0\"/>"
        var file = HandMadeFile("<w:p><w:pPr><w:pStyle w:val=\"Body\"/></w:pPr>" + r("The ", upright) + r("lantern", look) + r(" hung by the ", upright)
            + r("sea-gate", look) + r(", and nobody had lit it.", upright) + "</w:p>")
        file.styles! += """
            <w:style w:type="paragraph" w:styleId="Body"><w:name w:val="Body"/><w:rPr>\(Self.font("Helvetica Neue"))<w:b w:val="0"/><w:i w:val="0"/><w:iCs w:val="0"/></w:rPr></w:style>
            <w:style w:type="character" w:styleId="Leaning"><w:name w:val="Leaning"/><w:rPr><w:i w:val="1"/><w:iCs w:val="1"/></w:rPr></w:style>
            <w:style w:type="character" w:styleId="Face"><w:name w:val="Face"/><w:rPr>\(Self.font("HelveticaNeue-Italic"))</w:rPr></w:style>
            """
        #expect(try Self.italics(file) == ["lantern", "sea-gate"])
    }

    @Test("a font whose name only sounds like it is upright", arguments: ["Italiana", "Helvetica Neue", "Obliqua Text", "Digital", "Kit-Regular"])
    func uprightFonts(_ name: String) throws {
        #expect(try Self.italics(HandMadeFile("<w:p>" + r("The lamp.", Self.font(name)) + "</w:p>")).isEmpty)
    }

    static func rich(_ pieces: [(String, String)]) throws -> Data {
        let text = NSMutableAttributedString()
        for (words, font) in pieces {
            text.append(NSAttributedString(string: words, attributes: [.font: try #require(NSFont(name: font, size: 12))]))
        }
        return try #require(text.rtf(from: NSRange(location: 0, length: text.length)))
    }

    @Test("italics in rich text", arguments: ["HelveticaNeue-Italic", "HelveticaNeue-LightItalic", "Helvetica-Oblique", "Georgia-Italic"])
    func italicsPasted(_ face: String) throws {
        let data = try Self.rich([("The ", "HelveticaNeue"), ("lantern", face), (" hung by the ", "HelveticaNeue"), ("sea-gate", face), (", unlit.", "HelveticaNeue")])
        let text = try #require(PastedText.richText(data))
        #expect(Self.italics(text.fragment.lines.flatMap(\.inlines)) == ["lantern", "sea-gate"])
    }

    @Test("italics in rich text and a web page, in a font this Mac doesn't have")
    func italicsWithoutTheFont() throws {
        let rich = #"{\rtf1\ansi{\fonttbl\f0\fnil\fcharset0 NowhereText-Regular;\f1\fnil\fcharset0 NowhereText-Italic;}\f0 The \f1 sea-gate\f0 , unlit.}"#
        let text = try #require(PastedText.richText(Data(rich.utf8)))
        #expect(text.fragment.lines.map(\.inlines.plainWords) == ["The sea-gate, unlit."])
        #expect(Self.italics(text.fragment.lines.flatMap(\.inlines)) == ["sea-gate"])
        let page = #"<p>The <span style="font: 12px 'NowhereText-Italic'">sea-gate</span>, <span style="font-family: 'Helvetica Neue Italic', serif">un</span><span style="font: italic 12px Georgia">lit</span>.</p>"#
        let other = try #require(PastedText.webPage(Data(page.utf8)))
        #expect(Self.italics(other.fragment.lines.flatMap(\.inlines)) == ["sea-gate", "unlit"])
    }

    // MARK: Lines and gaps

    static let lineBreak = "<w:r><w:br/></w:r>"
    /// Groups of paragraphs with an empty line between them, as in the document this came from.
    static func groups(_ middle: String) -> String {
        p("The quay was empty.") + p("The lamp was out.") + p("") + middle + p("") + p("Ilse counted the steps.") + p("There were nine.")
            + p("") + p("Nobody had told the ferryman.") + p("") + p("He rowed all the same.")
    }

    @Test("⇧Return stays a line in its paragraph and Return makes a new one, whatever paragraphs look like", arguments: [
        "", "<w:spacing w:before=\"0\" w:after=\"0\"/><w:contextualSpacing/>", "<w:spacing w:after=\"160\"/>", "<w:ind w:firstLine=\"432\"/>",
    ])
    func linesStay(_ look: String) throws {
        let mixed = "<w:p><w:pPr>\(look)</w:pPr>" + r("The door was shut.") + Self.lineBreak + r("She knocked twice.") + "</w:p>" + p("Nobody came.")
        let result = try HandMadeFile(Self.groups(mixed)).imported()
        let texts = result.project.sceneTexts.flatMap { $0 }
        #expect(texts.contains("The door was shut.\u{2028}She knocked twice.") && texts.contains("Nobody came."))
        #expect(result.report.count(.lineBreaks) == 1)
    }

    @Test("a line goes out to Word and rich text as a line, and comes back as one")
    func linesGoOut() throws {
        let line = "The door \\u8232 was shut.\u{2028}She knocked twice."
        let project = try HandMadeFile("<w:p>" + r("The door \\u8232 was shut.") + Self.lineBreak + r("She knocked twice.") + "</w:p>" + p("Nobody came.")).imported().project
        let data = try WordExport.make(from: project) { _ in Data() }.data
        let xml = String(decoding: try #require(try ZipReader(data, limits: .standard).read("word/document.xml", limit: 1 << 20)), as: UTF8.self)
        #expect(xml.contains("was shut.</w:t><w:br/><w:t xml:space=\"preserve\">She knocked"))
        #expect(try WordManuscript.read(data).paragraphs.map(\.text).suffix(2) == [line, "Nobody came."])
        let rich = try #require(PastedText.richText(from: NSAttributedString(string: line + "\nNobody came.")))
        #expect(String(decoding: rich, as: UTF8.self).contains("\\line "))
        #expect(PastedText.richText(rich)?.fragment.lines.map(\.inlines.plainWords) == [line, "Nobody came."])
    }

    /// The paragraph before the empty line that stayed: in quotation marks, with a dash, in another language.
    @Test("an empty line goes like all others, however it was typed", arguments: [
        r("«– Лодка ушла, – сказал он.»", "<w:lang w:val=\"ru-RU\"/>") + lineBreak,
        r("«– Лодка ушла, – сказал он.»", "<w:lang w:val=\"ru-RU\"/>") + lineBreak + r(" \u{A0}", "<w:i/><w:lang w:val=\"ru-RU\"/>"),
        r("«– Лодка ушла, – сказал он.»") + "</w:p><w:p>" + r("\u{200B}"),
        r("«– Лодка ушла, – сказал он.»") + "</w:p><w:p>" + r("\u{FEFF}\u{200E} ", "<w:lang w:val=\"ru-RU\"/>"),
        r("«– Лодка ушла, – сказал он.»") + "</w:p><w:p>" + r("\u{A0}\t", "<w:b/><w:sz w:val=\"40\"/>"),
        r("«– Лодка ушла, – сказал он.»") + "</w:p><w:p>",
    ], ["", "<w:spacing w:after=\"160\"/>"])
    func emptyLines(_ quote: String, _ look: String) throws {
        let body = p("The quay was empty.") + p("") + p("The lamp was out.") + p("") + "<w:p><w:pPr>\(look)</w:pPr>" + quote + "</w:p>"
            + p("Ilse counted the steps.") + p("") + p("There were nine.")
        let result = try HandMadeFile(body).imported()
        #expect(result.project.sceneTexts == [["The quay was empty.", "The lamp was out.", "«– Лодка ушла, – сказал он.»", "Ilse counted the steps.", "There were nine."]])
    }

    @Test("two line breaks in a row are an empty line, and verse, quotes and titles keep their lines")
    func linesInside() throws {
        let twice = "<w:p>" + r("The quay was empty.") + Self.lineBreak + Self.lineBreak + r("The lamp was out.") + "</w:p>"
        #expect(try HandMadeFile(twice + p("Nobody came.")).read().paragraphs.map(\.text) == ["The quay was empty.", "", "The lamp was out.", "Nobody came."])
        let verse = "<w:p><w:pPr><w:pStyle w:val=\"Quote\"/></w:pPr>" + r("Three bells for the drowned,") + Self.lineBreak + r("and one for the door.") + Self.lineBreak + "</w:p>"
        let title = "<w:p><w:pPr><w:pStyle w:val=\"Heading1\"/></w:pPr>" + r("Chapter one") + Self.lineBreak + r("The lamp") + "</w:p>"
        #expect(try HandMadeFile(title + verse).read().paragraphs.map(\.text) == ["Chapter one\u{2028}The lamp", "Three bells for the drowned,\u{2028}and one for the door.", ""])
    }

    @Test("a cut paragraph keeps its looks, languages, notes and place, and one drawn line stays one")
    func cutWell() throws {
        var file = HandMadeFile("<w:p><w:pPr><w:pageBreakBefore/><w:pBdr><w:bottom w:val=\"single\"/></w:pBdr></w:pPr>" + r("The ", "<w:b/>") + r("lantern", "<w:b/><w:i/>")
            + Self.lineBreak + r("Der Steg", "<w:lang w:val=\"de-DE\"/>") + "<w:r><w:footnoteReference w:id=\"1\"/></w:r>" + Self.lineBreak + "</w:p>" + p("Nobody came."))
        file.notes = "<w:footnote w:id=\"1\"><w:p>" + r("A jetty.") + Self.lineBreak + r("Long gone.") + "</w:p></w:footnote>"
        let drafts = try file.read().drafts
        #expect(drafts.map(\.block.plain) == ["The lantern\u{2028}Der Steg", "", "Nobody came."])
        #expect(drafts.map(\.startsPage) == [true, false, false] && !drafts.contains(where: \.isRule))
        let usual = drafts[2].block.language
        #expect(drafts[0].block.inlines.prefix(2) == [.text(DraftText(text: "The ", styles: [.strong], language: usual)),
                                                      .text(DraftText(text: "lantern", styles: [.strong, .emphasis], language: usual))])
        guard case .note(let note)? = drafts[0].block.inlines.last, case .text(let german)? = drafts[0].block.inlines.dropLast().last else { return #expect(Bool(false)) }
        #expect(german.text.hasSuffix("Der Steg") && german.language != usual && german.language != nil)
        #expect(note.map(\.plain) == ["A jetty.\u{2028}Long gone."])
    }

    @Test("the same lines pasted as rich text")
    func linesPasted() throws {
        let words = "The door was shut.\u{2028}She knocked twice.\nNobody came.\u{2028}\n«– Лодка ушла.»\n\nIlse left.\u{2028}\u{2028}Then nothing."
        let text = try #require(PastedText.richText(Self.rich([(words, "HelveticaNeue")])))
        let lines = ["The door was shut.\u{2028}She knocked twice.", "Nobody came.", "", "«– Лодка ушла.»", "", "Ilse left.", "", "Then nothing."]
        #expect(text.fragment.lines.map(\.inlines.plainWords) == lines)
        let page = "<p>The door was shut.<br>She knocked twice.</p><p>Ilse left.<br><br>Then nothing.</p>"
        #expect(PastedText.webPage(Data(page.utf8))?.fragment.lines.map(\.inlines.plainWords) == [lines[0], "Ilse left.", "", "Then nothing."])
    }
}
