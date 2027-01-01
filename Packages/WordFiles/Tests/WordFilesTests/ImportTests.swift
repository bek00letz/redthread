import Foundation
import ProjectModel
import Testing
@testable import WordFiles

@Suite("What comes in")
struct ImportTests {
    private func texts(_ result: WordImport) -> [String] {
        result.project.inOrder.flatMap(\.blocks).map(\.plainText)
    }

    @Test("tracked changes read as accepted, and the deleted words stay reachable")
    func trackedChanges() throws {
        let who = "w:id=\"1\" w:author=\"X\""
        let file = HandMadeFile(
            "<w:p>" + r("The ferry ") + "<w:del \(who)><w:r><w:delText xml:space=\"preserve\">never </w:delText></w:r></w:del>"
                + "<w:ins \(who)>" + r("always ") + "</w:ins>" + r("leaked.") + "</w:p>"
                // The end of this paragraph was deleted, so it runs on into the next.
                + "<w:p><w:pPr><w:rPr><w:del \(who)/></w:rPr></w:pPr>" + r("One, ") + "</w:p>" + p("two.")
                // A whole paragraph was deleted.
                + "<w:p><w:pPr><w:rPr><w:del \(who)/></w:rPr></w:pPr><w:del \(who)><w:r><w:delText>Gone entirely.</w:delText></w:r></w:del></w:p>"
                + "<w:p><w:moveFrom \(who)>" + r("Moved words.") + "</w:moveFrom>" + r("Before. ") + "</w:p>"
                + "<w:p><w:moveTo \(who)>" + r("Moved words.") + "</w:moveTo></w:p>"
                + "<w:p><w:moveFrom \(who)>" + r("Lost on the way.") + "</w:moveFrom>" + r("After.") + "</w:p>"
                + "<w:p><w:r><w:rPr><w:b/><w:rPrChange \(who)><w:rPr/></w:rPrChange></w:rPr><w:t>Bold now.</w:t></w:r></w:p>"
        )
        let result = try file.imported()
        #expect(texts(result) == ["The ferry always leaked.", "One, two.", "Before. ", "Moved words.", "After.", "Bold now."])
        #expect(result.report.count(.trackedInsertions) == 1)
        #expect(result.report.count(.trackedMoves) == 1)
        #expect(result.report.count(.trackedFormatting) == 1)
        let deleted = result.report.texts(.deletedText)
        #expect(deleted.contains("never") && deleted.contains("Gone entirely.") && deleted.contains("Lost on the way."))
        #expect(!deleted.contains("Moved words."))
        #expect(result.report[.deletedText]?.items.first?.place?.near.hasPrefix("The ferry always") == true)
    }

    @Test("footnotes and endnotes travel with the text, and notes nobody points to are reported")
    func notes() throws {
        let number = "<w:r><w:footnoteRef/></w:r>" + r(" ")
        var file = HandMadeFile(
            "<w:p>" + r("A korv") + "<w:r><w:footnoteReference w:id=\"2\"/></w:r>" + r(" leaked") + "<w:r><w:endnoteReference w:id=\"2\"/></w:r></w:p>"
                + "<w:p>" + r("Again") + "<w:r><w:footnoteReference w:id=\"2\"/></w:r></w:p>"
                + "<w:p>" + r("Own mark") + "<w:r><w:footnoteReference w:customMarkFollows=\"1\" w:id=\"3\"/><w:t>*</w:t></w:r></w:p>"
        )
        file.notes = "<w:footnote w:type=\"separator\" w:id=\"-1\"><w:p/></w:footnote>"
            + "<w:footnote w:id=\"2\"><w:p>\(number)" + r("A flat boat, ") + "<w:hyperlink r:id=\"n1\">" + r("see here") + "</w:hyperlink></w:p>" + p("Second paragraph.") + "</w:footnote>"
            + "<w:footnote w:id=\"3\">" + p("With a star.") + "</w:footnote><w:footnote w:id=\"9\">" + p("Orphan note.") + "</w:footnote>"
        file.noteLinks = [("n1", "hyperlink", "https://example.com/boats", true)]
        file.endnotes = "<w:endnote w:id=\"2\"><w:p><w:r><w:endnoteRef/></w:r>" + r(" At the end.") + "</w:p></w:endnote>"
        let result = try file.imported()
        let notes = result.project.inOrder.flatMap(\.blocks).flatMap(\.inlines).compactMap { inline -> Footnote? in
            if case .footnote(let note) = inline { note } else { nil }
        }
        #expect(notes.map { $0.content.map(\.plainText) } == [["A flat boat, see here", "Second paragraph."], ["At the end."], ["With a star."]])
        guard case .text(_, let marks)? = notes.first?.content.first?.inlines.last else { Issue.record("no link"); return }
        #expect(marks.link == "https://example.com/boats")
        #expect(result.report.count(.notes) == 3)
        #expect(result.report.count(.endnotes) == 1)
        #expect(result.report.count(.repeatedNotes) == 1)
        #expect(result.report.count(.noteMarks) == 1)
        #expect(result.report.texts(.unusedNotes) == ["Orphan note."])
    }

