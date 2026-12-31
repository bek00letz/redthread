import AppKit
import OffScreen
@testable import PrintedPages
import ProjectModel
import Testing
@testable import ReadingPages

/// Every point of the pages and beside them: who takes a click there, and what it does. The window is on no screen.
@MainActor @Suite(.serialized)
struct ClickTests {
    private let reader: Reader, window: NSWindow
    private var ground: NSView { reader.page.view }

    init() throws {
        reader = try Reader {
            ($0.title, $0.author) = ("The salt road", "A. Writer")
            try Invented.fill(&$0, &$1, chapters: 3, words: 1200)
        }
        window = OffScreenSeenWindow(NSSize(width: 960, height: 728))
        window.contentViewController = reader.page
    }

    private func come(_ size: NSSize) async {
        window.setContentSize(size)
        await reader.come()
        reader.page.open.movesInTests = false
        window.layoutIfNeeded()
    }

    /// Of the whole ground, from edge to edge.
    private func points(_ step: CGFloat = 23) -> [CGPoint] {
        stride(from: 1, to: ground.bounds.width, by: step).flatMap { x in stride(from: 1, to: ground.bounds.height, by: step).map { CGPoint(x: x, y: $0) } }
    }

    private func event(_ type: NSEvent.EventType, _ point: CGPoint, _ clicks: Int = 1) -> NSEvent {
        NSEvent.mouseEvent(
            with: type, location: ground.convert(point, to: nil), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, clickCount: clicks, pressure: 1
        )!
    }

    private func hit(_ point: CGPoint) -> NSView? { ground.hitTest(ground.convert(point, to: ground.superview)) }

    /// As the window hands it on: the release goes to whoever took the press.
    private func click(_ point: CGPoint, _ clicks: Int = 1, releasedAt end: CGPoint? = nil) {
        let taker = hit(point)
        taker?.mouseDown(with: event(.leftMouseDown, point, clicks))
        taker?.mouseUp(with: event(.leftMouseUp, end ?? point, clicks))
    }

    @Test(arguments: [NSSize(width: 380, height: 640), NSSize(width: 960, height: 728), NSSize(width: 1700, height: 900)], [PageKind.book, .manuscript])
    func aClickBesideAPageOnlyTakesTheKeyboardAndADoubleClickOnOneLeadsThere(size: NSSize, kind: PageKind) async throws {
        await come(size)
        reader.page.strip.onChoose(PageChoice(kind))
        await reader.until { !reader.page.typesetting.isBusy }
        window.layoutIfNeeded()
        let open = reader.page.open, book = try #require(open.book)
        #expect(reader.page.turn(to: reader.sections[1]))
        var picked: [(point: CGPoint, page: Int)] = [], wrong: [String] = []
        open.onPick = { picked.append(($0, $1)) }
        for point in points() where point.y < reader.page.strip.frame.minY {
            window.makeFirstResponder(nil)
            picked = []
            click(point)
            if window.firstResponder !== open { wrong.append("\(point): the keyboard is elsewhere") }
            if !picked.isEmpty { wrong.append("\(point): one click is enough") }
            click(point, 2)
            let inside = open.convert(point, from: ground), page = open.pages.first { open.frame(of: $0).contains(inside) }
            if picked.map(\.page) != [page].compactMap(\.self) { wrong.append("\(point): \(picked) and not \(String(describing: page))") }
            if let page, let there = picked.first?.point {
                let frame = open.frame(of: page), scale = frame.width / book.design.size.width
                if abs(there.x * scale - inside.x + frame.minX) > 0.01 || abs(there.y * scale - inside.y + frame.minY) > 0.01 { wrong.append("\(point): \(there) on the page") }
            }
        }
        #expect(wrong == [])
    }

    @Test func everyWordOnAPageLeadsToItself() async throws {
        await come(NSSize(width: 960, height: 728))
        #expect(reader.page.turn(to: reader.sections[1]))
        reader.page.open.turn(by: 1)
        let open = reader.page.open, book = try #require(open.book), ink = try #require(reader.page.ink), size = book.design.size
        var wrong: [String] = []
        #expect(open.pages.count == 2)
        for index in open.pages {
            let page = book.pages[index], left = page.isRight ? book.design.margins.inner : book.design.margins.outer
            for line in page.lines where !line.range.isEmpty && book.texts[line.text].block != nil {
                let own = try #require(book.texts[line.text].source(of: line.range))
                for part in stride(from: 0.02, through: 0.98, by: 0.08) {
                    let place = await ink.word(at: CGPoint(x: left + line.x + book.design.textWidth * part, y: line.y - 3), on: index)
                    if place?.block != book.texts[line.text].block || place?.range.overlaps(own) != true { wrong.append("\(index), \(line.y), \(part)") }
                }
            }
            // The margins belong to the words beside them.
            for x in stride(from: 1, to: size.width, by: 40) { for y in stride(from: 1, to: size.height, by: 40) {
                if await ink.word(at: CGPoint(x: x, y: y), on: index) == nil { wrong.append("\(index), \(x), \(y): nothing") }
            } }
        }
        #expect(wrong == [])
    }

