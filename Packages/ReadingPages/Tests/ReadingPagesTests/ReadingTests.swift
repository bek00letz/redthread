import AppKit
import PrintedPages
import ProjectModel
import ProjectSession
import Testing
@testable import ReadingPages

@MainActor
struct ReadingTests {
    private func reader(_ size: CGSize = CGSize(width: 960, height: 728)) throws -> Reader {
        try Reader(size: size) {
            ($0.title, $0.author) = ("The salt road", "A. Writer")
            try Invented.fill(&$0, &$1, chapters: 4, words: 2500)
        }
    }

    private func book(_ reader: Reader) throws -> PrintedPages { try #require(reader.page.open.book) }

    @Test func itOpensWhereTheAuthorWrote() async throws {
        let reader = try reader(), id = reader.sections[2], blocks = reader.project.sections[id]!.blocks, block = blocks[blocks.count - 3]
        reader.caret = WritingPlace(section: id, caret: .init(block: block.id, offset: 5))
        await reader.come()
        let book = try book(reader), page = try #require(book.page(of: BookPlace(section: id, block: block.id, range: 5..<5)))
        #expect(reader.page.open.pages.contains(page))
        #expect(reader.page.place?.section == id)
        #expect(book.design == .book(PageChoice(.book).design.size), "A book, until they choose something")
        #expect(reader.project.pages == nil, "Looking is no choice")
        #expect(reader.undoCount == 0)
    }

    @Test func aLineWithoutWordsOpensAtTheOneBefore() async throws {
        let reader = try reader(), id = reader.sections[1]
        let empty = try reader.add("", to: id), blocks = reader.project.sections[id]!.blocks
        reader.caret = WritingPlace(section: id, caret: .init(block: empty, offset: 0))
        await reader.come()
        let last = try #require(blocks.last { $0.length > 0 }), book = try book(reader)
        #expect(reader.page.open.pages.contains(try #require(book.page(of: BookPlace(section: id, block: last.id, range: last.length - 1..<last.length)))))
    }

    @Test func keysTurnThePages() async throws {
        let reader = try reader()
        await reader.come()
        let view = reader.page.open, last = view.openings.count - 1
        reader.press(.home)
        #expect(view.turning.target == 0 && reader.place.hasPrefix("Page 1 of"))
        for key in [NSEvent.SpecialKey.rightArrow, .downArrow, .pageDown] { reader.press(key) }
        reader.press(nil, " ")
        #expect(view.turning.target == 4 && reader.place.hasPrefix("Pages 8 and 9 of"))
        for key in [NSEvent.SpecialKey.leftArrow, .upArrow, .pageUp] { reader.press(key) }
        reader.press(nil, " ", .shift)
        #expect(view.turning.target == 0)
        reader.press(.leftArrow)
        #expect(view.turning.target == 0 && view.turning.isAtRest)
        reader.press(.end)
        #expect(view.turning.target == last)
        #expect(reader.left == 0)
        reader.press(nil, "\u{1B}", code: 53)
        #expect(reader.left == 1)
    }

    @Test func fingersTurnThem() async throws {
        let reader = try reader()
        await reader.come()
        let view = reader.page.open
        view.movesInTests = false
        reader.press(.home)
        func swipe(_ way: CGVector) {
            view.fingersCame(0)
            for step in 1...10 { view.fingersMoved(by: CGVector(dx: way.dx / 10, dy: way.dy / 10), at: Double(step) * 0.016) }
            view.fingersWent(at: 0.17)
        }
        swipe(CGVector(dx: -300, dy: 10))
        #expect(view.turning.target == 1 && view.turning.isAtRest)
        swipe(CGVector(dx: 5, dy: -300))
        #expect(view.turning.target == 2)
        swipe(CGVector(dx: 300, dy: 0))
        #expect(view.turning.target == 1)
    }

    @Test func aChapterTurnsToItsPages() async throws {
        let reader = try reader()
        await reader.come()
        let book = try book(reader), id = reader.sections[3]
        #expect(reader.page.turn(to: id))
        #expect(reader.page.open.pages.contains(try #require(book.chapters.first { $0.section == id }).page))
        #expect(reader.page.place?.section == id)
        #expect(reader.page.chapter(-1) == reader.sections[2])
        let scene = reader.project.sections[id]!.scenes[2]
        #expect(reader.page.turn(to: id, scene: scene.id))
        #expect(reader.page.place?.scene == scene.id)
        #expect(reader.page.open.pages.contains(try #require(book.page(of: BookPlace(section: id, block: scene.blocks[0].id)))))
        // What is written there and has no place in the book is on no page.
        var loose: SectionID?
        try reader.session.change("Loose") { project, ids in
            loose = try project.addSection(role: .chapter, title: "Nowhere yet", in: .unplaced, ids: &ids)
            return nil
        }
        await reader.until { !reader.page.typesetting.isBusy }
        #expect(!reader.page.turn(to: try #require(loose)))
        #expect(!reader.page.open.spokenWords.contains { $0.contains("Nowhere yet") })
    }

    @Test func aDoubleClickLeadsToTheWord() async throws {
        let reader = try reader(), id = reader.sections[1], block = reader.project.sections[id]!.scenes[1].blocks[0]
        await reader.come()
        #expect(reader.page.turn(to: id, scene: reader.project.sections[id]!.scenes[1].id))
        let book = try book(reader), page = try #require(book.page(of: BookPlace(section: id, block: block.id)))
        let line = try #require(book.pages[page].lines.first { book.texts[$0.text].block == block.id })
        let view = reader.page.open, frame = view.frame(of: page), scale = frame.width / book.design.size.width
        let left = book.pages[page].isRight ? book.design.margins.inner : book.design.margins.outer
        let point = CGPoint(x: frame.minX + (left + line.x + 3) * scale, y: frame.minY + (line.y - 3) * scale)
        let hit = try #require(view.page(at: point))
        #expect(hit.page == page)
        view.onPick(hit.point, hit.page)
        await reader.until { !reader.wrote.isEmpty }
        let place = try #require(reader.wrote.first), words = reader.project.sections[id]!.passage(in: block.id, place.range)
        #expect(place.block == block.id && place.range.lowerBound <= 1)
        #expect(words.map { block.plainText.contains($0.quote.string) && !$0.quote.string.contains(" ") } == true)
        #expect(view.page(at: CGPoint(x: 1, y: 1)) == nil, "Nothing lies there")
    }

    @Test func aPageIsReadAloudWithItsNumber() async throws {
        let reader = try reader()
        await reader.come()
        reader.page.turnToFirst(reader.sections[1])
        let pages = try #require(reader.page.open.accessibilityChildren() as? [SpokenPage]), book = try book(reader)
        #expect(pages.map { $0.accessibilityLabel() } == reader.page.open.pages.map { "Page \($0 + 1)" })
        let words = pages.compactMap { $0.accessibilityValue() as? String }.joined(separator: "\n")
        #expect(words.contains("Crossing 1"))
        #expect(words.contains("The ferry left the salt road an hour before the tide turned, and nobody stood on the pier"), "No word is broken")
        #expect(pages.allSatisfy { $0.accessibilityCustomActions()?.count == 3 })
        #expect(book.pages.count > 20)
    }

    @Test func aSecondVisitIsThereAtOnceUntilSomethingIsWritten() async throws {
        let reader = try reader()
        await reader.come()
        let setting = reader.page.typesetting
        reader.page.closed()
        #expect(reader.page.open.book == nil && setting.isKept)
        // Something pinned or planned is nothing the pages show.
        try reader.session.change("Target") { project, _ in
            project.wordTarget = 90_000
            return nil
        }
        #expect(setting.isKept)
        reader.page.appear()
        #expect(reader.page.open.book != nil && !setting.isBusy, "Without waiting for anything")
        reader.page.closed()
        try reader.write("One more line.")
        #expect(!setting.isKept, "They are not right any more, so they take no room")
        await reader.come()
        #expect(reader.page.open.book?.pages.contains { reader.page.open.book!.words(on: $0).contains("One more line.") } == true)
    }

    @Test func leavingStopsTheWork() async throws {
        let reader = try reader()
        reader.page.appear()
        #expect(reader.page.typesetting.isBusy)
        reader.page.closed()
        #expect(!reader.page.typesetting.isBusy)
        try await Task.sleep(for: .milliseconds(300))
        #expect(!reader.page.typesetting.isKept && reader.page.open.book == nil)
    }

    @Test func whatChangesIsSeenAndThePlaceStays() async throws {
        let reader = try reader()
        await reader.come()
        #expect(reader.page.turn(to: reader.sections[3]))
        try reader.write(Array(repeating: Invented.sentences.joined(separator: " "), count: 60).joined(separator: " "))
        #expect(reader.page.open.book != nil, "The old pages stay until the new ones are there")
        await reader.until { !reader.page.typesetting.isBusy }
        #expect(reader.page.place?.section == reader.sections[3])
        // Other pages of the same book.
        reader.page.strip.onChoose(PageChoice(.manuscript, .a4))
        await reader.until { !reader.page.typesetting.isBusy }
        #expect(reader.project.pages?.kind == .manuscript && reader.page.open.book?.design == .manuscript(.a4))
        #expect(reader.page.place?.section == reader.sections[3])
        #expect(reader.session.undo())
        await reader.until { !reader.page.typesetting.isBusy }
        #expect(reader.page.open.book?.design.isBound == true)
    }

    @Test func aNarrowWindowHasOnePageAtATime() async throws {
        let reader = try reader(), id = reader.sections[2]
        await reader.come()
        #expect(reader.page.turn(to: id))
        let start = try #require(try book(reader).chapters.first { $0.section == id }).page
        reader.resize(CGSize(width: 380, height: 640))
        #expect(reader.page.open.pages == [start])
        let strip = reader.page.strip
        strip.layoutSubtreeIfNeeded()
        strip.layout()
        #expect(strip.place.words == "\(start + 1) of \(try book(reader).pages.count)")
        let parts = [strip.back, strip.place, strip.choices].map(\.frame)
        #expect(parts[0].maxX <= parts[1].minX && parts[1].maxX <= parts[2].minX && parts[2].maxX <= 380)
        #expect(strip.place.frame.width >= strip.place.fittingSize.width, "Nothing is cut off")
        reader.resize(CGSize(width: 960, height: 728))
        #expect(reader.page.open.pages.contains(start))
    }

    @Test func theWholeBookIsOneStepAway() async throws {
        let reader = try reader()
        await reader.come()
        reader.page.strip.place.onPress()
        #expect(reader.page.placeForKeyboard === reader.page.whole.grid)
        #expect(reader.place == "\(try book(reader).pages.count) pages")
        reader.page.whole.layout()
        reader.press(.rightArrow)
        reader.press(.rightArrow)
        reader.press(.carriageReturn)
        #expect(reader.page.placeForKeyboard === reader.page.open && reader.page.open.turning.target == 2)
        reader.page.showWhole(true)
        reader.press(nil, "\u{1B}", code: 53)
        #expect(reader.left == 0 && reader.page.placeForKeyboard === reader.page.open, "Escape goes one step back")
    }

    @Test func onlyWhatIsSeenIsDrawn() async throws {
        let reader = try reader(), view = reader.page.open
        await reader.come()
        #expect(reader.page.turn(to: reader.sections[2]))
        await reader.until { view.pictures == 6 }
        #expect(view.pictures == 6, "These pages, the next ones and those before")
        weak let ink = reader.page.ink
        #expect(ink != nil)
        reader.page.closed()
        #expect(view.pictures == 0)
        await reader.until { ink == nil }
        #expect(ink == nil, "Nobody holds on to what draws them")
    }

    @Test func holesStandInTheirBracketsAndNotesStayAway() async throws {
        let reader = try Reader { project, ids in
            let id = try project.addSection(role: .chapter, title: "The lamp", in: .body, ids: &ids)
            let scene = ProjectScene(id: ids.make(), blocks: [])
            let blocks = [TextBlock(id: ids.make(), text: "She came from [which town] by the evening ferry.")]
            try project.setSection(ProjectSection(header: project.sections[id]!.header, scenes: [ProjectScene(header: scene.header, blocks: blocks)]))
            try project.setNote("Perhaps she lies", of: .scene(scene.id))
        }
        #expect(reader.project.holesInBook.count == 1)
        await reader.come()
        let words = reader.page.open.spokenWords.joined(separator: "\n")
        #expect(words.contains("She came from [which town] by the evening ferry."))
        #expect(!words.contains("Perhaps she lies"))
    }

    /// The capitals of a name show the language: an i has a dot in Turkish ones.
    @Test func aNoteInANoteSpeaksTheLanguageAroundIt() async throws {
        let reader = try Reader { project, ids in
            func block(_ words: ExactString, _ kind: BlockKind = .cue, _ language: LanguageTag? = nil, _ inner: [Inline] = []) -> TextBlock {
                TextBlock(header: BlockHeader(id: ids.make(), kind: kind, language: language), inlines: [.text(words, .none)] + inner)
            }
            func note(_ content: TextBlock) -> Inline { .footnote(Footnote(id: ids.make(), content: [content])) }
            let caption = block("caption", .cue), picture = Picture(id: ids.make(), asset: AssetName(data: Data(), fileExtension: "png")!, caption: [caption])
            let outer = block("outer", .paragraph, "tr", [note(block("inner")), .picture(picture)])
            let id = try project.addSection(role: .chapter, title: "The inn", ids: &ids)
            let scene = ProjectScene(id: ids.make(), blocks: [block("text", .paragraph, nil, [note(outer)]), block("inside")])
            try project.setSection(ProjectSection(header: project.sections[id]!.header, scenes: [scene]))
        }
        await reader.come()
        let book = try book(reader), words = reader.page.open.pages.flatMap { book.pages[$0].lines }.map { book.texts[$0.text].words($0.range) }
        for shown in ["İNNER", "CAPTİON", "INSIDE"] { #expect(words.contains { $0.contains(shown) }, "\(shown)") }
    }

    @Test func aBookWithoutWordsSaysSo() async throws {
        let reader = try Reader { _, _ in }
        await reader.come()
        #expect(reader.page.notice.words == .empty && !reader.page.notice.isHidden)
        reader.press(.rightArrow)
        reader.press(nil, "\u{1B}", code: 53)
        #expect(reader.left == 1)
        try reader.write("The first words.")
        await reader.until { !reader.page.typesetting.isBusy }
        #expect(reader.page.notice.words == nil && reader.page.open.pages == [0])
    }
}
