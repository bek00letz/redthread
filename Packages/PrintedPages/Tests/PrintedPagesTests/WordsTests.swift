import BookSamples
import Foundation
import PDFKit
import ProjectFile
import ProjectModel
import Testing
@testable import PrintedPages

/// Nothing gets lost on the way to a page, and nothing is added.
@MainActor @Suite struct WordsTests {
    /// Everything with letters that an author can see. Spaces end lines, so they don't count.
    private func letters(_ words: String) -> String {
        String(String.UnicodeScalarView(words.unicodeScalars.filter {
            !$0.properties.isWhitespace && $0.properties.generalCategory != .control && $0 != "\u{FFFC}"
        }))
    }

    /// Every paragraph that belongs on a page, footnotes and captions included.
    private func blocks(_ project: Project) -> [TextBlock] {
        func all(_ block: TextBlock) -> [TextBlock] {
            [block] + block.inlines.flatMap { inline -> [TextBlock] in
                switch inline {
                case .footnote(let footnote): footnote.content.flatMap(all)
                case .picture(let picture): picture.caption.flatMap(all)
                default: []
                }
            }
        }
        return [OutlineZone.front, .body, .back].flatMap { project.outline.sections(in: $0) }.compactMap { project.sections[$0] }
            .flatMap { $0.opening + $0.scenes.flatMap(\.blocks) }.flatMap(all)
    }

