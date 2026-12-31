import AppKit
import Foundation
import ProjectModel
import Testing
@testable import WordFiles

/// The same small book, shaped the way four programs write it.
///
/// These were put together by hand after how those programs structure their files. They were NOT made by the
/// programs themselves. Three tests use files that were: the two from macOS below, and the one LibreOffice saved,
/// in `OutsideTests`.
@Suite("Files shaped like those of other programs")
struct ProgramShapeTests {
    private func check(_ result: WordImport, scenes: [[String]] = [["It was a korv, and it leaked.", "See the catalogue."], ["Night fell."], ["Three."]]) {
        #expect(result.project.titles == ["The crossing", "The ledger"])
        #expect(result.project.sceneTexts.map { $0.map { $0.replacingOccurrences(of: "\u{FFFC}", with: "") } } == scenes)
        let inlines = result.project.inOrder.flatMap(\.blocks).flatMap(\.inlines)
        #expect(inlines.contains { if case .text("korv", let marks) = $0 { marks.styles == [.emphasis] } else { false } })
        #expect(inlines.contains { if case .text("catalogue", let marks) = $0 { marks.link == "https://example.com/doors" && marks.styles.isEmpty } else { false } })
        #expect(inlines.contains { if case .footnote(let note) = $0 { note.content.map(\.plainText) == ["A flat boat."] } else { false } })
        #expect(result.report.lines(.leftOut).isEmpty, "\(result.report.lines(.leftOut).map(\.sentence))")
    }

    @Test("Word: split runs, revision numbers, proofing marks")
    func word() throws {
        let marks = "w:rsidR=\"00A1\" w:rsidRDefault=\"00B2\""
        var file = HandMadeFile("""
            <w:p \(marks)><w:pPr><w:pStyle w:val="berschrift1"/></w:pPr><w:bookmarkStart w:id="0" w:name="_Toc99"/><w:r><w:t>The cros</w:t></w:r><w:proofErr w:type="spellStart"/><w:r w:rsidR="00C3"><w:t>sing</w:t></w:r><w:bookmarkEnd w:id="0"/></w:p>
            <w:p \(marks)><w:r><w:t xml:space="preserve">It was a </w:t></w:r><w:proofErr w:type="spellStart"/><w:r><w:rPr><w:i/><w:iCs/></w:rPr><w:t>korv</w:t></w:r><w:proofErr w:type="spellEnd"/><w:r><w:rPr><w:rStyle w:val="Funotenzeichen"/></w:rPr><w:footnoteReference w:id="1"/></w:r><w:r><w:lastRenderedPageBreak/><w:t>, and it leaked.</w:t></w:r></w:p>
            <w:p \(marks)><w:r><w:t xml:space="preserve">See the </w:t></w:r><w:hyperlink r:id="rId8" w:history="1"><w:r><w:rPr><w:rStyle w:val="Hyperlink"/></w:rPr><w:t>catalogue</w:t></w:r></w:hyperlink><w:r><w:t>.</w:t></w:r></w:p>
            <w:p \(marks)><w:pPr><w:jc w:val="center"/></w:pPr><w:r><w:t>***</w:t></w:r></w:p><w:p \(marks)><w:r><w:t>Night fell.</w:t></w:r></w:p>
            <w:p \(marks)><w:pPr><w:pStyle w:val="berschrift1"/><w:pageBreakBefore/></w:pPr><w:r><w:t>The ledger</w:t></w:r></w:p><w:p \(marks)><w:r><w:t>Three.</w:t></w:r></w:p>
            """)
        file.styles = """
            <w:docDefaults><w:rPrDefault><w:rPr><w:lang w:val="de-DE" w:eastAsia="en-US" w:bidi="ar-SA"/></w:rPr></w:rPrDefault></w:docDefaults>
            <w:style w:type="paragraph" w:default="1" w:styleId="Standard"><w:name w:val="Normal"/></w:style>
            <w:style w:type="paragraph" w:styleId="berschrift1"><w:name w:val="heading 1"/><w:basedOn w:val="Standard"/><w:pPr><w:outlineLvl w:val="0"/></w:pPr></w:style>
            <w:style w:type="character" w:styleId="Funotenzeichen"><w:name w:val="footnote reference"/><w:rPr><w:vertAlign w:val="superscript"/></w:rPr></w:style>
            <w:style w:type="character" w:styleId="Hyperlink"><w:name w:val="Hyperlink"/><w:rPr><w:color w:val="0563C1"/><w:u w:val="single"/></w:rPr></w:style>
            """
        file.links = [("rId8", "hyperlink", "https://example.com/doors", true)]
        file.notes = "<w:footnote w:type=\"separator\" w:id=\"-1\"><w:p><w:r><w:separator/></w:r></w:p></w:footnote><w:footnote w:id=\"1\"><w:p><w:pPr><w:pStyle w:val=\"Funotentext\"/></w:pPr><w:r><w:rPr><w:rStyle w:val=\"Funotenzeichen\"/></w:rPr><w:footnoteRef/></w:r><w:r><w:t xml:space=\"preserve\"> A flat boat.</w:t></w:r></w:p></w:footnote>"
        let result = try file.imported()
        check(result)
        #expect(result.project.language == "de")
    }

