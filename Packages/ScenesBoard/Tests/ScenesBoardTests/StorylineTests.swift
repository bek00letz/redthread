import AppKit
import BoardSurface
import PracticeBook
import ProjectModel
import ProjectSession
import Testing
@testable import ScenesBoard

@Suite("Storylines", .serialized) @MainActor
struct StorylineTests {
    // MARK: Showing

    @Test func aBookWithoutStorylinesShowsItsLengths() async throws {
        let stage = try await StorylineStage(StoryBooks.mystery(lines: 0), reads: true), page = stage.page, blocks = page.layout.blocks
        #expect(page.book.lines.isEmpty && blocks.count == 11 && page.layout.open == nil)
        let heights = blocks.map(\.length), words = page.book.chapters.map { CGFloat($0.words) }
        #expect(zip(heights, words).allSatisfy { abs($0 / $1 - heights[0] / words[0]) < 0.0001 }, "As long as it is, also where the block is taller")
        #expect(blocks.last!.length < blocks.last!.frame.height && blocks.last!.frame.height == StorylinesLayout.line)
        #expect(blocks.last!.frame.maxY <= 680 && page.layout.showsNames, "All of it can be seen")
        #expect(stage.board.contents.things.contains { $0.spokenName.contains("New storyline…") })
        #expect(page.book.stops.first { $0.title == "Merrow buys the boat" }?.time == "Nine years earlier")
    }

    @Test func anEmptyBookSaysWhatWillBeHere() async throws {
        let stage = try await StorylineStage(PracticeBook.book([("", [""])]))
        #expect(stage.board.contents.things.isEmpty && (stage.board.emptyView as? EmptyWords)?.title == "Your book as one picture")
        // It does without a reading and without people.
        #expect(stage.page.book.chapters.count == 1)
    }

    @Test func whatComesOutAndWhatDoesNot() async throws {
        let stage = try await StorylineStage(StoryBooks.mystery()), layout = stage.page.layout, lines = stage.page.book.lines
        #expect(lines.map(\.name) == StoryBooks.lines.map(\.name), "In the order they begin")
        for (index, line) in lines.enumerated() {
            #expect((layout.runs[index].last?.piece == .open) == (line.end == nil) && (line.end == nil) == (line.name == "Who wrote the letter?"))
        }
        #expect(try #require(layout.open) > layout.blocks.last!.frame.maxY)
        #expect(stage.name(try stage.line("Who wrote the letter?"))?.contains("still open") == true)
        #expect(stage.name(try stage.line("Tobin’s debt"))?.contains("comes out in Tobin pays") == true)
    }

    @Test func labelsInUseBringTheirScenesAndTheStartingOnesWait() async throws {
        var book = try StoryBooks.mystery(lines: 0), ids = IdentityMaker(Dice())
        let scenes = book.outline.all.flatMap { book.sections[$0]?.scenes.map(\.id) ?? [] }
        let boat = book.addLabel(name: "The boat", color: .palette("sky"), ids: &ids)
        try book.setLabel(boat, of: .scene(scenes[2]))
        try book.setLabel(book.labels[0].id, of: .scene(scenes[3]))
        let stage = try await StorylineStage(book)
        #expect(stage.page.book.lines.map(\.name) == ["The boat"] && stage.scenes("The boat") == ["The boat is gone"])
        let menu = try #require(stage.page.board(stage.board, menuFor: [], at: .zero)), labels = try #require(menu.items.first { $0.title == "Show a label" }?.submenu)
        #expect(labels.items.map(\.title) == ["Needs work", "Done"])
    }

    @Test func aLabelOnAChapterCountsForItsScenes() async throws {
        var book = try StoryBooks.mystery(lines: 0), ids = IdentityMaker(Dice())
        let boat = book.addLabel(name: "The boat", color: .palette("sky"), ids: &ids)
        try book.setLabel(boat, of: .section(book.outline.all[1]))
        let stage = try await StorylineStage(book), chapter = StoryBooks.chapters[1].scenes
        #expect(stage.scenes("The boat") == chapter)
        stage.click(try stage.line("The boat"))
        stage.click(try stage.cell("The boat", 5))
        #expect(stage.scenes("The boat") == [chapter[0], chapter[2]])
    }

    // MARK: The author's part

