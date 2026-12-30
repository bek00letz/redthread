import AppKit
import InventedText
import ProjectModel
import ProjectSession
import Testing
@testable import ProjectEditor

@Suite("Quotation marks on the page", .serialized) @MainActor
struct QuoteTests {
    /// A page with these paragraphs. "#" stands for a footnote, and ">" at the start makes a quote.
    private func bench(_ lines: [String], _ language: LanguageTag = "en", width: CGFloat = 760) throws -> Bench {
        var ids = IdentityMaker(InventedText.Dice(21))
        var project = Project(id: ids.make(), language: language)
        let chapter = try project.addSection(role: .chapter, ids: &ids)
        let blocks = lines.map { line in
            var inlines: [Inline] = []
            for (index, piece) in line.drop(while: { $0 == ">" }).split(separator: "#", omittingEmptySubsequences: false).enumerated() {
                if index > 0 { inlines.append(.footnote(Footnote(id: ids.make(), content: [TextBlock(id: ids.make(), text: "See the ledger.")]))) }
                if !piece.isEmpty { inlines.append(.text(ExactString(String(piece)), .none)) }
            }
            return TextBlock(header: BlockHeader(id: ids.make(), kind: line.hasPrefix(">") ? .quote : .paragraph), inlines: inlines)
        }
        try project.setSection(ProjectSection(header: project.sections[chapter]!.header, scenes: [ProjectScene(id: ids.make(), blocks: blocks)]))
        let bench = try Bench(project, size: NSSize(width: width, height: 700))
        bench.check()
        return bench
    }

    private func marks(_ bench: Bench) -> [String] { bench.editor.quoteMarks.map(\.words) }

    /// Where each mark is on the page, and the letter it belongs to.
    private func places(_ bench: Bench) throws -> [(mark: NSRect, letter: NSRect, last: NSRect)] {
        let page = bench.page, manager = try #require(page.layoutManager), container = try #require(page.textContainer)
        func box(_ position: Int) -> NSRect {
            let glyph = manager.glyphIndexForCharacter(at: position), line = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let font = bench.editor.storage.attribute(.font, at: position, effectiveRange: nil) as? NSFont
            let width = font?.advancement(forCGGlyph: manager.cgGlyph(at: glyph)).width ?? 0
            return NSRect(x: line.minX + manager.location(forGlyphAt: glyph).x, y: line.minY, width: width, height: line.height)
                .offsetBy(dx: page.textContainerOrigin.x, dy: page.textContainerOrigin.y)
        }
        return bench.editor.quoteMarks.map { mark in
            let place = page.place(of: mark, bench.editor.look, manager, container)
            return (NSRect(x: place.baseline.x, y: place.baseline.y - 1, width: place.width, height: 1), box(mark.position), box(max(0, mark.position - 1)))
        }
    }

    @Test("Stand beside the words, on their line, and take no room from them")
    func standBeside() throws {
        let long = "Nobody owns the tide, nor the mud it leaves behind, whatever the harbour office has written on the wall about it, and in what colour."
        for (language, text, isRightToLeft) in [("en", long, false), ("fr", long, false), ("ja", "潮は誰のものでもない。", false), ("he", "הגאות לא שייכת לאף אחד.", true)] as [(LanguageTag, String, Bool)] {
            for width in [420, 900] as [CGFloat] {
                let bench = try bench(["Before.", ">" + text, "After."], language, width: width)
                let places = try places(bench)
                #expect(places.count == 2)
                guard let first = places.first, let last = places.last else { continue }
                for place in [first, last] {
                    #expect(place.mark.minX >= bench.page.sideMargin && place.mark.maxX <= bench.page.bounds.width - bench.page.sideMargin)
                    #expect(place.mark.minY > place.letter.minY && place.mark.minY < place.letter.maxY)
                }
                if isRightToLeft {
                    #expect(abs(first.mark.minX - first.letter.maxX) < 1.5)
                    #expect(abs(last.mark.maxX - last.last.minX) < 1.5)
                } else {
                    #expect(abs(first.mark.maxX - first.letter.minX) < 1.5)
                    #expect(abs(last.mark.minX - last.last.maxX) < 1.5)
                }
            }
        }
    }

    @Test("Are never part of the text")
    func notText() throws {
        let bench = try bench(["Before.", ">Nobody owns the tide.", ">Nor the mud.", "After."])
        #expect(marks(bench) == ["“", "“", "”"])
        #expect(bench.editor.storage.string == "Before.\nNobody owns the tide.\nNor the mud.\nAfter.\n")
        #expect(bench.current.blocks.flatMap(\.inlines).count == 4)
        bench.page.selectAll(nil)
        bench.page.copy(nil)
        bench.check()
    }

    @Test("Come and go while the author types, and marks typed by hand are never doubled")
    func typing() throws {
        let bench = try bench([">"])
        // An empty quote has nothing to put marks around.
        #expect(marks(bench) == [])
        bench.type("Low")
        bench.check()
        #expect(marks(bench) == ["“", "”"])
        bench.type(" water ")
        bench.check()
        #expect(try places(bench).last?.mark.minX ?? 0 >= bench.page.sideMargin)
        bench.page.insertNewline(nil)
        bench.editor.setElement(try #require(ProjectForm.named(.novel).elements.first { $0.kind == .quote }))
        #expect(marks(bench) == ["“", "”"])
        bench.type("Second")
        bench.check()
        #expect(marks(bench) == ["“", "“", "”"])
        bench.select(0)
        bench.type("“")
        bench.check()
        #expect(marks(bench) == ["“", "”"])
        bench.select(bench.text.utf16.count - 1)
        bench.type("”")
        bench.check()
        #expect(marks(bench) == [])
        while bench.session.undoName != nil { bench.session.undo(); bench.check() }
    }

    @Test("The closing mark goes before the number of a footnote", arguments: ["en", "fr", "he"] as [LanguageTag])
    func footnote(_ language: LanguageTag) throws {
        let isRightToLeft = language == "he"
        let bench = try bench([isRightToLeft ? ">הגאות לא שייכת לאף אחד.##" : ">Nobody owns the tide.##"], language)
        let place = try #require(try places(bench).last), manager = try #require(bench.page.layoutManager)
        let position = try #require(bench.editor.quoteMarks.last).position
        let note = manager.location(forGlyphAt: manager.glyphIndexForCharacter(at: position + 1)).x + bench.page.sideMargin
        if isRightToLeft {
            #expect(abs(place.mark.maxX - place.letter.minX) < 0.5)
            #expect(note <= place.mark.minX + 0.5)
        } else {
            #expect(abs(place.mark.minX - place.letter.maxX) < 0.5)
            #expect(note >= place.mark.maxX - 0.5)
        }
        // Typing on behind the mark keeps the room for it.
        bench.select(position + 1)
        bench.type(" It never")
        bench.check()
        bench.select(position)
        bench.page.deleteBackward(nil)
        bench.check()
    }

    @Test("Follow the language, also when it changes")
    func language() throws {
        let bench = try bench([">Nobody owns the tide."])
        try bench.session.change("Language") { project, _ in
            try project.updateSection(bench.editor.section) { $0.language = "ro" }
            return nil
        }
        bench.check()
        #expect(marks(bench) == ["„", "”"])
        bench.session.undo()
        #expect(marks(bench) == ["“", "”"])
    }
}