    @Test("tables, text boxes, comments and equations are left out with their words kept")
    func leftOut() throws {
        func cell(_ words: String) -> String { "<w:tc><w:tcPr/>" + p(words) + "</w:tc>" }
        var file = HandMadeFile(
            p("Before the table.")
                + "<w:tbl><w:tblPr/><w:tr>\(cell("Name"))\(cell("Boat"))</w:tr><w:tr>\(cell("Ansgar"))\(cell("Marrow"))</w:tr></w:tbl>"
                + "<w:p>" + r("A box") + """
                <w:r><mc:AlternateContent><mc:Choice Requires="wps"><w:drawing><wp:anchor><a:graphic><a:graphicData><wps:wsp><wps:txbx>\
                <w:txbxContent>\(p("In the box."))</w:txbxContent></wps:txbx></wps:wsp></a:graphicData></a:graphic></wp:anchor></w:drawing></mc:Choice>\
                <mc:Fallback><w:pict><v:shape><v:textbox><w:txbxContent>\(p("In the box."))</w:txbxContent></v:textbox></v:shape></w:pict></mc:Fallback></mc:AlternateContent></w:r>
                """ + "</w:p>"
                + "<w:p><w:commentRangeStart w:id=\"0\"/>" + r("Is this right?") + "<w:commentRangeEnd w:id=\"0\"/><w:r><w:commentReference w:id=\"0\"/></w:r></w:p>"
                + "<w:p>" + r("So ") + "<m:oMath><m:r><m:t>a+b</m:t></m:r></m:oMath></w:p>"
                + "<w:p><w:r><w:rPr><w:vanish/></w:rPr><w:t>Hidden words.</w:t></w:r>" + r("Seen.") + "</w:p>"
        )
        file.comments = "<w:comment w:id=\"0\" w:author=\"X\">" + p("Check the tide table.") + "</w:comment>"
        file.headers = [p("Draft 3, confidential"), p("Draft 3, confidential"), p("12")]
        let result = try file.imported()
        #expect(texts(result) == ["Before the table.", "A box", "Is this right?", "So ", "Seen."])
        #expect(result.report.texts(.tables) == ["Name\tBoat\t\nAnsgar\tMarrow"])
        #expect(result.report[.tables]?.items.first?.place?.near == "Before the table.")
        #expect(result.report.texts(.textBoxes) == ["In the box."])
        #expect(result.report.texts(.comments) == ["Check the tide table."])
        #expect(result.report[.comments]?.items.first?.place?.near == "Is this right?")
        #expect(result.report.texts(.equations) == ["a+b"])
        #expect(result.report.texts(.hiddenText) == ["Hidden words."])
        #expect(result.report.texts(.headersAndFooters) == ["Draft 3, confidential"])
        #expect(result.report[.tables]?.sentence == "1 table was left out. Its text is kept here.")
    }

