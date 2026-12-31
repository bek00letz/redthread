import Foundation
import ProjectModel
import Testing
@testable import WordFiles

/// The rule for a Word file: every part of it that holds words and isn't brought over ends up in the report. It has to
/// hold for things nobody thought of, so most names here are invented.
@Suite("Words in places nobody thought of")
struct LeftoverTests {
    private struct Maker {
        var dice: Dice
        var expected: [String] = []

        mutating func word() -> String {
            expected.append("wo\(expected.count)rd")
            return expected[expected.count - 1]
        }

        mutating func name() -> String { dice.pick(["w:zork", "q:thing", "w:futureText", "a:novelty", "v:newShape", "m:newMath", "wps:next", "w:r", "w:p", "w:drawing", "w:pict", "w:object", "w:pPr", "w:sdtPr", "w:rPr", "w:tblPr", "w:hyperlink", "w:del", "w:ruby", "w:fldChar"]) }

        /// A sentence of two words counts anywhere. One word alone only where the name says that it is meant to be read.
        mutating func attribute() -> String {
            switch dice.roll(10) {
            case 0: " w:string=\"\(word())\""
            case 1: " descr=\"\(word())\""
            case 2: " w:displayText=\"\(word())\""
            case 3: " q:remark=\"\(spelled(word())) \(spelled(word()))\""
            default: ""
            }
        }

        /// Two words that are only letters, which is how a sentence is told from a code.
        mutating func spelled(_ word: String) -> String {
            expected.removeLast()
            let letters = String(word.dropFirst(2).dropLast(2).compactMap { $0.wholeNumberValue }.map { "abcdefghij"[$0] })
            expected.append("so\(letters)me")
            return expected[expected.count - 1]
        }

        mutating func thing(_ depth: Int) -> String {
            if depth > 5 { return word() }
            let name = name()
            let inside = (0..<dice.roll(4)).map { _ in dice.chance(40) ? word() : thing(depth + 1) }.joined()
            return "<\(name)\(attribute())>\(inside)</\(name)>"
        }

        mutating func body() -> String {
            (0..<4).map { _ in
                switch dice.roll(5) {
                case 0: "<w:p>\(thing(0))</w:p>"
                case 1: "<w:p><w:r>\(thing(0))<w:t>\(word())</w:t></w:r></w:p>"
                case 2: "<w:tbl><w:tr><w:tc><w:p>\(thing(0))</w:p></w:tc></w:tr></w:tbl>"
                case 3: "\(word())\(p(word()))"
                default: thing(0)
                }
            }.joined()
        }
    }

    @Test("Every word is in the book or in the report, whatever is around it", arguments: 0..<4)
    func anything(_ batch: Int) throws {
        for seed in UInt64(batch * 250)..<UInt64((batch + 1) * 250) {
            var maker = Maker(dice: Dice(seed &+ 4000))
            var file = HandMadeFile(maker.body())
            file.names += " xmlns:q=\"urn:nobody-knows\""
            file.notes = "<w:footnote w:id=\"5\">\(p(maker.word()))\(maker.thing(1))</w:footnote>"
            file.comments = "<w:comment w:id=\"6\">\(maker.thing(1))</w:comment>"
            file.headers = ["<w:p>\(maker.thing(1))</w:p>"]
            file.links = [("x1", maker.dice.pick(["whoKnows", "customXml", "chart", "diagramData"]), "odd/part.xml", false)]
            file.files = [
                "word/odd/part.xml": Data("<n:a xmlns:n=\"urn:n\"><n:b>\(maker.word())</n:b><n:c n:remark=\"\(maker.spelled(maker.word())) \(maker.spelled(maker.word()))\"/></n:a>".utf8),
                "elsewhere/lost.xml": Data("<lost>\(maker.word())</lost>".utf8),
                "elsewhere/page.html": Data("<p>\(maker.word())</p>".utf8),
                "elsewhere/story.rtf": Data("{\\rtf1\\ansi \(maker.word()){\\footnote \(maker.word())}}".utf8),
                "elsewhere/inner.docx": try HandMadeFile(p(maker.word()) + maker.thing(1).replacingOccurrences(of: "q:", with: "w:")).data(),
            ]
            for purpose in [BodyReader.Purpose.book, .passage] {
                let manuscript = try WordManuscript.read(file.data(), limits: .standard, for: purpose)
                var ids = IdentityMaker.repeatable(seed)
                let result = try manuscript.makeProject(manuscript.structure(), ids: &ids)
                let everything = result.project.allWords + " " + result.report.allWords
                let missing = maker.expected.filter { !everything.contains($0) }
                if !missing.isEmpty || !result.project.problems().isEmpty {
                    Issue.record("Missing \(missing) for \(purpose) (seed \(seed))\n\(file.xml)\n\(file.notes ?? "")\n\(file.comments ?? "")\n\(file.headers)")
                    return
                }
            }
        }
    }

