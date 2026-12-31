import AppKit
import InventedText
import ProjectModel
import Testing
@testable import ProjectEditor

/// Wherever the pointer is a text cursor, a click belongs to the page. A window gives the keyboard to the view it finds there.
@MainActor
@Suite("A click on the page")
struct PageClickTests {
    /// From the left edge to the right one. The upper and lower edge can have a blur of AppKit's own.
    private static let across = [0.0, 0.02, 0.05, 0.5, 0.9, 0.95, 0.98, 1], down = [0.1, 0.3, 0.5, 0.7, 0.9]

    /// The places in its own scroll view where a click would go to somebody else, or to somebody who doesn't take the
    /// keyboard. A scroller lies on the page and has its own pointer.
    private func lost(on page: NSTextView) throws -> [String] {
        let around = try #require(page.enclosingScrollView ?? page.superview), above = try #require(around.superview)
        let room = page.visibleRect.insetBy(dx: 1, dy: 1)
        #expect(room.width > 100 && room.height > 10)
        return Self.across.flatMap { x in
            Self.down.compactMap { y in
                let point = NSPoint(x: room.minX + room.width * x, y: room.minY + room.height * y)
                let hit = around.hitTest(above.convert(point, from: page))
                if let hit, hit is NSScroller || hit.isDescendant(of: page) && (hit !== page || hit.acceptsFirstResponder) { return nil }
                return "\(x), \(y): \(hit.map { "\(type(of: $0))" } ?? "nobody")"
            }
        }
    }

    @Test("In the text, beside it on both sides and below it, in a window of any width", arguments: [380, 570, 1000, 1600])
    func page(width: Double) throws {
        let bench = try Bench(try InventedText.cast(), size: NSSize(width: width, height: 760))
        let lost = try lost(on: bench.page)
        #expect(lost == [])
    }

    // MARK: Scripts

    /// Every kind of line, each of another width and some of several rows, so there is margin on both sides of nearly all of it.
    private static func script(_ form: FormID) throws -> Project {
        var ids = IdentityMaker(InventedText.Dice(21)), project = Project(id: ids.make(), title: "The Salt Ferry", form: form)
        let rules = ProjectForm.named(form), id = try project.addSection(role: rules.bodyRoles[0], ids: &ids)
        let long = "It’s forty minutes when the tide is in a good mood, and longer when it isn’t. Nobody has ever asked it which."
        let lines: [(BlockKind, ExactString)] = [
            (.sceneHeading, "int. ferry - night"), (rules.telling, ExactString(long)), (.cue, "Ansgar"), (.parenthetical, "quietly"),
            (.dialogue, ExactString(long)), (.cue, "Ilse"), (.dialogue, "No."), (.transition, "cut to:"), (.cue, ""),
        ]
        let blocks = lines.map { TextBlock(id: ids.make(), kind: $0.0, text: $0.1) }
        let header = try #require(project.sections[id]?.header)
        try project.setSection(ProjectSection(header: header, scenes: [ProjectScene(id: ids.make(), blocks: blocks)]))
        return project
    }

    @Test("In a script, beside a name, a line and a transition", arguments: [FormID.screenplay, .stagePlay], [380, 760, 1600])
    func script(form: FormID, width: Double) throws {
        let bench = try Bench(try Self.script(form), size: NSSize(width: width, height: 760))
        let lost = try lost(on: bench.page)
        #expect(lost == [])
    }

    /// The margins are half of such a page. A click there means the row beside it: its beginning on the left, its end on the right.
    @Test("In a script the caret comes to the row that was clicked beside", arguments: [FormID.screenplay, .stagePlay], [380, 760])
    func besideLines(form: FormID, width: Double) throws {
        let bench = try Bench(try Self.script(form), size: NSSize(width: width, height: 760)), page = bench.page
        #expect(PageClicks.missed(page, bench.current) == [])
    }

    // MARK: Elsewhere

    @Test("On both of two pages")
    func twoPages() throws {
        let project = try InventedText.cast(), chapters = project.outline.all
        let bench = try Bench(project, size: NSSize(width: 1400, height: 760), beside: chapters[1])
        #expect(bench.pages.pages.count == 2)
        for editor in bench.pages.pages {
            let lost = try lost(on: editor.page)
            #expect(lost == [])
        }
    }

    /// Notes and footnotes are such views too, and have their margins from AppKit.
    @Test("In the margins of a note", arguments: [0.0, 6, 40])
    func note(margin: Double) throws {
        let bench = try Bench(), window = NSWindow.forTest(NSSize(width: 300, height: 200))
        let note = JottingEditor(bench.session, clipboard: bench.editor.clipboard, margin: NSSize(width: margin, height: 4))
        window.contentViewController = note
        window.setContentSize(NSSize(width: 300, height: 200))
        note.show(.scene(try #require(bench.current.scenes.first).id), named: "Scene 1")
        note.page.string = Array(repeating: "Salt in the hair", count: 20).joined(separator: "\n")
        window.layoutIfNeeded()
        let lost = try lost(on: note.page)
        #expect(lost == [])
    }

    @Test("Nothing beside the page or on a hidden one, and what stands on the page keeps its own clicks")
    func others() throws {
        let bench = try Bench(try InventedText.cast()), page = bench.page, parent = try #require(page.superview)
        func hit(_ x: CGFloat, _ y: CGFloat) -> NSView? { page.hitTest(parent.convert(NSPoint(x: x, y: y), from: page)) }
        #expect(hit(-1, 300) == nil && hit(page.bounds.maxX + 1, 300) == nil && hit(100, page.bounds.maxY + 1) == nil)
        let title = try #require(page.subviews.first { $0 is PageTitle })
        #expect(hit(title.frame.midX, title.frame.midY)?.isDescendant(of: title) == true)
        page.isHidden = true
        #expect(hit(page.bounds.maxX - 3, 300) == nil)
    }

    @Test("Beside a line, the caret comes to its end")
    func caret() throws {
        let bench = try Bench(try InventedText.cast()), page = bench.page
        let line = page.frame(of: 0), index = page.characterIndexForInsertion(at: NSPoint(x: page.bounds.maxX - 4, y: line.midY))
        #expect(index > 0 && abs(page.frame(of: index - 1).midY - line.midY) < 2)
    }
}

/// Clicks on both sides of every row.
@MainActor enum PageClicks {
    /// The rows where one brings the caret anywhere else than to the end that is nearer.
    static func missed(_ page: WritingView, _ section: ProjectSection) -> [String] {
        guard let layout = page.layoutManager, let container = page.textContainer else { return ["no layout"] }
        layout.ensureLayout(for: container)
        var missed: [String] = [], start = 0
        for block in section.blocks {
            let glyphs = layout.glyphRange(forCharacterRange: NSRange(location: start, length: block.length + 1), actualCharacterRange: nil)
            layout.enumerateLineFragments(forGlyphRange: glyphs) { _, used, _, row, _ in
                let words = layout.characterRange(forGlyphRange: row, actualGlyphRange: nil), y = used.midY + page.textContainerOrigin.y
                let left = page.characterIndexForInsertion(at: NSPoint(x: 3, y: y)), right = page.characterIndexForInsertion(at: NSPoint(x: page.bounds.maxX - 3, y: y))
                // Behind the last letter of a row, the caret may stand before or after the space it breaks at.
                if left != words.location || !(words.upperBound - 1...words.upperBound).contains(right) || right > start + block.length {
                    missed.append("\(block.kind) \(words): \(left), \(right)")
                }
            }
            start += block.length + 1
        }
        return missed
    }
}