    @Test func aNewStorylineFromItsNameToItsEnd() async throws {
        let stage = try await StorylineStage(StoryBooks.mystery(lines: 0)), before = stage.session.project
        stage.click("new")
        let field = try #require(stage.page.field)
        field.stringValue = "Whose key?"
        field.onEnd(true)
        let line = try stage.line("Whose key?")
        #expect(stage.page.field == nil && stage.board.picked == [line] && stage.rings() == stage.page.book.stops.count, "Its scenes can be chosen at once")
        stage.click(try stage.cell("Whose key?", 3))
        stage.click(try stage.cell("Whose key?", 6))
        #expect(stage.scenes("Whose key?") == ["Greta asks questions", "Tobin comes back"])
        #expect(stage.name("end") == "It comes out here")
        stage.click("end")
        let dot = try stage.cell("Whose key?", 6)
        #expect(stage.page.book.lines[0].end == 6 && stage.board.picked == [dot] && stage.page.layout.open == nil)
        stage.click("end")
        #expect(stage.page.book.lines[0].end == nil && stage.page.layout.open != nil)
        for _ in 0..<5 { stage.session.undo() }
        #expect(stage.session.project == before, "Each of them was one undo")
    }

    @Test func aFirstLookChangesNothing() async throws {
        let stage = try await StorylineStage(StoryBooks.mystery()), before = stage.session.project, dot = try stage.cell("Whose boat is it?", 2)
        stage.click(dot)
        #expect(stage.session.project == before && stage.page.followed != nil)
        stage.click(dot)
        #expect(!stage.scenes("Whose boat is it?").contains("The boat is gone"), "Now they are choosing")
        stage.click(dot, times: 2)
        #expect(stage.scenes("Whose boat is it?").contains("The boat is gone"), "The second click of a double one isn’t another choice")
    }

    @Test func aSceneOffersAllStorylines() async throws {
        let stage = try await StorylineStage(StoryBooks.mystery()), scene = stage.page.stop(4)
        stage.click(scene)
        #expect(stage.rings() == 5)
        stage.click(try stage.cell("Tobin’s debt", 4))
        #expect(stage.page.book.stops[4].on.count == 2)
        stage.click(scene, times: 2)
        #expect(stage.opened.count == 1 && stage.opened[0] == stage.page.book.stops[4].item)
    }

    @Test func nothingMovesWhileANameIsWritten() async throws {
        let stage = try await StorylineStage(StoryBooks.mystery()), before = stage.board.viewport, here = stage.board.place(of: stage.page.stop(3))
        stage.click("new")
        #expect(stage.page.field != nil && stage.board.viewport == before && stage.board.place(of: stage.page.stop(3)) == here)
    }

    /// The whole book at the first look is what this board is for.
    @Test(arguments: [25, 30]) func aNovelIsSeenAsAWhole(_ chapters: Int) async throws {
        let stage = try await StorylineStage(StoryBooks.long(chapters, 3, lines: 6), size: CGSize(width: 1180, height: 820)), book = stage.page.layout.blocks
        let first = try #require(stage.board.place(of: stage.page.stop(0))), last = try #require(stage.board.place(of: stage.page.stop(stage.page.book.stops.count - 1)))
        #expect(stage.board.bounds.contains(first) && stage.board.bounds.contains(last) && book.count == chapters)
        stage.click(stage.page.stop(4))
        #expect(stage.board.contents.things.contains { $0.id == "called" && $0.spokenName == stage.page.book.stops[4].title })
    }

    @Test func everythingWithTheKeyboard() async throws {
        let stage = try await StorylineStage(StoryBooks.mystery())
        stage.go(.down)
        #expect(stage.board.picked == [stage.page.stop(0)])
        stage.go(.down)
        stage.go(.right)
        #expect(stage.board.picked == [try stage.cell("Who lit the fire?", 1)])
        stage.press()
        #expect(stage.scenes("Who lit the fire?").contains("Ilse counts the boats"))
        stage.go(.right)
        #expect(stage.board.picked == [try stage.cell("Will Ilse stay?", 1)])
        for _ in 0..<2 { stage.go(.up) }
        #expect(stage.board.picked == [try stage.line("Will Ilse stay?")])
        stage.press()
        #expect(stage.page.field?.stringValue == "Will Ilse stay?")
        stage.page.field?.stringValue = "Does Ilse stay?"
        stage.page.field?.onEnd(true)
        #expect(stage.page.book.lines[1].name == "Does Ilse stay?")
        stage.page.field?.onEnd(false)
        for _ in 0..<5 { stage.go(.right) }
        #expect(stage.board.picked == ["new"])
        stage.press()
        stage.page.field?.onEnd(false)
        #expect(stage.page.book.lines.count == 6 && stage.page.field == nil)
        // The way to the pill, which is the next one with Tab.
        stage.click(try stage.cell("Who wrote the letter?", 4))
        let things = stage.board.contents.things.map(\.id), dot = try #require(things.firstIndex(of: try stage.cell("Who wrote the letter?", 4)))
        #expect(things.dropFirst(dot).contains("end"))
    }