    private func imported(_ body: String, _ change: (inout HandMadeFile) throws -> Void = { _ in }) throws -> WordImport {
        var file = HandMadeFile(body)
        try change(&file)
        return try file.imported()
    }

    private func texts(_ result: WordImport) -> [String] { result.project.sceneTexts.flatMap { $0 } }

    @Test("Lettering drawn as a picture is in the report")
    func lettering() throws {
        let result = try imported("<w:p><w:r><w:pict><v:shape><v:textpath string=\"The Salt Ferry\"/></v:shape></w:pict></w:r></w:p>" + p("Text."))
        #expect(result.report.texts(.drawings) == ["The Salt Ferry"])
        #expect(result.report.count(.unrecognised) == 0)
    }

    @Test("A drop-down field brings the choice it shows, and names the others")
    func choices() throws {
        func field(_ settings: String, _ shown: String = "") -> String {
            "<w:p>\(r("Wind: "))<w:r><w:fldChar w:fldCharType=\"begin\"><w:ffData><w:ddList>\(settings)<w:listEntry w:val=\"north\"/><w:listEntry w:val=\"south\"/></w:ddList></w:ffData></w:fldChar></w:r><w:r><w:instrText>FORMDROPDOWN</w:instrText></w:r>\(shown)<w:r><w:fldChar w:fldCharType=\"end\"/></w:r>\(r("."))</w:p>"
        }
        let old = try imported(field("<w:result w:val=\"1\"/>") + field(""))
        #expect(texts(old) == ["Wind: south.", "Wind: north."])
        #expect(old.report.texts(.fieldChoices) == ["north", "south"])
        // Some programs write the choice into the text too. It is there once.
        let twice = try imported(field("", "<w:r><w:fldChar w:fldCharType=\"separate\"/></w:r>" + r("north")))
        #expect(texts(twice) == ["Wind: north."])
        let new = try imported("""
            <w:p><w:sdt><w:sdtPr><w:dropDownList><w:listItem w:displayText="Low tide" w:value="1"/><w:listItem w:displayText="High tide" w:value="2"/></w:dropDownList></w:sdtPr>\
            <w:sdtContent>\(r("High tide"))</w:sdtContent></w:sdt></w:p>
            """)
        #expect(texts(new) == ["High tide"])
        #expect(new.report.texts(.fieldChoices) == ["Low tide"])
        #expect(new.report.count(.unrecognised) == 0)
    }

