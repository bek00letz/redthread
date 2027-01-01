import BookSamples
import CoreText
import Foundation
import ImageIO
import ProjectFile
import ProjectModel
import Testing
@testable import PrintedPages

/// How pages look. The numbers hold for the fonts named here, in the versions macOS 27 brings.
@MainActor @Suite struct PagesTests {
    private static let story = [
        "Nobody in Marrow End could remember a tide going out so far. By seven the boats lay on their sides in the mud like tired animals, and beyond them, where there should have been water, the old road had come up: two lines of black posts, and between them stones laid by people whose names were on no register in the parish.",
        "Ilse Varga stood on the harbour wall with her shoes in her hand. She had been told about the road all her life. Her aunt used to say it went to Saint Orrin and back in the time it takes to boil a ham, and that only a fool would try it without somebody waiting at the other end.",
        "Nobody was waiting at the other end. That was rather the point.",
    ]

    private func long(_ count: Int, seed: UInt64 = 1, words: Int = 60) throws -> Project {
        var book = Book(), dice = Dice(seed)
        let paragraphs = (0..<count).map { _ in book.block(Filler.sentence(&dice, 2 + dice.roll(words))) }
        try book.add("Low water", .chapter, [paragraphs])
        return book.project
    }

    // MARK: The same every time