    @Test func linesKeepTheirPlacesWhileTheBoardIsOpen() async throws {
        let stage = try await StorylineStage(StoryBooks.mystery()), before = stage.page.book.lines.map(\.name)
        stage.click(try stage.line("Tobin’s debt"))
        stage.click(try stage.cell("Tobin’s debt", 0))
        #expect(stage.page.book.lines.map(\.name) == before)
        stage.page.disappear()
        stage.page.closed()
        stage.page.appear()
        await stage.settle()
        #expect(Set(stage.page.book.lines.prefix(2).map(\.name)) == ["Who lit the fire?", "Tobin’s debt"])
    }

    @Test func puttingAStorylineAsideLosesNothing() async throws {
        let stage = try await StorylineStage(StoryBooks.mystery()), boat = try stage.line("Whose boat is it?"), scenes = stage.scenes("Whose boat is it?")
        stage.click(boat)
        stage.page.board(stage.board, asksToRemove: [boat])
        #expect(stage.page.line("Whose boat is it?") == nil && stage.page.book.lines.count == 5)
        let menu = try #require(stage.page.board(stage.board, menuFor: [], at: .zero)), bring = try #require(menu.items.first { $0.title == "Show a label" }?.submenu?.items.first { $0.title == "Whose boat is it?" })
        NSApp?.sendAction(try #require(bring.action), to: bring.target, from: bring)
        if NSApp == nil { _ = bring.target?.perform(bring.action, with: bring) }
        #expect(stage.scenes("Whose boat is it?") == scenes)
    }

    @Test func wordsAreCountedAgainAfterWriting() async throws {
        let stage = try await StorylineStage(StoryBooks.mystery()), before = stage.page.layout.blocks[10].length
        let last = try #require(stage.session.project.outline.all.last)
        try stage.session.change("Typing") { project, ids in
            try project.type(StoryBooks.text(4000) + " ", replacing: 0..<0, in: last, ids: &ids)
            return nil
        }
        await stage.settle()
        #expect(stage.page.book.chapters[10].words > 4000 && stage.page.layout.blocks[10].length > before * 5)
    }

    // MARK: Every size

    private nonisolated struct Size: CustomTestStringConvertible { let chapters: Int, scenes: Int, lines: Int; var testDescription: String { "\(chapters)×\(scenes), \(lines)" } }
    private nonisolated static let sizes = [Size(chapters: 1, scenes: 1, lines: 0), Size(chapters: 1, scenes: 60, lines: 3), Size(chapters: 12, scenes: 1, lines: 1), Size(chapters: 25, scenes: 3, lines: 6), Size(chapters: 120, scenes: 5, lines: 20)]

    @Test(arguments: sizes, [CGSize(width: 420, height: 500), CGSize(width: 1180, height: 760), CGSize(width: 2400, height: 1300)])
    private func nothingLiesOnAnythingElse(_ size: Size, _ room: CGSize) async throws {
        let stage = try await StorylineStage(StoryBooks.long(size.chapters, size.scenes, lines: size.lines), size: room), layout = stage.page.layout, book = stage.page.book
        for (above, below) in zip(layout.blocks, layout.blocks.dropFirst()) { #expect(below.frame.minY >= above.frame.maxY) }
        for (index, block) in layout.blocks.enumerated() {
            #expect(block.length <= block.frame.height + 0.001 && abs(block.length - layout.scale * CGFloat(book.chapters[index].words)) < 0.001)
            for stop in book.chapters[index].stops { #expect(block.frame.insetBy(dx: -1, dy: -0.5).contains(CGPoint(x: 5, y: layout.y[stop]))) }
        }
        #expect(zip(layout.y, layout.y.dropFirst()).allSatisfy { $1 - $0 >= 5.9 }, "Dots don’t touch")
        #expect(layout.x.first! > layout.blocks[0].frame.maxX && zip(layout.x, layout.x.dropFirst()).allSatisfy { $1 - $0 >= 25 })
        let tags = layout.tags + [layout.new]
        for one in tags.indices { for two in tags.indices where two > one { #expect(!tags[one].intersects(tags[two]), "\(one) and \(two)") } }
        #expect(tags.allSatisfy { $0.maxY <= layout.blocks[0].frame.minY })
    }

    @Test func veryShortChaptersAreSeenToBeShort() async throws {
        let stage = try await StorylineStage(StoryBooks.long(10, 1, lines: 0) { $0 == 4 ? 20_000 : $0 == 7 ? 3 : 60 }), layout = stage.page.layout
        #expect(layout.blocks[4].length == layout.blocks[4].frame.height)
        #expect(layout.blocks[7].frame.height == StorylinesLayout.line && layout.blocks[7].length < 1)
        #expect(layout.blocks.last!.frame.maxY <= 680)
    }

    /// Its length is the one thing the bar says, so no point of it may be lost at the corner.
    @Test func theBarOfAShortChapterShowsAllOfItsLength() async throws {
        let stage = try await StorylineStage(StoryBooks.mystery()), layout = stage.page.layout
        for (chapter, block) in zip(stage.page.book.chapters, layout.blocks) where block.length < block.frame.height {
            let map = try drawn(StorylinesDrawing.chapter(chapter, block, title: layout.title, words: layout.words), block.frame.size)
            let bar = try (0..<map.pixelsHigh).count { try #require(map.colorAt(x: 0, y: $0)) != #require(map.colorAt(x: 5, y: $0)) }
            #expect(abs(CGFloat(bar) - max(block.length, 1)) <= 1, "\(chapter.title): \(bar) of \(block.length)")
        }
    }

    /// Whatever order the places come in, the line that joins two dots passes below every line between them.
    @Test func aJoiningLineIsBrokenAtEveryLineItPasses() throws {
        let map = try drawn(StorylinesDrawing.row(first: 20, last: 180, gaps: [140, 60, 100], thin: 1, isQuiet: false), CGSize(width: 200, height: 4))
        func isDrawn(_ x: Int) throws -> Bool { try #require(map.colorAt(x: x, y: 2)).alphaComponent > 0.1 }
        for x in [60, 100, 140] { #expect(try !isDrawn(x)) }
        for x in [40, 80, 120, 160] { #expect(try isDrawn(x)) }
    }

    private func drawn(_ drawing: BoardDrawing, _ size: CGSize) throws -> NSBitmapImageRep {
        let map = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width.rounded(.up)), pixelsHigh: Int(size.height.rounded(.up)), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: map)
        drawing.draw(CGRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        return map
    }

    @Test func aLongBookStartsWithoutNamesAndCanHaveThem() async throws {
        let stage = try await StorylineStage(StoryBooks.long(120, 5, lines: 20)), dots = stage.page.layout.y.count
        #expect(stage.page.layout.isLong && !stage.page.layout.showsNames && dots == 600)
        stage.page.turnNames()
        #expect(stage.page.layout.showsNames && stage.page.layout.y.count == dots)
    }

    @Test func aNarrowWindowGivesUpTheNamesOfScenesFirst() async throws {
        let wide = try await StorylineStage(StoryBooks.mystery()), narrow = try await StorylineStage(StoryBooks.mystery(), size: CGSize(width: 560, height: 700))
        #expect(wide.page.layout.showsNames && !narrow.page.layout.showsNames)
        #expect(narrow.page.layout.runs.map(\.count) == wide.page.layout.runs.map(\.count), "Nothing else is missing")
        narrow.page.view.frame.size = CGSize(width: 1180, height: 760)
        narrow.page.view.layoutSubtreeIfNeeded()
        #expect(narrow.page.layout == wide.page.layout)
    }

    @Test func partsAreHeadingsAndScenesWithoutAPlaceAreBelow() async throws {
        var ids = IdentityMaker(Dice()), book = try PracticeBook.book([], loose: ["= The dance\n\nThey danced."])
        let part = try book.addSection(role: .part, title: "The island", ids: &ids), chapter = try book.addSection(role: .chapter, title: "Landing", inside: part, ids: &ids)
        _ = try book.addSection(role: .dedication, title: "For nobody", in: .front, ids: &ids)
        try book.type("They landed. Nobody came.", replacing: 0..<0, in: chapter, ids: &ids)
        let stage = try await StorylineStage(book), shown = stage.page.book
        #expect(shown.chapters.map(\.title) == ["The island", "Landing", "The dance"] && shown.chapters[0].isHeading && shown.chapters[1].words == 4)
        #expect(try #require(stage.page.layout.loose) > stage.page.layout.blocks[1].frame.maxY && shown.stops.last?.isLoose == true)
    }

    /// The large one, so that nobody finds out from a real book.
    @Test func theLargestBookIsDrawnQuickly() async throws {
        let stage = try await StorylineStage(StoryBooks.long(120, 5, lines: 20)), clock = ContinuousClock()
        let line = try stage.line("Question number 1")
        let worked = clock.measure { stage.click(line) }
        let ring = try stage.cell("Question number 1", 11), chosen = clock.measure { stage.click(ring) }
        let map = try #require(stage.page.view.bitmapImageRepForCachingDisplay(in: stage.page.view.bounds))
        let drawn = clock.measure { stage.page.view.cacheDisplay(in: stage.page.view.bounds, to: map) }
        stage.board.zoomToFit(nil)
        let whole = clock.measure { stage.page.view.cacheDisplay(in: stage.page.view.bounds, to: map) }
        print("120 chapters, 600 scenes, 20 storylines: worked out in \(worked), a scene chosen in \(chosen), drawn in \(drawn), as a whole in \(whole), \(stage.board.contents.things.count) things")
        #expect(worked < .seconds(2) && chosen < .seconds(2) && drawn < .seconds(2) && whole < .seconds(4))
    }
}

private struct Dice: RandomNumberGenerator {
    private var state: UInt64 = 77
    mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return state ^ state >> 31
    }
}