    @Test("links, in both ways Word writes them")
    func links() throws {
        func field(_ kind: String) -> String { "<w:r><w:fldChar w:fldCharType=\"\(kind)\"/></w:r>" }
        var file = HandMadeFile(
            "<w:p><w:hyperlink r:id=\"l1\"><w:r><w:rPr><w:rStyle w:val=\"Hyperlink\"/></w:rPr><w:t>catalogue</w:t></w:r></w:hyperlink></w:p>"
                + "<w:p>" + field("begin") + "<w:r><w:instrText xml:space=\"preserve\"> HYPERLINK \"https://example.org/x\" \\o \"tip\" </w:instrText></w:r>"
                + field("separate") + r("field link") + field("end") + r(" plain") + "</w:p>"
                + "<w:p><w:hyperlink w:anchor=\"chapter2\">" + r("see chapter 2") + "</w:hyperlink></w:p>"
                + "<w:p>" + r("Today is ") + "<w:fldSimple w:instr=\" DATE \">" + r("3 May") + "</w:fldSimple></w:p>"
        )
        file.links = [("l1", "hyperlink", "https://example.com/doors?a=1&amp;b=2", true)]
        let result = try file.imported()
        let runs = result.project.inOrder.flatMap(\.blocks).flatMap(\.inlines).map { inline -> String in
            if case .text(let text, let marks) = inline { "\(text)|\(marks.link?.string ?? "-")|\(marks.styles.count)" } else { "?" }
        }
        #expect(runs == [
            "catalogue|https://example.com/doors?a=1&b=2|0", "field link|https://example.org/x|0", " plain|-|0",
            "see chapter 2|-|0", "Today is 3 May|-|0",
        ])
        #expect(result.report.count(.links) == 2 && result.report.count(.internalLinks) == 1 && result.report.count(.fields) == 1)
    }

    @Test("pictures keep their bytes, descriptions and captions, and none is ever fetched")
    func pictures() throws {
        let picture = TestPicture.make(1)
        var file = HandMadeFile(
            "<w:p>\(drawing("p1", alternative: "A gull &amp; a post"))</w:p>" + p("Figure 1. The gull.", style: "Caption")
                + "<w:p>" + r("Linked ") + drawing("p2", attribute: "r:link") + "</w:p>" + "<w:p>" + r("Broken ") + drawing("p3") + "</w:p>"
                + "<w:p>" + r("Missing ") + drawing("p4") + "</w:p>"
                + "<w:p><w:r><w:pict><v:shape alt=\"Old kind\"><v:imagedata r:id=\"p1\"/></v:shape></w:pict></w:r></w:p>"
                + "<w:p>" + r("Object ") + "<w:r><w:object><o:OLEObject ProgID=\"Excel.Sheet.12\"/></w:object></w:r></w:p>"
        )
        file.links = [
            ("p1", "image", "media/image1.png", false), ("p2", "image", "http://127.0.0.1:9/secret.png", true),
            ("p3", "image", "media/broken.png", false), ("p4", "image", "media/none.png", false),
        ]
        file.files = ["word/media/image1.png": picture, "word/media/broken.png": Data("not a picture at all".utf8)]
        let result = try file.imported()
        #expect(Array(result.pictures.values) == [picture])
        let found = result.project.inOrder.flatMap(\.blocks).flatMap(\.inlines).compactMap { inline -> Picture? in
            if case .picture(let picture) = inline { picture } else { nil }
        }
        #expect(found.map(\.alternativeText) == ["A gull & a post", "Old kind"])
        #expect(found.first?.caption.map(\.plainText) == ["Figure 1. The gull."])
        #expect(result.report.texts(.linkedPictures) == ["http://127.0.0.1:9/secret.png"])
        #expect(result.report.count(.unreadablePictures) == 2)
        #expect(result.report.texts(.embeddedObjects) == ["Excel.Sheet.12"])
        let package = try result.package()
        #expect(package.missingPictures().isEmpty)
    }

    @Test("a caption stays with its picture when a new page begins right after it")
    func captionBeforePageBreak() throws {
        var file = HandMadeFile(
            "<w:p>\(drawing("p1"))</w:p><w:p><w:pPr><w:pStyle w:val=\"Caption\"/></w:pPr>" + r("The gull.")
                + "<w:r><w:br w:type=\"page\"/></w:r></w:p>" + p("Next", style: "Heading1") + p("Text.")
        )
        file.links = [("p1", "image", "media/image1.png", false)]
        file.files = ["word/media/image1.png": TestPicture.make(1)]
        let result = try file.imported()
        #expect(result.report.count(.captions) == 1)
        #expect(!result.project.sceneTexts.joined().contains("The gull."))
        #expect(result.project.allWords.contains("The gull."))
    }

    @Test("marks are the author's, not the style's")
    func marks() throws {
        let result = try HandMadeFile(
            "<w:p>" + r("bold", "<w:b/>") + r("italic", "<w:i/>") + r("both", "<w:b/><w:i/>") + r("off", "<w:b w:val=\"0\"/>")
                + r("small", "<w:smallCaps/>") + r("line", "<w:u w:val=\"single\"/>") + r("gone", "<w:strike/>") + r("2", "<w:vertAlign w:val=\"superscript\"/>") + "</w:p>"
                // The quote style is italic by itself, so upright words in it are the ones that stand out.
                + "<w:p><w:pPr><w:pStyle w:val=\"Quote\"/></w:pPr>" + r("Said she, ") + r("never", "<w:i w:val=\"0\"/>") + "</w:p>"
                + "<w:p>" + r("LOUD", "<w:caps/>") + r("yellow", "<w:highlight w:val=\"yellow\"/>") + r("red", "<w:color w:val=\"FF0000\"/>") + "</w:p>"
                + p("In the middle.", "<w:jc w:val=\"center\"/>") + p("Bullet.", "<w:numPr><w:ilvl w:val=\"0\"/><w:numId w:val=\"3\"/></w:numPr>")
                + "<w:p><w:pPr><w:spacing w:after=\"160\"/></w:pPr>" + r("one") + "<w:r><w:br/></w:r>" + r("two") + "<w:r><w:tab/><w:sym w:font=\"Wingdings\" w:char=\"F0E0\"/></w:r></w:p>"
        ).imported()
        let blocks = result.project.inOrder.flatMap(\.blocks)
        func styles(_ block: Int) -> [String] {
            blocks[block].inlines.map { if case .text(let text, let marks) = $0 { "\(text):\(marks.styles.map(\.name.string).sorted().joined(separator: "+"))" } else { "?" } }
        }
        #expect(styles(0) == ["bold:strong", "italic:emphasis", "both:emphasis+strong", "off:", "small:small-caps", "line:underline", "gone:strikethrough", "2:superscript"])
        #expect(blocks[1].kind == .quote)
        #expect(styles(1) == ["Said she, :", "never:emphasis"])
        #expect(blocks[5].plainText == "one\u{2028}two\t→")
        for subject: WordReport.Subject in [.capitals, .highlights, .colours, .alignment, .listNumbers, .symbols] {
            #expect(result.report.count(subject) == 1, "\(subject)")
        }
    }

    @Test("languages and several alphabets in one file")
    func languages() throws {
        func run(_ words: String, _ language: String, _ more: String = "") -> String { r(words, more + "<w:lang \(language)/>") }
        let result = try HandMadeFile(
            "<w:p>" + run("She said ", "w:val=\"en-US\"") + run("noapte bună", "w:val=\"ro-RO\"") + run(", then left the harbour for good.", "w:val=\"en-US\"") + "</w:p>"
                + "<w:p>" + run("Ильза считала чаек.", "w:val=\"ru-RU\"") + "</w:p>"
                + "<w:p><w:pPr><w:bidi/></w:pPr>" + run("הגשם יודע", "w:bidi=\"he-IL\"", "<w:rtl/>") + "</w:p>"
                // Marked English by a Mac that did not know better.
                + "<w:p>" + run("Чайка", "w:val=\"en-US\"") + "</w:p>"
                // No language of its own: the file's usual one for this direction is Arabic, which it is not.
                + "<w:p><w:r><w:rPr><w:rtl/></w:rPr><w:t>שלום</w:t></w:r></w:p>" + "<w:p>" + run("東京の灯", "w:eastAsia=\"ja-JP\"") + "</w:p>"
        ).imported()
        #expect(result.project.language == "en")
        let blocks = result.project.inOrder.flatMap(\.blocks)
        #expect(blocks.map { $0.header.language?.name.string } == [nil, "ru", "he", nil, nil, "ja"])
        #expect(blocks[0].inlines.count == 3)
        if case .text(let words, let marks) = blocks[0].inlines[1] {
            #expect(words == "noapte bună" && marks.language == "ro")
        }
        #expect(blocks.map(\.plainText)[1...] == ["Ильза считала чаек.", "הגשם יודע", "Чайка", "שלום", "東京の灯"])
        #expect(result.report.count(.rightToLeft) == 2)
        #expect(result.report.count(.languages) == 4)
    }

    @Test("a table of contents is left out, with or without its box, and never takes the book with it")
    func contents() throws {
        func field(_ kind: String) -> String { "<w:r><w:fldChar w:fldCharType=\"\(kind)\"/></w:r>" }
        let start = "<w:p><w:pPr><w:pStyle w:val=\"TOC1\"/></w:pPr>" + field("begin") + "<w:r><w:instrText> TOC \\o \"1-3\" </w:instrText></w:r>" + field("separate")
            + "<w:hyperlink w:anchor=\"_Toc1\">" + r("The crossing") + "</w:hyperlink></w:p>" + p("The ledger 9", style: "TOC1")
        let chapters = p("The crossing", style: "Heading1") + p("It leaked.") + p("The ledger", style: "Heading1") + p("It was gone.")
        for end in ["<w:p>\(field("end"))</w:p>", ""] {
            let result = try HandMadeFile(start + end + chapters).imported()
            #expect(result.project.titles == ["The crossing", "The ledger"], "ending “\(end)”")
            #expect(result.project.sceneTexts == [["It leaked."], ["It was gone."]])
            #expect(result.report.texts(.tableOfContents) == ["The crossing\nThe ledger 9"])
        }
        let boxed = "<w:sdt><w:sdtPr><w:docPartObj><w:docPartGallery w:val=\"Table of Contents\"/></w:docPartObj></w:sdtPr><w:sdtContent>\(start)<w:p>\(field("end"))</w:p></w:sdtContent></w:sdt>"
        let result = try HandMadeFile(boxed + chapters).imported()
        #expect(result.project.titles == ["The crossing", "The ledger"])
        #expect(result.report.count(.tableOfContents) == 1)
    }

    @Test("a drop cap is part of its word again, and unknown things are reported with their words")
    func oddities() throws {
        let result = try HandMadeFile(
            p("O", "<w:framePr w:dropCap=\"drop\"/>") + p("nce, a ferry.")
                + "<w:p>" + r("Known ") + "<w:hologram><w:r><w:t>from the future</w:t></w:r></w:hologram></w:p>"
                + "<w:p><w:r><w:ruby><w:rt>" + r("ひかり") + "</w:rt><w:rubyBase>" + r("光") + "</w:rubyBase></w:ruby></w:r></w:p>"
                + "<w:p><w:sdt><w:sdtPr/><w:sdtContent>" + r("In a control.") + "</w:sdtContent></w:sdt></w:p>"
                + "<w:p><w:r><w:fldChar w:fldCharType=\"begin\"/></w:r></w:p>" + p("After a field that never ends.")
        ).imported()
        #expect(texts(result) == ["Once, a ferry.", "Known ", "光", "In a control.", "", "After a field that never ends."]
            || texts(result) == ["Once, a ferry.", "Known ", "光", "In a control.", "After a field that never ends."])
        #expect(result.report.count(.dropCaps) == 1)
        #expect(result.report.texts(.unrecognised) == ["from the future"])
        #expect(result.report.texts(.readingAids) == ["ひかり"])
    }

    @Test("words moved out of a comment, a header or a note and never put back are reported")
    func movedOutOfTheMargins() throws {
        func moved(_ words: String) -> String { "<w:p><w:moveFrom w:id=\"1\">" + r(words) + "</w:moveFrom>" + r("Rest.") + "</w:p>" }
        var file = HandMadeFile("<w:p>" + r("Text.") + "<w:r><w:commentReference w:id=\"0\"/></w:r></w:p>")
        file.comments = "<w:comment w:id=\"0\">" + moved("From a comment.") + "</w:comment>"
        file.notes = "<w:footnote w:id=\"2\">" + moved("From a note.") + "</w:footnote>"
        file.headers = [moved("From a header.")]
        #expect(Set(try file.imported().report.texts(.deletedText)) == ["From a comment.", "From a note.", "From a header."])
    }

    @Test("every sentence of the report is ready to be shown")
    func sentences() {
        for subject in WordReport.Subject.allCases {
            for count in [1, 2, 1200] {
                var report = WordReport()
                report.add(subject, count: count)
                let sentence = report[subject]!.sentence
                #expect(!sentence.contains("#") && sentence.hasSuffix(".") && !sentence.contains("!"), "\(subject)")
            }
        }
        var report = WordReport()
        report.add(.tables)
        report.add(.links)
        report.add(.endnotes)
        #expect(report.lines.map(\.outcome) == [.leftOut, .changed, .kept])
    }
}