    @Test("Word, strict variant: other namespaces and unusual prefixes")
    func strict() throws {
        var file = HandMadeFile()
        file.styles = nil
        file.names = "xmlns:x=\"http://purl.oclc.org/ooxml/wordprocessingml/main\" xmlns:rel=\"http://purl.oclc.org/ooxml/officeDocument/relationships\""
        let words = "<x:document \(file.names)><x:body><x:p><x:pPr><x:outlineLvl x:val=\"0\"/></x:pPr><x:r><x:t>One</x:t></x:r></x:p><x:p><x:r><x:rPr><x:b/></x:rPr><x:t>a</x:t></x:r></x:p></x:body></x:document>"
        var zip = ZipWriter()
        try zip.add("_rels/.rels", Data("<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"a\" Type=\"http://purl.oclc.org/ooxml/officeDocument/relationships/officeDocument\" Target=\"/word/main.xml\"/></Relationships>".utf8))
        try zip.add("word/main.xml", Data(words.utf8))
        let manuscript = try WordManuscript.read(zip.finished())
        var ids = IdentityMaker.repeatable(1)
        let result = try manuscript.makeProject(manuscript.structure(), ids: &ids)
        #expect(result.project.titles == ["One"] && result.project.sceneTexts == [["a"]])
        #expect(result.report.count(.emphasis) == 1)
    }