    @Test(arguments: ProjectForm.all.map(\.id)) func sameWordsOutAsIn(_ form: FormID) throws {
        for seed in 0..<40 {
            var maker = RandomBook(seed: UInt64(seed))
            let rules = ProjectForm.named(form), project = try maker.make(form)
            let design = rules.isScript ? form == .stagePlay ? PageDesign.stagePlay(.a4) : .screenplay(.a4) : seed.isMultiple(of: 2) ? .manuscript(.letter) : .book(.a5)
            let book = try PrintedPages(project, design: design, pictures: RandomBook.picture)
            var found: [BlockID: String] = [:], titles: [SectionID: String] = [:]
            for line in book.pages.flatMap(\.lines) {
                let text = book.texts[line.text], words = text.authorsWords(line.range)
                if let block = text.block { found[block, default: ""] += words } else if let section = text.section { titles[section, default: ""] += words }
            }
            let expected = blocks(project)
            for block in expected {
                // A name of a script stands in capitals, one for each letter.
                let shown = block.pieces(nil, in: rules, block.header.language ?? project.language).map { if case .words(let words, _, _) = $0 { words } else { "" } }.joined()
                let isCapital = rules.shown(block.kind) == .inCapitals
                #expect(letters(found[block.id] ?? "").utf16.count == letters(block.plainText).utf16.count, "seed \(seed)")
                #expect(isCapital || letters(found[block.id] ?? "") == letters(shown), "seed \(seed)")
            }
            #expect(Set(found.keys).isSubset(of: expected.map(\.id)), "seed \(seed)")
            for zone in [OutlineZone.front, .body, .back] {
                for id in project.outline.sections(in: zone) {
                    #expect(letters(titles[id] ?? "") == letters(project.sections[id]?.header.title.string ?? ""), "seed \(seed)")
                }
            }
            for id in project.outline.sections(in: .unplaced) { #expect(titles[id] == nil && !book.chapters.contains { $0.section == id }) }
        }
    }

    /// A click on a page has to find the place in the text.
    @Test func everyLetterKnowsWhereItCameFrom() throws {
        for seed in 100..<160 {
            var maker = RandomBook(seed: UInt64(seed))
            let project = try maker.make(.novel), book = try PrintedPages(project, design: .book(.a5), pictures: RandomBook.picture)
            let rules = ProjectForm.named(.novel), written = Dictionary(uniqueKeysWithValues: blocks(project).map { ($0.id, $0) })
            for text in book.texts {
                guard let id = text.block, let block = written[id] else { continue }
                // A name on a page of script stands in capitals, those of its language, each in the place of its letter.
                let isCapital = rules.shown(block.kind) == .inCapitals
                let seen = isCapital ? TextBlock(header: block.header, inlines: rules.shown(block, language: text.language)) : block
                let own = Array(seen.plainText.utf16)
                #expect(own.count == block.plainText.utf16.count, "seed \(seed)")
                for run in text.runs {
                    guard let source = run.source else { continue }
                    let there = String(decoding: own[source..<source + run.range.count], as: UTF16.self)
                    #expect(letters(there) == letters(text.words(run.range)), "seed \(seed)")
                }
            }
        }
    }

    /// No line of a random book leaves its page, whatever is in it.
    @Test func everythingStaysOnThePage() throws {
        for seed in 200..<260 {
            var maker = RandomBook(seed: UInt64(seed))
            let project = try maker.make(.novel), design = seed.isMultiple(of: 2) ? PageDesign.manuscript(.a4) : .book(.digest)
            let book = try PrintedPages(project, design: design, pictures: RandomBook.picture)
            for page in book.pages {
                #expect((page.lines.isEmpty && page.pictures.isEmpty) == (page.kind == .blank), "seed \(seed)")
                for picture in page.pictures {
                    #expect(picture.x > -0.01 && picture.x + picture.width < design.textWidth + 0.01, "seed \(seed)")
                    #expect(picture.y > design.margins.top - 0.01 && picture.y + picture.height < design.size.height - design.margins.bottom + 0.01, "seed \(seed)")
                    // No line runs through it.
                    if picture.linesBefore > 0 { #expect(page.lines[picture.linesBefore - 1].y < picture.y, "seed \(seed)") }
                    if picture.linesBefore < page.lines.count { #expect(page.lines[picture.linesBefore].y > picture.y + picture.height, "seed \(seed)") }
                }
                for (index, line) in page.lines.enumerated() {
                    #expect(line.y <= design.size.height - design.margins.bottom + 0.01, "seed \(seed)")
                    if index > 0 { #expect(line.y > page.lines[index - 1].y, "seed \(seed)") }
                    let edges = book.edges(line)
                    // A space at the end of a line may stand in the margin, where nobody sees it.
                    #expect(edges.start > -1 && edges.end < design.textWidth + design.textSize, "seed \(seed): \(book.lines(page)[index])")
                }
                if let start = page.notesStart, start > 0, let rule = page.noteRule { #expect(rule > page.lines[start - 1].y && rule < page.lines[start].y) }
            }
        }
    }

    /// What a reader copies out of the PDF is what the author wrote.
    @Test func thePDFHasTheWords() throws {
        var book = Book(), dice = Dice(3)
        for number in 1...3 {
            let paragraphs = (0..<30).map { _ in book.block(Filler.sentence(&dice, 5 + dice.roll(60))) }
            try book.add(ExactString("Night \(number)"), .chapter, [paragraphs])
        }
        let pages = try PrintedPages(book.project, design: .manuscript(.a4))
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        try pages.writePDF(to: url)
        let file = try #require(PDFDocument(url: url))
        #expect(file.pageCount == pages.pages.count)
        #expect(file.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String == "The salt road")
        #expect(file.documentAttributes?[PDFDocumentAttribute.authorAttribute] as? String == "A. Writer")
        let outline = try #require(file.outlineRoot)
        #expect((0..<outline.numberOfChildren).map { outline.child(at: $0)?.label } == ["Night 1", "Night 2", "Night 3"])
        for (index, page) in pages.pages.enumerated() {
            let words = letters(file.page(at: index)?.string ?? "")
            for line in pages.lines(page) { #expect(words.contains(letters(line)), "page \(index + 1): \(line)") }
            if let number = page.number { #expect(words.contains("THESALTROAD/\(number)")) }
        }
    }

    @Test func whatIsNotShownIsSaid() throws {
        var book = Book(), other = Book("Another")
        let gull = try #require(AssetName(data: Data("gull".utf8), fileExtension: "png"))
        let picture = Picture(id: book.ids.make(), asset: gull, placement: .inText, alternativeText: "A gull", caption: [book.block("The gull")])
        let nested = Footnote(id: book.ids.make(), content: [book.block("Inside")])
        let note = Footnote(id: book.ids.make(), content: [TextBlock(header: BlockHeader(id: book.ids.make()), inlines: [.text("Outside", .none), .footnote(nested)])])
        var link = Marks()
        link.link = "https://example.com"
        link.styles = ["sparkling"]
        let look = TextBlock(header: BlockHeader(id: book.ids.make()), inlines: [.text("Look\u{1}", link), .picture(picture), .footnote(note)])
        let step = book.block("Stir", "recipe-step")
        try book.add("One", .chapter, [[look, step]])
        try book.add("", .chapter, [])
        let later = book.block("Stays home")
        try book.add("Later", .loose, in: .unplaced, [[later]])
        let report = try PrintedPages(book.project, design: .book(.a5)).report
        for subject in [PageReport.Subject.unreadablePictures, .links, .unknownStyles, .invisibleCharacters, .nestedNotes, .unknownKinds, .emptySections, .unplacedSections] {
            #expect(report.count(subject) == 1, "\(subject)")
        }
        #expect(report.hasLosses)
        #expect(report.lines.first?.sentence == "One picture isn’t on the pages, because its file is missing or damaged.")
        #expect(report.lines.first?.texts == ["A gull"])
        try other.add("One", "Plain words.")
        #expect(try PrintedPages(other.project, design: .book(.a5)).report == PageReport())
    }

    /// iCloud can be slow. Whoever prints a book has to know that a chapter isn't in it.
    @Test func aChapterThatIsNotHereIsSaid() throws {
        var book = Book()
        try book.add("One", "Plain words.")
        let two = try book.add("Two", "More of them."), url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        var package = ProjectPackage(project: book.project)
        try package.save(to: url)
        try FileManager.default.removeItem(at: url.appending(path: "sections/\(two).json"))
        let pages = try PrintedPages(ProjectPackage.open(url).project, design: .manuscript(.a4))
        #expect(pages.report.count(.missingSections) == 1 && pages.report.hasLosses)
        #expect(pages.chapters.map(\.name) == ["One"])
    }
}