/// Nothing may disappear without a word. Random files with everything mixed into everything, where every word
/// is different: each must turn up in the project or in the report.
@Suite("Every word is accounted for")
struct AccountingTests {
    private struct Maker {
        var dice: Dice
        var count = 0
        var notes = ""
        var noteCount = 1
        var comments = ""
        var commentCount = 0
        var expected: [String] = []

        mutating func word() -> String {
            count += 1
            expected.append("wo\(count)rd")
            return "wo\(count)rd"
        }

        mutating func pieces(_ depth: Int) -> String { (0..<(1 + dice.roll(4))).map { _ in piece(depth) }.joined() }

        mutating func piece(_ depth: Int) -> String {
            let who = "w:id=\"\(count)\" w:author=\"X\""
            func field(_ kind: String) -> String { "<w:r><w:fldChar w:fldCharType=\"\(kind)\"/></w:r>" }
            switch depth > 4 ? 0 : dice.roll(24) {
            case 0...4: return r(word() + " ", dice.pick(["", "<w:b/>", "<w:vanish/>", "<w:rtl/>", "<w:caps/>", "<w:rStyle w:val=\"Nowhere\"/>"]))
            case 5: return "<w:ins \(who)>\(pieces(depth + 1))</w:ins>"
            case 6: return "<w:del \(who)><w:r><w:delText>\(word())</w:delText></w:r></w:del>"
            case 7: return "<w:hyperlink w:anchor=\"x\">\(pieces(depth + 1))</w:hyperlink>"
            case 8: return "<w:sdt><w:sdtPr/><w:sdtContent>\(pieces(depth + 1))</w:sdtContent></w:sdt>"
            case 9: return "<w:smartTag>\(pieces(depth + 1))</w:smartTag>"
            case 10: return "<w:r><w:drawing><wp:inline><wps:txbx><w:txbxContent>\(blocks(depth + 2))</w:txbxContent></wps:txbx></wp:inline></w:drawing></w:r>"
            case 11: return "<m:oMath><m:r><m:t>\(word())</m:t></m:r></m:oMath>"
            case 12:
                noteCount += 1
                let id = noteCount
                notes += "<w:footnote w:id=\"\(id)\">\(blocks(depth + 2))</w:footnote>"
                return dice.chance(85) ? "<w:r><w:footnoteReference w:id=\"\(id)\"/></w:r>" : ""
            case 13:
                commentCount += 1
                comments += "<w:comment w:id=\"\(commentCount)\">\(blocks(depth + 3))</w:comment>"
                return "<w:r><w:commentReference w:id=\"\(commentCount)\"/></w:r>"
            case 14: return field("begin") + "<w:r><w:instrText> REF x </w:instrText></w:r>" + field("separate") + pieces(depth + 1) + field("end")
            case 15: return "<w:fldSimple w:instr=\"AUTHOR\">\(pieces(depth + 1))</w:fldSimple>"
            case 16: return "<w:strange>\(pieces(depth + 1))</w:strange>"
            case 17: return "<w:r><w:br w:type=\"page\"/><w:t>\(word())</w:t></w:r>"
            case 18: return "<w:moveFrom \(who)>\(r(word()))</w:moveFrom>"
            case 19: return "<w:r><w:ruby><w:rt>\(r(word()))</w:rt><w:rubyBase>\(r(word()))</w:rubyBase></w:ruby></w:r>"
            case 20: return "<w:r><mc:AlternateContent><mc:Choice Requires=\"wps\"><w:drawing><wps:wsp><w:txbxContent>\(p(word()))</w:txbxContent></wps:wsp></w:drawing></mc:Choice><mc:Fallback/></mc:AlternateContent></w:r>"
            case 21: return "<w:r><w:strangeRun><w:t>\(word())</w:t></w:strangeRun></w:r>"
            case 22: return field(dice.pick(["begin", "separate", "end"]))
            default: return "<w:bdo>\(pieces(depth + 1))</w:bdo>"
            }
        }

