import AppKit
import Foundation
import ProjectModel
import Testing
@testable import WordFiles

/// What looks the same in Pages or Word looks the same here, whichever way the text comes in. All of it was invented.
@Suite("As it looked where it was written")
struct AsInPagesTests {
    /// The words in italics, in order.
    static func italics(_ inlines: some Sequence<Inline>) -> [String] {
        inlines.compactMap { if case .text(let text, let marks) = $0, marks.styles.contains(.emphasis) { text.string } else { nil } }
    }

    static func italics(_ file: HandMadeFile) throws -> [String] {
        italics(try file.imported().project.inOrder.flatMap(\.blocks).flatMap(\.inlines))
    }

    static func font(_ name: String) -> String { "<w:rFonts w:ascii=\"\(name)\" w:hAnsi=\"\(name)\" w:cs=\"\(name)\"/>" }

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

    static func rich(_ pieces: [(String, String)], paragraph: NSParagraphStyle? = nil) throws -> Data {
        let text = NSMutableAttributedString()
        for (words, font) in pieces {
            text.append(NSAttributedString(string: words, attributes: [.font: try #require(NSFont(name: font, size: 12)), .paragraphStyle: paragraph ?? .default]))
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

    @Test("Return and ⇧Return look the same there, so they are the same here")
    func sameLines() throws {
        let typed = try HandMadeFile(Self.groups(p("The door was shut.") + p("She knocked twice.") + p("Nobody came."))).imported()
        let mixed = try HandMadeFile(Self.groups("<w:p>" + r("The door was shut.") + Self.lineBreak + r("She knocked twice.") + "</w:p>" + p("Nobody came."))).imported()
        #expect(mixed.project.sceneTexts == typed.project.sceneTexts)
        #expect(mixed.project.sceneTexts.flatMap { $0 }.contains("She knocked twice."))
        #expect(mixed.report.count(.brokenLines) == 1 && mixed.report.count(.lineBreaks) == 0)
    }

    @Test("where a new paragraph looks different from a new line, a line stays a line", arguments: [
        "<w:spacing w:after=\"160\"/>", "<w:spacing w:before=\"120\"/>", "<w:ind w:firstLine=\"432\"/>", "<w:ind w:left=\"432\" w:hanging=\"432\"/>",
    ])
    func differentLines(_ look: String) throws {
        let line = "<w:p><w:pPr>\(look)</w:pPr>" + r("The door was shut.") + Self.lineBreak + r("She knocked twice.") + "</w:p>"
        let result = try HandMadeFile(line).imported()
        #expect(result.project.sceneTexts == [["The door was shut.\u{2028}She knocked twice."]])
        #expect(result.report.count(.lineBreaks) == 1)
        // Word's own way of saying that paragraphs of one style stand close together.
        let close = look.contains("w:spacing") ? "<w:contextualSpacing/>" : ""
        if !close.isEmpty {
            #expect(try HandMadeFile(line.replacingOccurrences(of: "</w:pPr>", with: close + "</w:pPr>")).read().paragraphs.count == 2)
        }
        // From the style, or from what the file says about every paragraph.
        var styled = HandMadeFile("<w:p>" + r("The door was shut.") + Self.lineBreak + r("She knocked twice.") + "</w:p>")
        styled.styles = "<w:docDefaults><w:pPrDefault><w:pPr>\(look)</w:pPr></w:pPrDefault></w:docDefaults>" + "<w:style w:type=\"paragraph\" w:default=\"1\" w:styleId=\"Normal\"><w:name w:val=\"Normal\"/></w:style>"
        #expect(try styled.imported().project.sceneTexts == result.project.sceneTexts)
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
        #expect(drafts.map(\.block.plain) == ["The lantern", "Der Steg", "", "Nobody came."])
        #expect(drafts.map(\.startsPage) == [true, false, false, false] && !drafts.contains(where: \.isRule))
        #expect(drafts[0].block.inlines == [.text(DraftText(text: "The ", styles: [.strong], language: drafts[3].block.language)),
                                            .text(DraftText(text: "lantern", styles: [.strong, .emphasis], language: drafts[3].block.language))])
        guard case .text(let german)? = drafts[1].block.inlines.first, case .note(let note)? = drafts[1].block.inlines.last else { return #expect(Bool(false)) }
        #expect(german.language != drafts[3].block.language && german.language != nil)
        #expect(note.map(\.plain) == ["A jetty.\u{2028}Long gone."])
    }

    @Test("the same lines pasted as rich text")
    func linesPasted() throws {
        let words = "The door was shut.\u{2028}She knocked twice.\nNobody came.\u{2028}\n«– Лодка ушла.»\n\nIlse left."
        let plain = try #require(PastedText.richText(Self.rich([(words, "HelveticaNeue")])))
        #expect(plain.fragment.lines.map(\.inlines.plainWords) == ["The door was shut.", "She knocked twice.", "Nobody came.", "", "«– Лодка ушла.»", "", "Ilse left."])
        let spaced = NSMutableParagraphStyle()
        spaced.paragraphSpacing = 8
        let other = try #require(PastedText.richText(Self.rich([(words, "HelveticaNeue")], paragraph: spaced)))
        #expect(other.fragment.lines.map(\.inlines.plainWords) == ["The door was shut.\u{2028}She knocked twice.", "Nobody came.", "", "«– Лодка ушла.»", "", "Ilse left."])
    }
}
