import Foundation
import ProjectModel
import Testing
@testable import WordFiles

/// A piece of a Word file on the clipboard goes through the reader that opens whole ones.
@Suite("Pasting a piece of a Word file")
struct PastedTextTests {
    @Test("Tables, text boxes and lettering come along as paragraphs, notes as notes, and the rest is named")
    func piece() throws {
        let picture = TestPicture.make(3)
        var file = HandMadeFile("""
            <w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr>\(r("The quay"))</w:p>\
            <w:p>\(r("Salt", "<w:b/>"))<w:r><w:footnoteReference w:id="2"/></w:r>\(r(" water."))<w:r><w:commentReference w:id="0"/></w:r>\
            <w:r><w:pict><v:shape><v:textbox><w:txbxContent>\(p("In a box."))</w:txbxContent></v:textbox></v:shape></w:pict></w:r></w:p>\
            <w:tbl><w:tr><w:tc>\(p("left"))</w:tc><w:tc>\(p("right"))</w:tc></w:tr></w:tbl>\
            <w:p><w:r><w:drawing><wp:inline><wp:docPr id="1" name="x" descr="A boat"/><a:graphic><a:graphicData><pic:pic><pic:blipFill><a:blip r:embed="i"/></pic:blipFill></pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r></w:p>
            """)
        file.notes = "<w:footnote w:id=\"2\">\(p("From the sea."))</w:footnote>"
        file.comments = "<w:comment w:id=\"0\">\(p("Really?"))</w:comment>"
        file.links = [("i", "image", "media/i.png", false)]
        file.files = ["word/media/i.png": picture]
        let text = try #require(PastedText.word(file.data()))
        #expect(text.fragment.lines.map(\.inlines.plainWords) == ["The quay", "Salt [From the sea.] water.", "In a box.", "left", "right", "[A boat]"])
        #expect(text.fragment.lines.map { $0.header?.kind } == [.heading, nil, nil, nil, nil, nil])
        #expect(Array(text.pictures.values) == [picture])
        #expect(text.report.leftBehind == "1 comment didn’t come across. It’s still in the original.")
    }

    @Test("The quiet line stays one line")
    func sentences() {
        var report = WordReport()
        #expect(report.leftBehind == nil)
        // What only changed its looks is no news here.
        report.add(.insertedFiles)
        #expect(report.leftBehind == nil)
        report.add(.comments, count: 1200)
        #expect(report.leftBehind == "\(1200.formatted(.number)) comments didn’t come across. They’re still in the original.")
        report.add(.drawings)
        #expect(report.leftBehind == "\(["\(1200.formatted(.number)) comments", "1 drawing or chart"].formatted(.list(type: .and))) didn’t come across. They’re still in the original.")
        for subject in WordReport.Subject.allCases { report.add(subject) }
        #expect((report.leftBehind?.count ?? 0) < 260)
        report = WordReport()
        report.add(.missingPictures, count: 2)
        #expect(report.leftBehind == "The files of 2 pictures are missing, so only their descriptions are here.")
    }

    @Test("A picture that was removed on purpose is not called missing")
    func removedPictures() throws {
        var ids = IdentityMaker(Dice(78))
        let names = try (1...3).map { try #require(AssetName(data: Data("drawing \($0)".utf8), fileExtension: "png")) }
        let fragment = Fragment(lines: [.init(inlines: names.map { .picture(Picture(id: ids.make(), asset: $0)) })])
        func said(there: Range<Int> = 0..<0, removed: Range<Int> = 0..<0) -> String? {
            let files = Dictionary(uniqueKeysWithValues: there.map { (names[$0], Data("drawing \($0 + 1)".utf8)) })
            return PastedText(fragment, pictures: files, removed: Set(names[removed])).report.leftBehind
        }
        #expect(said(there: 0..<3) == nil && said(there: 0..<3, removed: 0..<3) == nil)
        #expect(said(there: 0..<2, removed: 2..<3) == "1 picture was removed earlier, so only its description is here.")
        #expect(said(removed: 0..<3) == "3 pictures were removed earlier, so only their descriptions are here.")
        #expect(said(there: 0..<1, removed: 1..<2)
            == "The file of 1 picture is missing, so only its description is here. 1 picture was removed earlier, so only its description is here.")
        // The book it goes to has two of them itself, and shows them.
        let text = PastedText(fragment, removed: Set(names[1...])), there = text.arriving { $0 != names[2] }
        #expect(text.removed == Set(names[1...]) && there.removed == [names[2]])
        #expect(there.report.leftBehind == "1 picture was removed earlier, so only its description is here.")
        #expect(text.arriving { _ in true }.report.leftBehind == nil)
    }

    @Test("Whatever is left out of a Word file has a name here", arguments: WordReport.Subject.allCases)
    func named(_ subject: WordReport.Subject) {
        var report = WordReport()
        report.add(subject)
        // Macros are not words, and details about a whole file are not about the piece that was copied.
        var quiet: Set<WordReport.Subject> = [.macros, .documentDetails]
        // These belong to making a Word file.
        quiet.formUnion([.unplacedSections, .unwrittenScenes, .emptySections, .privateDecisions, .storyRecord, .unknownElements, .unknownStyles, .controlCharacters])
        // And these to Fountain files. Nobody pastes one as a file.
        quiet.formUnion([.scriptNotes, .setAside, .synopses, .scriptSections, .sceneNumbers, .footnotesWithoutPlace, .picturesWithoutPlace])
        #expect((report.leftBehind == nil) == (report.lines[0].outcome != .leftOut || quiet.contains(subject)), "\(subject)")
    }

    @Test("Damaged or strange data is nothing, never a crash")
    func damaged() {
        var dice = Dice(77)
        for seed in 0..<200 {
            let noise = Data((0..<dice.roll(300)).map { _ in UInt8(truncatingIfNeeded: dice.next()) })
            let start = ["{\\rtf1", "{\\rtf1{\\pict\\pngblip\\bin99999999 ", "<html><p><b>", "PK\u{3}\u{4}", "rtfd", "{\\rtf1{\\footnote{{{\\u-99999999999 "][seed % 6]
            let data = Data(start.utf8) + noise
            _ = PastedText.word(data); _ = PastedText.richText(data); _ = PastedText.richTextWithPictures(data)
            _ = PastedText.webPage(data); _ = PastedText.picture(data)
        }
        #expect(PastedText.word(Data()) == nil && PastedText.picture(Data("no".utf8)) == nil)
        let nested = Data(("{\\rtf1 " + String(repeating: "{\\b ", count: 240) + "deep").utf8)
        #expect(PastedText.richText(nested)?.fragment.lines.map(\.inlines.plainWords) == ["deep"])
        let deep = Data(("{\\rtf1 " + String(repeating: "{\\b ", count: 200_000) + "deep").utf8)
        _ = PastedText.richText(deep)
        _ = PastedText.webPage(Data((String(repeating: "<div>", count: 200_000) + "deep").utf8))
    }
}