    @Test("A file inside the document becomes part of its text, whatever kind it is")
    func inserted() throws {
        var inner = HandMadeFile("<w:p>\(r("From Word."))<w:r><w:footnoteReference w:id=\"2\"/></w:r></w:p>")
        inner.notes = "<w:footnote w:id=\"2\">\(p("A note in there."))</w:footnote>"
        let picture = TestPicture.make(5)
        var file = HandMadeFile(p("Before.") + ["a", "b", "c", "d", "e"].map { "<w:altChunk r:id=\"\($0)\"/>" }.joined() + p("After."))
        file.links = [("a", "aFChunk", "a.html", false), ("b", "aFChunk", "b.rtf", false), ("c", "aFChunk", "c.docx", false), ("d", "aFChunk", "d.txt", false), ("e", "aFChunk", "e.mht", false)]
        file.files = [
            "word/a.html": Data("<html><style>p{}</style><h2>A heading</h2><p>From <i>the web</i>.<img alt=\"A boat\" src=\"data:image/png;base64,\(picture.base64EncodedString())\"></p></html>".utf8),
            "word/b.rtf": Data(#"{\rtf1\ansi From rich text.{\footnote With a note.}\par}"#.utf8),
            "word/c.docx": try inner.data(),
            "word/d.txt": Data("Plain\nwords".utf8),
            "word/e.mht": Data("MIME-Version: 1.0\n\n<html>odd</html>".utf8),
        ]
        let result = try file.imported()
        #expect(try file.read().paragraphs.map(\.text) == ["Before.", "A heading", "From the web.", "From rich text.", "From Word.", "Plain", "words", "After."])
        #expect(result.project.allWords.contains("With a note.") && result.project.allWords.contains("A note in there.") && result.project.allWords.contains("A boat"))
        #expect(Array(result.pictures.values) == [picture])
        #expect(result.report.count(.insertedFiles) == 4)
        #expect(result.report.texts(.embeddedObjects) == ["e.mht"])
    }

    @Test("A file that holds itself again and again ends somewhere")
    func nested() throws {
        var file = HandMadeFile(p("innermost"))
        for depth in 0..<6 {
            var outer = HandMadeFile(p("depth \(depth)") + "<w:altChunk r:id=\"a\"/>")
            outer.links = [("a", "aFChunk", "a.docx", false)]
            outer.files = ["word/a.docx": try file.data()]
            file = outer
        }
        let result = try file.imported()
        #expect(texts(result) == ["depth 5", "depth 4", "depth 3", "depth 2"])
        #expect(result.report.texts(.embeddedObjects) == ["a.docx"])
    }

    @Test("The words of a chart and a diagram are in the report")
    func charts() throws {
        func graphic(_ inside: String) -> String { "<w:p><w:r><w:drawing><wp:inline><wp:docPr id=\"1\" name=\"Chart 1\" descr=\"\"/><a:graphic><a:graphicData>\(inside)</a:graphicData></a:graphic></wp:inline></w:drawing></w:r></w:p>" }
        let result = try imported(graphic("<c:chart xmlns:c=\"urn:c\" r:id=\"c\"/>") + graphic("<d:relIds xmlns:d=\"urn:d\" r:dm=\"d\" r:lo=\"l\"/>") + p("Text.")) { file in
            file.links = [("c", "chart", "charts/chart1.xml", false), ("d", "diagramData", "diagrams/data1.xml", false), ("l", "diagramLayout", "diagrams/layout1.xml", false)]
            file.files = [
                "word/charts/chart1.xml": Data("<c:chart xmlns:c=\"urn:c\"><c:f>Sheet1!$A$1</c:f><c:v>Herring landed</c:v></c:chart>".utf8),
                "word/charts/_rels/chart1.xml.rels": Data("<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"x\" Type=\"http://x/package\" Target=\"../embeddings/numbers.xlsx\"/></Relationships>".utf8),
                "word/embeddings/numbers.xlsx": Data("PK".utf8),
                "word/diagrams/data1.xml": Data("<d:m xmlns:d=\"urn:d\"><d:t>Who owes whom</d:t></d:m>".utf8),
                "word/diagrams/layout1.xml": Data("<d:m xmlns:d=\"urn:d\"><d:t>Basic Cycle</d:t></d:m>".utf8),
            ]
        }
        #expect(result.report.texts(.drawings) == ["Herring landed", "Who owes whom"])
        #expect(result.report.lines(.leftOut).map(\.subject) == [.drawings])
    }

    @Test("What was written about the document is in the report, and what the book says anyway isn't")
    func details() throws {
        let result = try imported(p("The harbour kept two ledgers.")) { file in
            file.about = "<cp:coreProperties xmlns:cp=\"http://schemas.openxmlformats.org/package/2006/metadata/core-properties\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\"><dc:title>T</dc:title><cp:keywords>tide, salt</cp:keywords><dc:description>two ledgers</dc:description></cp:coreProperties>"
        }
        #expect(result.report.texts(.documentDetails) == ["tide, salt"])
    }

    @Test("The parts every Word file has cause no alarm")
    func ordinary() throws {
        let result = try imported("""
            <w:p w:rsidR="00A1" w14:paraId="1"><w:pPr><w:rPr><w:rFonts w:ascii="Times New Roman" w:hAnsi="Times New Roman"/></w:rPr></w:pPr>\
            \(r("Text.", "<w:rFonts w:ascii=\"Times New Roman\"/><w:lang w:val=\"en-US\"/>"))\
            <w:r><w:drawing><wp:anchor><wp:positionH relativeFrom="column"><wp:posOffset>1200</wp:posOffset></wp:positionH><wp:docPr id="1" name="Picture 1" descr="A boat"/>\
            <a:graphic><a:graphicData><pic:pic><pic:nvPicPr><pic:cNvPr id="1" name="My Boat" descr="A boat"/></pic:nvPicPr><pic:blipFill><a:blip r:embed="i"/></pic:blipFill></pic:pic></a:graphicData></a:graphic>\
            <wp14:sizeRelH xmlns:wp14="urn:wp14"><wp14:pctWidth>0</wp14:pctWidth></wp14:sizeRelH></wp:anchor></w:drawing></w:r></w:p>
            """) { file in
            file.links = [("i", "image", "media/i.png", false), ("s", "settings", "settings.xml", false), ("t", "theme", "theme/theme1.xml", false), ("x", "customXml", "../customXml/item1.xml", false)]
            file.files = [
                "word/media/i.png": TestPicture.make(1), "word/settings.xml": Data("<w:settings xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\"/>".utf8),
                "word/theme/theme1.xml": Data("<t name=\"Office Theme\">x</t>".utf8), "docProps/app.xml": Data("<Properties><Application>Microsoft Office Word</Application></Properties>".utf8),
                "customXml/item1.xml": Data("<b:Sources SelectedStyle=\"\\APASixthEditionOfficeOnline.xsl\" StyleName=\"APA\" xmlns:b=\"urn:b\"/>".utf8),
            ]
            file.names += " xmlns:w14=\"urn:w14\""
        }
        #expect(result.report.lines(.leftOut) == [])
    }
}

extension String {
    fileprivate subscript(_ index: Int) -> Character { self[self.index(startIndex, offsetBy: index)] }
}