    @Test func bookLinesAreAlwaysTheSame() throws {
        var book = Book()
        let blocks = Self.story.map { book.block($0) }
        try book.add("The crossing", .chapter, [blocks])
        let pages = try PrintedPages(book.project, design: .book(.a5))
        try #require(pages.font == "STIXTwoText Version 2.13 b171")
        #expect(pages.lines(pages.first) == [
            "Chapter 1", "The crossing",
            "Nobody in Marrow End could remember a tide going out so far. By", "seven the boats lay on their sides in the mud like tired animals, and be-",
            "yond them, where there should have been water, the old road had come", "up: two lines of black posts, and between them stones laid by people",
            "whose names were on no register in the parish.",
            "Ilse Varga stood on the harbour wall with her shoes in her hand. She", "had been told about the road all her life. Her aunt used to say it went to",
            "Saint Orrin and back in the time it takes to boil a ham, and that only a", "fool would try it without somebody waiting at the other end.",
            "Nobody was waiting at the other end. That was rather the point.",
        ])
    }

    @Test func manuscriptLinesAreAlwaysTheSame() throws {
        var book = Book()
        let blocks = Self.story.map { book.block($0) }
        try book.add("The crossing", .chapter, [blocks])
        let pages = try PrintedPages(book.project, design: .manuscript(.a4))
        try #require(pages.font == "TimesNewRomanPSMT Version 5.01.4x")
        #expect(pages.lines(pages.first) == [
            "Chapter 1", "The crossing",
            "Nobody in Marrow End could remember a tide going out so far. By seven the boats",
            "lay on their sides in the mud like tired animals, and beyond them, where there should have",
            "been water, the old road had come up: two lines of black posts, and between them stones laid",
            "by people whose names were on no register in the parish.",
            "Ilse Varga stood on the harbour wall with her shoes in her hand. She had been told",
            "about the road all her life. Her aunt used to say it went to Saint Orrin and back in the time",
            "it takes to boil a ham, and that only a fool would try it without somebody waiting at the", "other end.",
            "Nobody was waiting at the other end. That was rather the point.",
        ])
    }

    @Test func pagesEndWhereTheyAlwaysDid() throws {
        var novel = Book(), typed = Book()
        // Five lines, and then four and one again and again. A page of a book has room for 32, the first of a chapter for 22.
        let first = novel.block(Self.story[0]), rest = (0..<40).map { novel.block(Self.story[1 + $0 % 2]) }
        try novel.add("The crossing", .chapter, [[first] + rest])
        #expect(try PrintedPages(novel.project, design: .book(.a5)).pages.map(\.lines.count) == [2, 0, 2 + 22, 32, 31, 20])
        // Four, four and one. A sheet has room for 28, the first for 21, and no last line of a paragraph goes over alone.
        let all = (0..<36).map { typed.block(Self.story[$0 % 3]) }
        try typed.add("The crossing", .chapter, [all])
        #expect(try PrintedPages(typed.project, design: .manuscript(.a4)).pages.map(\.lines.count) == [2, 2 + 20, 27, 27, 27, 7])
    }

    @Test func twoRunsGiveTheSamePages() async throws {
        let project = try long(200)
        async let one = PageMaker.shared.pages(of: project, design: .book(.a5)) { _ in throw CocoaError(.fileNoSuchFile) }
        async let two = PageMaker.shared.pages(of: project, design: .book(.a5)) { _ in throw CocoaError(.fileNoSuchFile) }
        let (first, second) = try await (one, two)
        #expect(first.pages == second.pages && first.texts == second.texts)
    }

    @Test func anotherFontStandsInAndIsNamed() throws {
        var design = PageDesign.book(.a5)
        design.font = "NoSuchFont-Regular"
        let pages = try PrintedPages(long(3), design: design)
        #expect(pages.font.hasPrefix("TimesNewRomanPSMT "))
        #expect(pages.report.lines.map(\.subject) == [.missingFont])
        #expect(pages.report.lines.first?.texts == ["NoSuchFont-Regular"])
        #expect(!pages.report.hasLosses)
    }

    // MARK: Paragraphs

    @Test func firstLinesAreSetIn() throws {
        var book = Book()
        let scenes = [["One.", "Two.", "Three."], ["Four.", "Five."]].map { $0.map { book.block($0) } }
        try book.add("Low water", .chapter, scenes)
        func starts(_ design: PageDesign) throws -> [String: Double] {
            let pages = try PrintedPages(book.project, design: design), page = pages.first
            return Dictionary(uniqueKeysWithValues: zip(pages.lines(page), page.lines.map(\.x))).filter { $0.key.hasSuffix(".") }
        }
        #expect(try starts(.book(.a5)) == ["One.": 0, "Two.": 15, "Three.": 15, "Four.": 0, "Five.": 15])
        #expect(try starts(.manuscript(.a4)) == ["One.": 36, "Two.": 36, "Three.": 36, "Four.": 36, "Five.": 36])
    }

    @Test func aDesignCanHaveGapsInstead() throws {
        var book = Book(), design = PageDesign.book(.a5)
        design.paragraphs = .gap(0.5)
        try book.add("Low water", "One.", "Two.", "Three.")
        let page = try PrintedPages(book.project, design: design).first, lines = page.lines.suffix(3).map { $0 }
        #expect(lines.allSatisfy { $0.x == 0 })
        #expect(abs(lines[1].y - lines[0].y - 1.5 * design.leading) < 0.01 && abs(lines[2].y - lines[1].y - 1.5 * design.leading) < 0.01)
    }

    /// Both edges are straight, and no space is torn wide or squeezed shut.
    @Test func evenLinesReachBothEdges() throws {
        let pages = try PrintedPages(long(300, seed: 9), design: .book(.a5)), fonts = Fonts(pages.design)
        let look = SetText.Look(size: pages.design.textSize), space = CTFontGetSize(fonts.font(look)) * 0.25
        var count = 0
        for page in pages.pages {
            for line in page.lines where line.stretch != 0 {
                #expect(abs(pages.edges(line).end - pages.design.textWidth) < 0.05)
                #expect(line.stretch > -space * 0.3 && line.stretch < space * 1.5)
                count += 1
            }
        }
        #expect(count > 500)
    }

    /// A last line of one short word is avoided where the paragraph can end otherwise.
    @Test func aLastLineIsRarelyOneShortWord() throws {
        let pages = try PrintedPages(long(600, seed: 5, words: 90), design: .manuscript(.a4))
        let ends = Dictionary(grouping: pages.pages.flatMap(\.lines), by: \.text).values.filter { $0.count > 2 }.compactMap(\.last)
        let lonely = ends.filter { !pages.texts[$0.text].words($0.range).contains(" ") && $0.range.count < 10 }
        #expect(ends.count > 300)
        #expect(lonely.count * 50 < ends.count, "\(lonely.count) of \(ends.count)")
    }

    // MARK: Pages

    @Test(arguments: [PageDesign.book(.a5), .manuscript(.a4)]) func noLineOfAParagraphIsAlone(_ design: PageDesign) throws {
        let pages = try PrintedPages(long(300, seed: 4), design: design)
        let counts = Dictionary(grouping: pages.pages.flatMap(\.lines), by: \.text).mapValues(\.count)
        for (page, next) in zip(pages.pages, pages.pages.dropFirst()) {
            guard let last = page.lines.last, let first = next.lines.first, last.text == first.text, let all = counts[last.text] else { continue }
            #expect(page.lines.count { $0.text == last.text } > 1 && next.lines.count { $0.text == first.text } > 1, "\(all) lines")
        }
    }

    @Test func headingsStayWithTheirText() throws {
        for count in 20...60 {
            var book = Book()
            let blocks = (0..<count).map { book.block("Line \($0).") } + [book.block("The second night", .heading), book.block("It began.")]
            try book.add("Low water", .chapter, [blocks])
            let pages = try PrintedPages(book.project, design: .book(.a5))
            for page in pages.pages { #expect(pages.lines(page).last != "The second night", "\(count)") }
        }
    }

    /// An empty line at the edge of a page would be lost, so a sign is there.
    @Test func aSceneBreakCanAlwaysBeSeen() throws {
        var signs = 0
        for count in 10...60 {
            var book = Book()
            let scenes = [(0..<count).map { book.block("Line \($0).") }, [book.block("Later.")]]
            try book.add("Low water", .chapter, scenes)
            let pages = try PrintedPages(book.project, design: .book(.a5)), page = try #require(pages.pages.last { pages.lines($0).contains("Later.") })
            let place = try #require(pages.lines(page).firstIndex(of: "Later."))
            let isSigned = pages.pages.contains { pages.lines($0).contains("*") }
            if isSigned { signs += 1 } else {
                try #require(place > 0, "\(count)")
                #expect(abs(page.lines[place].y - page.lines[place - 1].y - 2 * pages.design.leading) < 0.01, "\(count)")
            }
        }
        #expect(signs > 0)
        var book = Book()
        let scenes = [[book.block("One.")], [book.block("Two.")]]
        try book.add("Low water", .chapter, scenes)
        let pages = try PrintedPages(book.project, design: .manuscript(.a4))
        #expect(pages.lines(pages.first).suffix(3) == ["One.", "* * *", "Two."])
    }

    /// ⇧Return is no new paragraph, so the line is neither set in nor set apart.
    @Test(arguments: [PageDesign.book(.a5), .manuscript(.a4)]) func aLineIsNoParagraph(_ design: PageDesign) throws {
        var book = Book()
        try book.add("Low water", "One.", "The door was shut.\u{2028}She knocked twice.", "Nobody came.")
        let pages = try PrintedPages(book.project, design: design), lines = pages.first.lines.suffix(3).map { $0 }
        #expect(pages.lines(pages.first).suffix(3).map { $0.trimmingCharacters(in: .newlines) } == ["The door was shut.", "She knocked twice.", "Nobody came."])
        #expect(lines[0].text == lines[1].text && lines[1].text != lines[2].text)
        #expect(lines[0].x > 0 && lines[1].x == 0 && lines[2].x == lines[0].x)
        #expect(abs(lines[1].y - lines[0].y - pages.design.leading) < 0.01)
    }

    @Test func numbersAndTitlePage() throws {
        var book = Book()
        try book.add("Low water", "One.")
        try book.add("", "Two.")
        try book.add("Chapter 3", "Three.")
        let manuscript = try PrintedPages(book.project, design: .manuscript(.a4))
        #expect(manuscript.pages.map(\.number) == [nil, 1, 2, 3])
        #expect(manuscript.lines(manuscript.pages[0]) == ["The salt road", "A. Writer"])
        #expect(manuscript.pages.dropFirst().map { manuscript.lines($0).dropLast() } == [["Chapter 1", "Low water"], ["Chapter 2"], ["Chapter 3"]])
        let printed = try PrintedPages(book.project, design: .book(.a5))
        #expect(printed.pages.map(\.number) == [nil, nil, 3, 4, 5])
        #expect(printed.pages.map(\.isRight) == [true, false, true, false, true])
        #expect(printed.pages.map(\.kind) == [.display, .blank, .opening, .opening, .opening])

        book.project.language = "ro"
        let romanian = try PrintedPages(book.project, design: .manuscript(.a4))
        #expect(romanian.lines(romanian.pages[1]) == ["1", "Low water", "One."])
        // One of the author's own that says nothing yet changes nothing.
        let mine = try book.add("", .titlePage, in: .front, [])
        #expect(try PrintedPages(book.project, design: .manuscript(.a4)).pages.map(romanian.lines) == romanian.pages.map(romanian.lines))
        // Once it does, it is the only one.
        try book.project.updateSection(mine) { $0.title = "Mine" }
        let own = try PrintedPages(book.project, design: .manuscript(.a4))
        #expect(own.lines(own.pages[0]) == ["Mine"] && own.pages.map(\.number) == [nil, 1, 2, 3])
    }

    @Test func anEmptyProjectIsOneEmptySheet() throws {
        let pages = try PrintedPages(Book("", author: "").project, design: .manuscript(.a4))
        #expect(pages.pages.isEmpty)
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        try pages.writePDF(to: url)
        #expect(CGPDFDocument(url as CFURL)?.numberOfPages == 1)
    }

    // MARK: Footnotes

    @Test func footnotesStandBelowTheirNumbers() throws {
        var book = Book(), dice = Dice(8), blocks: [TextBlock] = [], notes: [BlockID: BlockID] = [:]
        for number in 0..<60 {
            // One of them is longer than a page.
            let note = book.block(Filler.sentence(&dice, number == 30 ? 700 : 5 + dice.roll(50))), id: BlockID = book.ids.make()
            blocks.append(TextBlock(header: BlockHeader(id: id), inlines: [
                .text(ExactString(Filler.sentence(&dice, 40)), .none), .footnote(Footnote(id: book.ids.make(), content: [note])),
            ]))
            notes[id] = note.id
        }
        try book.add("Low water", .chapter, [blocks])
        for design in [PageDesign.book(.a5), .manuscript(.letter)] {
            let pages = try PrintedPages(book.project, design: design)
            func page(_ block: BlockID, last: Bool = false) -> Int? {
                let has = { (page: PrintedPage) in page.lines.contains { pages.texts[$0.text].block == block } }
                return last ? pages.pages.lastIndex(where: has) : pages.pages.firstIndex(where: has)
            }
            for block in blocks {
                let note = try #require(notes[block.id])
                #expect(page(block.id, last: true) == page(note))
            }
            #expect(pages.report == PageReport())
            let long = try #require(notes[blocks[30].id])
            let start = try #require(page(long)), end = try #require(page(long, last: true))
            #expect(end > start)
        }
    }

    /// As on the writing page: through the whole book, and one in a caption has a star.
    @Test func footnotesAreCountedThroughTheBook() throws {
        var book = Book()
        func note(_ words: String) -> Inline { .footnote(Footnote(id: book.ids.make(), content: [book.block(words)])) }
        for number in 1...2 {
            let caption = TextBlock(header: BlockHeader(id: book.ids.make()), inlines: [.text("The gull", .none), note("Drawn from life")])
            let gull = try #require(AssetName(data: Data("gull".utf8), fileExtension: "png"))
            let picture = Picture(id: book.ids.make(), asset: gull, placement: .inText, caption: [caption])
            let block = TextBlock(header: BlockHeader(id: book.ids.make()), inlines: [.text("Look", .none), note("First of \(number)"), .picture(picture), note("Then")])
            try book.add("Night", .chapter, [[block]])
        }
        let pages = try PrintedPages(book.project, design: .manuscript(.a4)), last = try #require(pages.pages.last)
        #expect(pages.lines(last).suffix(6) == ["Look3", "The gull*", "4", "3\u{2002}First of 2", "*\u{2002}Drawn from life", "4\u{2002}Then"])
    }

    // MARK: Pictures

    private func picture(_ book: inout Book, _ name: AssetName, _ placement: PicturePlacement = .inText, _ words: ExactString = "", caption: String? = nil) -> TextBlock {
        let caption = caption.map { [book.block($0)] } ?? []
        let picture = Picture(id: book.ids.make(), asset: name, placement: placement, alternativeText: words, caption: caption)
        return TextBlock(header: BlockHeader(id: book.ids.make()), inlines: [.picture(picture)])
    }

    @Test func aPictureStandsBetweenItsParagraphs() throws {
        var book = Book()
        let data = Drawn.png(1200, 600), name = try #require(AssetName(data: data, fileExtension: "png"))
        let blocks = [book.block("Before."), picture(&book, name, caption: "The harbour"), book.block("After."), book.block("Later.")]
        try book.add("Low water", .chapter, [blocks])
        let pages = try PrintedPages(book.project, design: .book(.a5)) { _ in data }, page = pages.first, width = pages.design.textWidth
        #expect(pages.lines(page).suffix(4) == ["Before.", "The harbour", "After.", "Later."])
        let set = try #require(page.pictures.first)
        #expect(page.pictures.count == 1 && abs(set.width - width) < 0.01 && abs(set.height - width / 2) < 0.01 && abs(set.x) < 0.01)
        let lines = page.lines.suffix(4).map { $0 }
        #expect(lines[0].y < set.y && set.y + set.height < lines[1].y && pages.report == PageReport())
        // Text goes on as text does, and on the lines of the page beside it.
        #expect(lines[2].x == 15 && lines[3].x == 15)
        let steps = (lines[2].y - lines[0].y) / pages.design.leading
        #expect(abs(steps - steps.rounded()) < 0.001)
        // A small one stays small: 144 dots are an inch.
        var other = Book()
        let tiny = Drawn.png(144, 288), blocksOfTiny = [picture(&other, name)]
        try other.add("Low water", .chapter, [blocksOfTiny])
        let others = try PrintedPages(other.project, design: .manuscript(.a4)) { _ in tiny }, small = try #require(others.first.pictures.first)
        #expect(abs(small.width - 72) < 0.01 && abs(small.height - 144) < 0.01)
    }

    /// The caption is never on another page than its picture, wherever the two fall.
    @Test func captionsStayWithTheirPictures() throws {
        let data = Drawn.png(1000, 800), name = try #require(AssetName(data: data, fileExtension: "png"))
        for count in 0...40 {
            var book = Book()
            let blocks = (0..<count).map { book.block("Line \($0).") } + [picture(&book, name, caption: "The harbour"), book.block("After.")]
            try book.add("Low water", .chapter, [blocks])
            let pages = try PrintedPages(book.project, design: .book(.a5)) { _ in data }
            let shown = pages.pages.filter { !$0.pictures.isEmpty }
            #expect(shown.count == 1 && shown.allSatisfy { pages.lines($0).contains("The harbour") }, "\(count)")
            // Under a title it is made to fit, so the title is not alone.
            if count == 0 { #expect(shown.first?.kind == .opening) }
        }
    }

    /// The text goes on without a gap, and the picture comes on the next page.
    @Test func aPictureWithAPageToItself() throws {
        let data = Drawn.png(100, 100), name = try #require(AssetName(data: data, fileExtension: "png"))
        for design in [PageDesign.book(.a5), .manuscript(.a4)] {
            var book = Book(), dice = Dice(4)
            var blocks = (0..<30).map { _ in book.block(Filler.sentence(&dice, 40)) }
            let plain = book.project, plainBlocks = blocks
            blocks.insert(picture(&book, name, .fullPage, caption: "The harbour"), at: 3)
            try book.add("Low water", .chapter, [blocks])
            var without = Book()
            without.project = plain
            try without.add("Low water", .chapter, [plainBlocks])
            let pages = try PrintedPages(book.project, design: design) { _ in data }, others = try PrintedPages(without.project, design: design)
            let place = try #require(pages.pages.firstIndex { $0.kind == .picture }), page = pages.pages[place]
            #expect(pages.pages[place - 1].kind == .opening && pages.lines(page) == ["The harbour"])
            #expect(page.number == (design.isBound ? nil : 2))
            #expect(pages.pages.filter { $0.kind != .picture }.map { pages.lines($0) } == others.pages.map { others.lines($0) })
            let set = try #require(page.pictures.first)
            #expect(abs(set.width - design.textWidth) < 0.01, "As large as the page allows")
        }
    }

    @Test func aPictureThatIsGoneIsSaid() throws {
        let name = try #require(AssetName(data: Data("gone".utf8), fileExtension: "png"))
        func report(_ read: @escaping PictureReader) throws -> PageReport {
            var book = Book()
            let blocks = [book.block("Before."), picture(&book, name, caption: "The harbour")]
            try book.add("Low water", .chapter, [blocks])
            let pages = try PrintedPages(book.project, design: .book(.a5), pictures: read)
            #expect(pages.lines(pages.first).suffix(2) == ["Before.", "The harbour"] && pages.first.pictures.isEmpty)
            return pages.report
        }
        #expect(try report { _ in throw PackageError.noSuchPicture }.lines.map(\.subject) == [.unreadablePictures])
        #expect(try report { _ in Data("no picture".utf8) }.lines.map(\.subject) == [.unreadablePictures])
        #expect(try report { _ in throw PackageError.pictureWasRemoved }.lines.map(\.subject) == [.removedPictures])
    }

    /// A PDF travels. It shows a photo, upright, and doesn't say where it was taken.
    @Test func aPhotoKeepsNoSecrets() throws {
        var book = Book()
        let photo = Drawn.photo(3000, 2000, turned: true), name = try #require(AssetName(data: photo, fileExtension: "jpg"))
        #expect(photo.range(of: Data("SECRETPLACE".utf8)) != nil)
        let blocks = [picture(&book, name, "in-text", "A boat on a calm sea")]
        try book.add("Low water", .chapter, [blocks])
        let pages = try PrintedPages(book.project, design: .book(.a5)) { _ in photo }, url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).pdf")
        let set = try #require(pages.first.pictures.first)
        #expect(set.height > set.width)
        defer { try? FileManager.default.removeItem(at: url) }
        try pages.writePDF(to: url)
        let made = try Data(contentsOf: url)
        #expect(made.range(of: Data("SECRETPLACE".utf8)) == nil)
        #expect(made.range(of: Data("DCTDecode".utf8)) != nil, "It is packed as a photo")
        // The photo as somebody would take it out of the file again.
        let start = try #require(made.range(of: Data([0xFF, 0xD8, 0xFF]))), inside = CGImageSourceCreateWithData(made[start.lowerBound...] as CFData, nil)
        let facts = try #require(inside.flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) } as? [CFString: Any])
        #expect(facts[kCGImagePropertyPixelWidth] != nil && facts[kCGImagePropertyGPSDictionary] == nil)
        #expect(made.count < 1_000_000)
        #expect(String(decoding: made, as: Unicode.ASCII.self).contains("/Figure"))
    }

    /// What was there before stays until the new one is complete, and also if there never is one.
    @Test func aFileIsReplacedOnlyByAWholeOne() throws {
        final class Shelf: @unchecked Sendable { var data: Data? }
        var book = Book()
        let shelf = Shelf(), url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).pdf")
        shelf.data = Drawn.png(100, 100)
        let name = try #require(AssetName(data: Data("one".utf8), fileExtension: "png")), blocks = [picture(&book, name)]
        try book.add("Low water", .chapter, [blocks])
        let pages = try PrintedPages(book.project, design: .book(.a5)) { _ in
            guard let data = shelf.data else { throw CocoaError(.fileNoSuchFile) }
            return data
        }
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("before".utf8).write(to: url)
        shelf.data = nil
        #expect(throws: CocoaError.self) { try pages.writePDF(to: url) }
        #expect(try Data(contentsOf: url) == Data("before".utf8))
        shelf.data = Drawn.png(100, 100)
        try pages.writePDF(to: url)
        #expect(CGPDFDocument(url as CFURL)?.numberOfPages == pages.pages.count)
    }

    // MARK: Front and back matter

    @Test func aBookBeginsLikeABook() throws {
        var book = Book()
        try book.add("", .dedication, in: .front, [[book.block("For the ones who waited.")]])
        try book.add("", .epigraph, in: .front, [[book.block("Nobody owns the tide.")]])
        try book.add("", .foreword, in: .front, [[book.block("A word before.")]])
        let part = try book.add("The harbour", .part, [])
        try book.add("Low water", .chapter, inside: part, [[book.block("One.")]])
        try book.add("High water", .chapter, inside: part, [[book.block("Two.")]])
        try book.add("", .acknowledgements, in: .back, [[book.block("Thank you.")]])
        let pages = try PrintedPages(book.project, design: .book(.a5))
        #expect(pages.pages.map(\.kind) == [
            .display, .blank, .display, .blank, .display, .blank, .opening, .blank, .display, .blank, .opening, .opening, .opening,
        ])
        #expect(pages.pages.filter { $0.kind == .display }.allSatisfy { $0.isRight && $0.number == nil })
        #expect(pages.pages.map(\.number) == [nil, nil, nil, nil, nil, nil, 7, nil, nil, nil, 11, 12, 13])
        #expect(pages.pages[2].lines.map { pages.lines(pages.pages[2]).count == 1 && $0.x > 40 } == [true], "A dedication has no title, and is in the middle")
        #expect(pages.lines(pages.pages[8]) == ["Part 1", "The harbour"] && pages.lines(pages.pages[12]).first == "Acknowledgements")
        #expect(pages.chapters.map(\.page) == [2, 4, 6, 8, 10, 11, 12])
        // Sheets of a manuscript are loose, so none is left empty.
        let typed = try PrintedPages(book.project, design: .manuscript(.a4))
        #expect(typed.pages.count == 8 && typed.pages.map(\.number) == [nil, 1, 2, 3, 4, 5, 6, 7])
    }

    @Test func theSourceOfAMottoStandsApartWhereTheProjectKnowsIt() throws {
        func lines(_ kind: BlockKind, _ role: SectionRole = .epigraph) throws -> [(x: Double, y: Double)] {
            var book = Book()
            try book.add("", role, in: .front, [[book.block("Nobody owns the tide.", kind), book.block("Saying from Marrow End"), book.block("Harbour wall")]])
            return try PrintedPages(book.project, design: .book(.a5)).pages.last { !$0.lines.isEmpty }!.lines.map { ($0.x, $0.y) }
        }
        let leading = PageDesign.book(.a5).leading
        for kind in [BlockKind.epigraph, .quote, .verse] {
            let set = try lines(kind)
            #expect(set[1].x > set[0].x + 40 && set[2].x > set[1].x, "At the other edge")
            #expect(abs(set[1].y - set[0].y - leading * 1.5) < 0.01 && abs(set[2].y - set[1].y - leading) < 0.01)
        }
        // Nobody said which line it is, so all of them look alike.
        let alike = try lines(.paragraph)
        #expect(Set(alike.map(\.x)).count == 1 && abs(alike[1].y - alike[0].y - leading) < 0.01)
        // Below a quote in a foreword the text goes on.
        #expect(try lines(.quote, .foreword).suffix(2).allSatisfy { $0.x < 20 })
    }

    // MARK: Languages

    @Test func wordsAreBrokenByTheirOwnLanguage() throws {
        let words = Array(repeating: "Unvoreingenommenheit Donaudampfschifffahrtsgesellschaft", count: 12).joined(separator: " ")
        for (language, breaks) in [("de", true), ("ja", false)] as [(LanguageTag, Bool)] {
            var book = Book(language: language)
            try book.add("Nacht", words)
            let pages = try PrintedPages(book.project, design: .book(.a5))
            #expect(pages.pages.flatMap(\.lines).contains(where: \.endsInHyphen) == breaks)
        }
    }

    /// The author's own places to break a word are seen only where one is used.
    @Test func softHyphensStayHidden() throws {
        var book = Book(language: "x-invented")
        try book.add("Salt", "un\u{AD}usual", "unusual", Array(repeating: "remem\u{AD}bering", count: 80).joined(separator: " "))
        let pages = try PrintedPages(book.project, design: .book(.a5)), lines = pages.first.lines.dropFirst(2)
        let ends = lines.prefix(2).map { pages.edges($0) }.map { $0.end - $0.start }
        #expect(abs(ends[0] - ends[1]) < 0.01)
        #expect(lines.contains { $0.endsInHyphen })
    }

    @Test func rightToLeftStartsAtTheRight() throws {
        var book = Book(language: "he")
        try book.add("לילה", "הגשם ירד על הנמל.", "איש לא חיכה שם.")
        let pages = try PrintedPages(book.project, design: .manuscript(.a4)), width = pages.design.textWidth
        let ends = pages.first.lines.suffix(2).map { pages.edges($0).end }
        #expect(ends.allSatisfy { abs($0 - (width - 36)) < 0.01 }, "\(ends)")
    }

    // MARK: Long books

    @Test func aLongBookCanBeStopped() async throws {
        var book = Book(), dice = Dice(2)
        for _ in 0..<40 {
            let paragraphs = (0..<50).map { _ in book.block(Filler.sentence(&dice, 60)) }
            try book.add("Low water", .chapter, [paragraphs])
        }
        let project = book.project, all = try PrintedPages(project, design: .book(.a5))
        let laying = Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await PageMaker.shared.pages(of: project, design: .book(.a5)) { _ in throw CocoaError(.fileNoSuchFile) }
        }
        await #expect(throws: CancellationError.self) { try await laying.value }
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).pdf")
        let writing = Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            try await PageMaker.shared.write(all, to: url)
        }
        await #expect(throws: CancellationError.self) { try await writing.value }
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }
}