    @Test("Google Docs: notes counted from 0, controls around everything, looks on every run")
    func googleDocs() throws {
        func run(_ words: String, _ more: String = "") -> String { "<w:r w:rsidDel=\"0\" w:rsidR=\"0\"><w:rPr>\(more)<w:rtl w:val=\"0\"/></w:rPr><w:t xml:space=\"preserve\">\(words)</w:t></w:r>" }
        func heading(_ words: String) -> String { "<w:p w:rsidR=\"0\"><w:pPr><w:pStyle w:val=\"Heading1\"/><w:rPr/></w:pPr><w:bookmarkStart w:colFirst=\"0\" w:colLast=\"0\" w:name=\"_x9k2\" w:id=\"0\"/><w:bookmarkEnd w:id=\"0\"/>\(run(words))</w:p>" }
        func paragraph(_ inside: String) -> String { "<w:p w:rsidR=\"0\"><w:pPr><w:rPr/></w:pPr>\(inside)</w:p>" }
        var file = HandMadeFile(
            heading("The crossing")
                + paragraph("<w:sdt><w:sdtPr><w:tag w:val=\"goog_rdk_0\"/></w:sdtPr><w:sdtContent>\(run("It was a "))</w:sdtContent></w:sdt>" + run("korv", "<w:i w:val=\"1\"/>") + "<w:r><w:rPr><w:vertAlign w:val=\"superscript\"/></w:rPr><w:footnoteReference w:customMarkFollows=\"0\" w:id=\"0\"/></w:r>" + run(", and it leaked."))
                + paragraph(run("See the ") + "<w:hyperlink r:id=\"rId6\">\(run("catalogue", "<w:color w:val=\"1155cc\"/><w:u w:val=\"single\"/>"))</w:hyperlink>" + run("."))
                + "<w:p w:rsidR=\"0\"><w:pPr><w:jc w:val=\"center\"/></w:pPr>\(run("* * *"))</w:p>" + paragraph(run("Night fell.") + "<w:r><w:br w:type=\"page\"/></w:r>")
                + heading("The ledger") + paragraph(run("Three."))
        )
        file.styles = "<w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii=\"Arial\"/><w:lang w:val=\"en\"/></w:rPr></w:rPrDefault></w:docDefaults><w:style w:type=\"paragraph\" w:default=\"1\" w:styleId=\"Normal\"><w:name w:val=\"normal\"/></w:style><w:style w:type=\"paragraph\" w:styleId=\"Heading1\"><w:name w:val=\"heading 1\"/><w:basedOn w:val=\"Normal\"/></w:style>"
        file.links = [("rId6", "hyperlink", "https://example.com/doors", true)]
        file.notes = "<w:footnote w:id=\"0\"><w:p><w:pPr><w:rPr/></w:pPr><w:r><w:rPr><w:vertAlign w:val=\"superscript\"/></w:rPr><w:footnoteRef/></w:r>\(run(" A flat boat."))</w:p></w:footnote>"
        check(try file.imported())
    }

    @Test("Pages: its own style names")
    func pages() throws {
        func run(_ words: String, _ more: String = "") -> String { "<w:r><w:rPr>\(more)<w:rtl w:val=\"0\"/><w:lang w:val=\"en-US\"/></w:rPr><w:t xml:space=\"preserve\">\(words)</w:t></w:r>" }
        func paragraph(_ style: String, _ inside: String) -> String { "<w:p><w:pPr><w:pStyle w:val=\"\(style)\"/><w:bidi w:val=\"0\"/></w:pPr>\(inside)</w:p>" }
        var file = HandMadeFile(
            paragraph("Heading", run("The crossing"))
                + paragraph("Body", run("It was a ") + run("korv", "<w:i w:val=\"1\"/><w:iCs w:val=\"1\"/>") + "<w:r><w:rPr><w:vertAlign w:val=\"superscript\"/></w:rPr><w:footnoteReference w:id=\"1\"/></w:r>" + run(", and it leaked."))
                + paragraph("Body", run("See the ") + "<w:r><w:rPr><w:rStyle w:val=\"Hyperlink.0\"/></w:rPr><w:fldChar w:fldCharType=\"begin\" w:fldLock=\"0\"/></w:r><w:r><w:instrText xml:space=\"preserve\"> HYPERLINK \"https://example.com/doors\"</w:instrText></w:r><w:r><w:fldChar w:fldCharType=\"separate\" w:fldLock=\"0\"/></w:r>" + run("catalogue", "<w:rStyle w:val=\"Hyperlink.0\"/>") + "<w:r><w:fldChar w:fldCharType=\"end\" w:fldLock=\"0\"/></w:r>" + run("."))
                + paragraph("Body", run("⁂")) + paragraph("Body", run("Night fell.")) + paragraph("Heading", run("The ledger")) + paragraph("Body", run("Three."))
        )
        file.styles = "<w:docDefaults/><w:style w:type=\"paragraph\" w:default=\"1\" w:styleId=\"Normal\"><w:name w:val=\"Normal\"/></w:style><w:style w:type=\"paragraph\" w:styleId=\"Heading\"><w:name w:val=\"Heading\"/><w:next w:val=\"Body\"/><w:pPr><w:outlineLvl w:val=\"0\"/></w:pPr><w:rPr><w:b w:val=\"1\"/></w:rPr></w:style><w:style w:type=\"paragraph\" w:styleId=\"Body\"><w:name w:val=\"Body\"/><w:rPr><w:color w:val=\"000000\"/></w:rPr></w:style><w:style w:type=\"character\" w:styleId=\"Hyperlink.0\"><w:name w:val=\"Hyperlink.0\"/><w:rPr><w:u w:val=\"single\"/></w:rPr></w:style>"
        file.notes = "<w:footnote w:id=\"1\"><w:p><w:pPr><w:pStyle w:val=\"Footnote\"/></w:pPr><w:r><w:rPr><w:vertAlign w:val=\"superscript\"/></w:rPr><w:footnoteRef/></w:r>\(run(" A flat boat."))</w:p></w:footnote>"
        check(try file.imported())
    }

    @Test("LibreOffice: a tab after the number of a note, names of its own")
    func libreOffice() throws {
        func paragraph(_ style: String, _ inside: String) -> String { "<w:p><w:pPr><w:pStyle w:val=\"\(style)\"/><w:rPr></w:rPr></w:pPr>\(inside)</w:p>" }
        var file = HandMadeFile(
            paragraph("Heading1", "<w:bookmarkStart w:id=\"0\" w:name=\"__RefHeading___Toc1\"/><w:bookmarkEnd w:id=\"0\"/>" + r("The crossing", "<w:lang w:val=\"en-GB\"/>"))
                + paragraph("BodyText", r("It was a ") + r("korv", "<w:i/><w:iCs/>") + "<w:r><w:rPr><w:rStyle w:val=\"FootnoteReference\"/></w:rPr><w:footnoteReference w:id=\"2\"/></w:r>" + r(", and it leaked."))
                + paragraph("BodyText", r("See the ") + "<w:hyperlink r:id=\"rId2\"><w:r><w:rPr><w:rStyle w:val=\"InternetLink\"/></w:rPr><w:t>catalogue</w:t></w:r></w:hyperlink>" + r("."))
                + "<w:p><w:pPr><w:pStyle w:val=\"HorizontalLine\"/><w:pBdr><w:bottom w:val=\"double\" w:sz=\"2\" w:space=\"0\" w:color=\"808080\"/></w:pBdr></w:pPr></w:p>"
                + paragraph("BodyText", r("Night fell.")) + paragraph("Heading1", r("The ledger")) + paragraph("BodyText", r("Three."))
        )
        file.styles = "<w:docDefaults><w:rPrDefault><w:rPr><w:lang w:val=\"en-GB\" w:eastAsia=\"zh-CN\" w:bidi=\"hi-IN\"/></w:rPr></w:rPrDefault></w:docDefaults><w:style w:type=\"paragraph\" w:default=\"1\" w:styleId=\"Normal\"><w:name w:val=\"Normal\"/></w:style><w:style w:type=\"paragraph\" w:styleId=\"Heading\"><w:name w:val=\"Heading\"/><w:basedOn w:val=\"Normal\"/></w:style><w:style w:type=\"paragraph\" w:styleId=\"Heading1\"><w:name w:val=\"heading 1\"/><w:basedOn w:val=\"Heading\"/><w:pPr><w:outlineLvl w:val=\"0\"/></w:pPr></w:style><w:style w:type=\"paragraph\" w:styleId=\"BodyText\"><w:name w:val=\"Body Text\"/><w:basedOn w:val=\"Normal\"/></w:style><w:style w:type=\"character\" w:styleId=\"InternetLink\"><w:name w:val=\"Hyperlink\"/><w:rPr><w:color w:val=\"000080\"/><w:u w:val=\"single\"/></w:rPr></w:style>"
        file.links = [("rId2", "hyperlink", "https://example.com/doors", true)]
        file.notes = "<w:footnote w:id=\"0\" w:type=\"separator\"><w:p/></w:footnote><w:footnote w:id=\"1\" w:type=\"continuationSeparator\"><w:p/></w:footnote><w:footnote w:id=\"2\"><w:p><w:pPr><w:pStyle w:val=\"FootnoteText\"/></w:pPr><w:r><w:rPr><w:rStyle w:val=\"FootnoteCharacters\"/></w:rPr><w:footnoteRef/></w:r><w:r><w:tab/><w:t>A flat boat.</w:t></w:r></w:p></w:footnote>"
        let result = try file.imported()
        check(result)
        #expect(result.project.language == "en-GB")
    }

    @Test("a file really made by macOS, as TextEdit saves it")
    @MainActor
    func textEdit() throws {
        let text = NSMutableAttributedString(string: "Chapter 1\nThe ferry ", attributes: [.font: NSFont.systemFont(ofSize: 12)])
        text.append(NSAttributedString(string: "leaked", attributes: [.font: NSFontManager.shared.convert(NSFont(name: "Times New Roman", size: 12)!, toHaveTrait: .italicFontMask)]))
        text.append(NSAttributedString(string: ". Ильза считала чаек. שלום\n* * *\nNight.\nChapter 2\n", attributes: [.font: NSFont.systemFont(ofSize: 12)]))
        text.append(NSAttributedString(string: "catalogue", attributes: [.link: URL(string: "https://example.com/doors")!]))
        let data = try text.data(from: NSRange(location: 0, length: text.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML])
        let manuscript = try WordManuscript.read(data)
        var ids = IdentityMaker.repeatable(1)
        let result = try manuscript.makeProject(manuscript.structure(), ids: &ids)
        #expect(result.project.titles == ["Chapter 1", "Chapter 2"])
        #expect(result.project.sceneTexts == [["The ferry leaked. Ильза считала чаек. שלום"], ["Night."], ["catalogue"]])
        let inlines = result.project.inOrder.flatMap(\.blocks).flatMap(\.inlines)
        #expect(inlines.contains { if case .text("leaked", let marks) = $0 { marks.styles == [.emphasis] } else { false } })
        // macOS leaves the address of a link out of the Word files it writes, so there is none to bring in.
        let body = try #require(try ZipReader(data, limits: .standard).read("word/document.xml", limit: 1 << 20))
        #expect(!String(decoding: body, as: UTF8.self).contains("example.com"))
    }

    /// Real files as well: a page is turned into Word by the converter that comes with macOS. There are no styles in
    /// them, blank lines are paragraphs with an empty run, and only size and weight tell a heading.
    @Test("a file really made by macOS from a web page or rich text", arguments: ["html", "rtf"])
    func converted(_ kind: String) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "converted-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func convert(_ from: String, _ to: String) throws {
            let tool = try Process.run(URL(filePath: "/usr/bin/textutil"), arguments: [
                "-convert", to, folder.appending(path: "book.\(from)").path, "-output", folder.appending(path: "book.\(to)").path,
            ])
            tool.waitUntilExit()
            #expect(tool.terminationStatus == 0)
        }
        try Data("""
            <html><head><meta charset="utf-8"><style>h1 { font: bold 20px Georgia } p { font: 13px Georgia; margin: 0 } .c { text-align: center }</style></head><body>
            <h1>Chapter One: The lamp</h1><p>The lamp went out at <i>nine</i>, and nobody said a word.</p><p>“It knows the <b>way</b> back.”</p>
            <p><br></p><p class="c">* * *</p><p><br></p><p>By morning the boat was tied where no boat could be.</p>
            <h1>Chapter Two: High water</h1><p>Water stood in the cellar.</p><p><br></p><p>Later she counted the steps again.</p></body></html>
            """.utf8).write(to: folder.appending(path: "book.html"))
        if kind == "rtf" { try convert("html", "rtf") }
        try convert(kind, "docx")
        let manuscript = try WordManuscript.read(Data(contentsOf: folder.appending(path: "book.docx")))
        var ids = IdentityMaker.repeatable(1)
        let result = try manuscript.makeProject(manuscript.structure(), ids: &ids)
        #expect(result.project.titles == ["Chapter One: The lamp", "Chapter Two: High water"])
        #expect(result.project.sceneTexts == [
            ["The lamp went out at nine, and nobody said a word.", "“It knows the way back.”"],
            ["By morning the boat was tied where no boat could be."],
            // A single blank line stays as it was written, and the author can make a scene of it.
            ["Water stood in the cellar.", "", "Later she counted the steps again."],
        ])
        #expect(manuscript.structure().places.contains { $0.reasons == [.blankLine] && $0.choice == .text })
        let inlines = result.project.inOrder.flatMap(\.blocks).flatMap(\.inlines)
        for (word, style) in [("nine", InlineStyle.emphasis), ("way", .strong)] {
            #expect(inlines.contains { if case .text(let text, let marks) = $0 { text.string == word && marks.styles == [style] } else { false } })
        }
        #expect(result.report.lines(.leftOut).isEmpty, "\(result.report.lines(.leftOut).map(\.sentence))")
    }
}