        mutating func blocks(_ depth: Int) -> String { (0..<(1 + dice.roll(3))).map { _ in block(depth) }.joined() }

        mutating func block(_ depth: Int) -> String {
            switch depth > 4 ? 0 : dice.roll(16) {
            case 0...8:
                let style = dice.pick(["", "", "Heading1", "Heading2", "Quote", "Caption", "TOC1", "Title", "Missing"])
                let mark = dice.pick(["", "", "", "<w:rPr><w:del w:id=\"1\"/></w:rPr>", "<w:rPr><w:ins w:id=\"1\"/></w:rPr>"])
                let more = dice.pick(["", "", "", "<w:framePr w:dropCap=\"drop\"/>", "<w:pageBreakBefore/>", "<w:jc w:val=\"center\"/>"])
                return "<w:p><w:pPr>\(style.isEmpty ? "" : "<w:pStyle w:val=\"\(style)\"/>")\(more)\(mark)</w:pPr>\(pieces(depth))</w:p>"
            case 9: return "<w:tbl><w:tr><w:tc>\(blocks(depth + 1))</w:tc><w:tc>\(blocks(depth + 1))</w:tc></w:tr></w:tbl>"
            case 10: return "<w:sdt><w:sdtPr/><w:sdtContent>\(blocks(depth + 1))</w:sdtContent></w:sdt>"
            case 11: return "<w:customXml>\(blocks(depth + 1))</w:customXml>"
            case 12: return p("")
            case 13: return p("***")
            case 14: return "<w:strangeBlock>\(blocks(depth + 1))</w:strangeBlock>"
            default: return "<m:oMathPara><m:oMath><m:r><m:t>\(word())</m:t></m:r></m:oMath></m:oMathPara>"
            }
        }
    }

    @Test("in thousands of tangled files", arguments: 0..<8)
    func nothingDisappears(_ batch: Int) throws {
        for seed in UInt64(batch * 300)..<UInt64((batch + 1) * 300) {
            var maker = Maker(dice: Dice(seed &+ 77))
            var file = HandMadeFile((0..<6).map { _ in maker.block(0) }.joined())
            file.notes = maker.notes
            file.comments = maker.comments
            file.headers = [p(maker.word())]
            let manuscript = try file.read()
            var structure = manuscript.structure()
            var ids = IdentityMaker.repeatable(seed)
            for answer in WordStructure.BlankLines.allCases {
                structure.treatBlankLines(as: answer)
                let result = try manuscript.makeProject(structure, ids: &ids)
                let problems = result.project.problems()
                let everything = result.project.allWords + " " + result.report.allWords
                let missing = maker.expected.filter { !everything.contains($0) }
                if !missing.isEmpty || !problems.isEmpty {
                    Issue.record("Missing \(missing), problems \(problems) (seed \(seed))\n\(file.xml)\n\(file.notes ?? "")\n\(file.comments ?? "")")
                    return
                }
            }
        }
    }
}