    @Test(arguments: [NSSize(width: 380, height: 640), NSSize(width: 960, height: 400), NSSize(width: 1700, height: 900)])
    func inTheWholeBookAClickOpensWhatThePointerMarks(size: NSSize) async throws {
        await come(size)
        reader.page.showWhole(true)
        window.layoutIfNeeded()
        let grid = reader.page.whole.grid
        var pointer: CGPoint?
        grid.pointer = { pointer }
        var wrong: [String] = [], opened: [Int] = []
        grid.onOpen = { opened.append($0) }
        for y in [0, grid.bounds.height] {
            grid.scroll(CGPoint(x: 0, y: y))
            for point in points(17) where point.y < reader.page.strip.frame.minY {
                if hit(point) is NSScroller { continue }
                window.makeFirstResponder(nil)
                opened = []
                grid.mouseMoved(with: event(.mouseMoved, point))
                let marked = grid.pointed
                click(point)
                if window.firstResponder !== grid { wrong.append("\(point): the keyboard is elsewhere") }
                let inside = grid.convert(point, from: ground), there = (0..<grid.openings.count).first { grid.frame(of: $0).contains(inside) }
                if marked != there || opened.count != (there == nil ? 0 : 1) || opened.first != there.flatMap { grid.openings.pages(in: $0).first?.page } { wrong.append("\(point): marks \(String(describing: marked)), opens \(opened)") }
            }
        }
        #expect(wrong == [])

        // Whatever comes under a pointer that rests is marked then, and what goes from under it no longer.
        grid.scroll(.zero)
        let rest = ground.convert(CGPoint(x: grid.frame(of: 0).midX, y: grid.frame(of: 0).midY), from: grid)
        pointer = ground.convert(rest, to: nil)
        grid.mouseMoved(with: event(.mouseMoved, rest))
        #expect(grid.pointed == 0)
        for y in stride(from: 0, to: max(grid.bounds.height - grid.visibleRect.height, 1), by: 31) {
            grid.scroll(CGPoint(x: 0, y: y))
            let inside = grid.convert(rest, from: ground)
            #expect(grid.pointed == (0..<grid.openings.count).first { grid.frame(of: $0).contains(inside) })
        }
    }

    @Test func aPressThatBeganElsewhereOpensNothing() async throws {
        await come(NSSize(width: 960, height: 728))
        reader.page.showWhole(true)
        window.layoutIfNeeded()
        let grid = reader.page.whole.grid
        var opened: [Int] = []
        grid.onOpen = { opened.append($0) }
        func middle(_ opening: Int) -> CGPoint { ground.convert(CGPoint(x: grid.frame(of: opening).midX, y: grid.frame(of: opening).midY), from: grid) }
        let beside = ground.convert(CGPoint(x: 2, y: 2), from: grid)
        click(beside, releasedAt: middle(grid.chosen))
        click(middle(1), releasedAt: middle(2))
        click(middle(1), releasedAt: beside)
        #expect(opened == [])
        click(middle(1))
        #expect(opened == [1])
    }

    /// Many people click twice on whatever they want to open. The second click comes to the pages that are there by then.
    @Test func aDoubleClickInTheWholeBookOpensThePagesAndNoMore() async throws {
        await come(NSSize(width: 960, height: 728))
        reader.page.showWhole(true)
        window.layoutIfNeeded()
        let grid = reader.page.whole.grid, open = reader.page.open
        var picked = 0
        open.onPick = { _, _ in picked += 1 }
        // Where a page will be.
        let point = try #require(points(5).first { point in
            (1..<grid.openings.count).contains { grid.frame(of: $0).contains(grid.convert(point, from: ground)) } && open.frame(of: 1).insetBy(dx: 40, dy: 40).contains(open.convert(point, from: ground))
        })
        click(point)
        #expect(reader.page.placeForKeyboard === open)
        click(point, 2)
        #expect(picked == 0 && reader.page.placeForKeyboard === open)
        // Two clicks of their own lead to the word.
        click(point)
        click(point, 2)
        #expect(picked == 1)
    }

    @Test func theLineBelowThePagesKeepsItsClicks() async throws {
        await come(NSSize(width: 960, height: 728))
        for point in points(11) where point.y >= reader.page.strip.frame.minY {
            #expect(hit(point)?.isDescendant(of: reader.page.strip) == true)
        }
    }
}
