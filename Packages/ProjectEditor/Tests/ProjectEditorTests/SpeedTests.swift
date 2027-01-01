import AppKit
import InventedText
import ProjectFile
import ProjectModel
import ProjectSession
import Testing
@testable import ProjectEditor

/// Measured in an optimised build on GitHub's machine. The limits are generous; the numbers are in the report.
@Suite("Speed", .serialized, .needsScreen, .enabled(if: ProcessInfo.processInfo.environment["SPEED_REPORT"] != nil)) @MainActor
struct SpeedTests {
    /// Six chapters, the first of 20,000 words, 120,000 in all.
    static func book() throws -> Project { try InventedText.long(chapters: 6, wordsPerChapter: 20_000, scenesPerChapter: 12) }

    private func measure(_ count: Int, _ body: (Int) throws -> Void) rethrows -> [Double] {
        try (0..<count).map { index in
            let start = ContinuousClock.now
            try body(index)
            let time = start.duration(to: .now)
            return Double(time.components.attoseconds) / 1e15 + Double(time.components.seconds) * 1000
        }
    }

    private func report(_ name: String, _ times: [Double]) throws {
        let sorted = times.sorted()
        func at(_ share: Double) -> String {
            sorted[min(sorted.count - 1, Int(Double(sorted.count) * share))].formatted(.number.precision(.fractionLength(2)))
        }
        // Which ones missed a frame says whether it is the first one warming up or something that comes back.
        let late = times.enumerated().filter { $0.element > 16 }.map { "\($0.offset + 1): \(Int($0.element.rounded()))" }
        let line = "| \(name) | \(at(0.5)) | \(at(0.95)) | \(at(1)) | \(times.count) | \(late.prefix(8).joined(separator: ", ")) |\n"
        let url = URL(filePath: try #require(ProcessInfo.processInfo.environment["SPEED_REPORT"]))
        if !FileManager.default.fileExists(atPath: url.path) {
            try Data("| What | Usual ms | Slow (95%) ms | Slowest ms | Times | Over 16 ms (which: ms) |\n|---|--:|--:|--:|--:|---|\n".utf8).write(to: url)
        }
        let file = try FileHandle(forWritingTo: url)
        try file.seekToEnd()
        try file.write(contentsOf: Data(line.utf8))
        try file.close()
    }

    @Test("From the key to the drawn letter, in a chapter of 20,000 words")
    func typing() throws { try typing(on: try Bench(try Self.book()), "") }

    @Test("The same in a screenplay of 20,000 words, with names offered while they are typed")
    func typingAScript() throws {
        var ids = IdentityMaker(InventedText.Dice(5)), project = Project(id: ids.make(), form: .screenplay)
        let id = try project.addSection(role: .script, ids: &ids), names: [ExactString] = ["Ansgar", "Ilse", "Marek", "Ada", "Old woman"]
        let scenes = (0..<120).map { index in
            let talk = (0..<12).flatMap { line in [
                TextBlock(id: ids.make(), kind: .cue, text: names[(index + line * 3) % 5]),
                TextBlock(id: ids.make(), kind: .dialogue, text: "Nobody crosses twice in a night, she says, and least of all with salt."),
            ] }
            return ProjectScene(id: ids.make(), blocks: [TextBlock(id: ids.make(), kind: .sceneHeading, text: ExactString("int. room \(index) - night"))] + talk)
        }
        try project.setSection(ProjectSection(header: try #require(project.sections[id]).header, scenes: scenes))
        try typing(on: try Bench(project), " of a screenplay")
        // A name, which is looked up in the whole book with every letter.
        let bench = try Bench(project)
        bench.window.bringOntoScreen()
        bench.select(bench.current.length - 1)
        // Every key by itself: two Returns out of the speech before, Tab to a name, and its letters.
        let letters = Array("Ansgar"), keys = letters.count + 3
        let times = measure(20 * keys) { index in
            switch index % keys {
            case 0, 1: bench.page.insertNewline(nil)
            case 2: bench.page.insertTab(nil)
            case let key: bench.page.insertText(String(letters[key - 3]), replacementRange: NSRange(location: NSNotFound, length: 0))
            }
            bench.draw()
        }
        try report("Typing a name in a screenplay", times)
        #expect(times.sorted()[times.count * 95 / 100] < 16)
    }

    @Test("The same with a second page beside it, in another chapter and in the same one", arguments: [false, true])
    func typingBeside(_ isSame: Bool) throws {
        let book = try Self.book(), all = book.outline.all
        let bench = try Bench(book, section: all[0], size: NSSize(width: 1500, height: 900), beside: isSame ? all[0] : all[1])
        let other = try #require(bench.pages.other)
        // Read from its middle, which is the hard case: everything typed above has to leave that line where it is.
        other.page.scrollRangeToVisible(NSRange(location: bench.safe(other.storage.length * 3 / 4), length: 0))
        try typing(on: bench, isSame ? ", the same chapter beside it" : ", another chapter beside it")
    }

    private func typing(on bench: Bench, _ situation: String) throws {
        bench.window.bringOntoScreen()
        DrawCounter.watch(bench)
        if let other = bench.pages.other { AskedToDraw.watch(other.page) }
        #expect(bench.text.split(whereSeparator: \.isWhitespace).count >= 20_000)
        for (name, position) in [("start", 40), ("middle", bench.current.length / 2), ("end", bench.current.length - 1)] {
            bench.select(bench.safe(position))
            bench.page.scrollRangeToVisible(bench.page.selectedRange())
            bench.draw()
            let letters = Array("and the lamps went out one by one along the wall ")
            let before = bench.current.length, drawn = DrawCounter.count
            var placed = 0
            let times = measure(240) { index in
                let letter = String(letters[index % letters.count])
                let event = NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: bench.window.windowNumber, context: nil, characters: letter,
                    charactersIgnoringModifiers: letter, isARepeat: false, keyCode: 0
                )!
                // What a key press does: the view interprets it, the project changes, the page is laid out and drawn.
                bench.page.interpretKeyEvents([event])
                bench.draw()
                if bench.pages.other?.areLinesWaiting == false { placed += 1 }
            }
            bench.check(name)
            // As long as somebody types elsewhere in the same chapter, the page being read is left alone.
            if bench.pages.other?.section == bench.editor.section { #expect(placed == 0) }
            // Otherwise this would have measured nothing.
            #expect(bench.current.length == before + 240)
            #expect(DrawCounter.count >= drawn + 240, "\(DrawCounter.count - drawn) of 240 letters were drawn")
            try report("Typing one letter, at the \(name) of the chapter\(situation)", times)
            #expect(times.sorted()[times.count * 95 / 100] < 16, "\(name): a letter must fit in a frame")
        }
        let returns = measure(40) { _ in
            bench.page.insertNewline(nil)
            bench.draw()
        }
        try report("Return\(situation)", returns)
        let undos = measure(40) { _ in
            bench.session.undo()
            bench.draw()
        }
        try report("Undo\(situation)", undos)
    }

    @Test("Switching between chapters of 20,000 words")
    func switching() throws {
        let bench = try Bench(try Self.book())
        bench.window.bringOntoScreen()
        let all = bench.session.project.outline.all
        let times = measure(24) { index in
            bench.editor.show(all[(index + 1) % all.count])
            bench.draw()
        }
        try report("Switching to another chapter", times)
        #expect(times.sorted()[times.count / 2] < 500)
    }

    @Test("Finding and replacing, in 120,000 words")
    func finding() async throws {
        let bench = try Bench(try Self.book()), project = bench.session.project
        func time(_ count: Int, _ body: (Int) async throws -> Void) async throws -> [Double] {
            var times: [Double] = []
            for index in 0..<count {
                let start = ContinuousClock.now
                try await body(index)
                let time = start.duration(to: .now)
                times.append(Double(time.components.attoseconds) / 1e15 + Double(time.components.seconds) * 1000)
            }
            return times
        }
        try report("Finding for the first time, in the background", try await time(6) { _ in
            let found = await BookFinder().find(FindQuery("the"), in: project)
            #expect((found?.matches.count ?? 0) > 5000)
        })
        let finder = BookFinder(), typed = "the lamps went out one by"
        await finder.prepare(project, .project)
        try report("Finding while the words are typed, in the background", try await time(typed.count) { index in
            _ = await finder.find(FindQuery(String(typed.prefix(index + 1))), in: project)
        })

        /// Types with pauses, so that whatever follows has the time to.
        func pausing(_ name: String) async throws {
            let held = Heartbeat()
            for letter in "her wet " {
                bench.page.insertText(String(letter), replacementRange: NSRange(location: NSNotFound, length: 0))
                try await Task.sleep(for: .milliseconds(400))
            }
            try report(name, [held.stop()])
        }
        bench.select(40)
        try await pausing("Longest the page is held while writing with pauses")

        // The worst there is: every e in the book is found, framed, and followed while the author writes.
        let search = BookSearch(bench.session)
        search.onChange = { [weak search] _ in
            guard let search else { return }
            bench.editor.showFound(search.result.matches, current: search.currentMatch?.id)
        }
        func settle(_ isTrue: () -> Bool) async {
            let end = ContinuousClock.now + .seconds(20)
            while !isTrue(), .now < end { try? await Task.sleep(for: .milliseconds(5)) }
            #expect(isTrue())
        }
        search.open(.project, at: nil, isReplacing: true)
        let letters = Array("and the lamps went out one by one along the wall ")
        for (words, least, new) in [("the", 5000, 0), ("e", 50_000, 2)] {
            search.look(for: FindQuery(words))
            await settle { search.result.query.words == words && search.result.matches.count > least }
            search.go(to: 2)
            let count = search.result.matches.count
            try await pausing("The same, with every “\(words)” in the book framed")
            await settle { search.result.matches.count == count + new }
            let times = try await time(120) { index in
                bench.page.insertText(String(letters[index % letters.count]), replacementRange: NSRange(location: NSNotFound, length: 0))
                bench.draw()
            }
            try report("Typing one letter, with every “\(words)” in the book framed", times)
            #expect(times.sorted()[times.count * 95 / 100] < 32, "Typing must not stutter")
        }

        search.look(for: FindQuery("the"))
        search.replace(with: "that")
        await settle { search.result.query.words == "the" }
        let places = search.plan?.count ?? 0, replacing = Heartbeat()
        try report("Replacing \(places) places, with a version before", try await time(1) { _ in
            _ = try await search.replaceAll(undoName: { "Replace \($0)" }, keeping: "Before")
        })
        try report("Longest the page is held by that", [replacing.stop()])
        search.close()
    }

    @Test("Opening, saving and the journal, with 120,000 words")
    func files() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "speed-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "Book"), folders = WorkFolders(root: folder.appending(path: "Work"), fileExtension: "x")
        var package = ProjectPackage(project: try Self.book())
        try package.save(to: url)
        try report("Opening the file and its journal", measure(8) { _ in
            let opened = try OpenedProject.open(url, folders: WorkFolders(root: folder.appending(path: UUID().uuidString), fileExtension: "x"))
            #expect(opened.recovery.isQuiet)
        })
        var ids = IdentityMaker()
        let first = package.project.outline.all[0]
        try report("Saving everything, in the background", measure(8) { index in
            try package.project.type("\(index)", replacing: 0..<0, in: first, ids: &ids)
            try package.save()
        })
        let session = ProjectSession(try OpenedProject.open(url, folders: folders))
        var times: [Double] = []
        for index in 0..<20 {
            try session.change("Typing") { project, ids in
                try project.type("\(index)", replacing: 0..<0, in: first, ids: &ids)
                return nil
            }
            let start = ContinuousClock.now
            await session.flush()
            let time = start.duration(to: .now)
            times.append(Double(time.components.attoseconds) / 1e15 + Double(time.components.seconds) * 1000)
        }
        try report("Writing to the journal, in the background", times)
        await session.close()
    }
}

/// Says for how long nothing else could run on the main thread.
@MainActor
private final class Heartbeat {
    private var longest = 0.0, isOver = false

    init() {
        Task {
            var last = ContinuousClock.now
            while !isOver {
                try? await Task.sleep(for: .milliseconds(1))
                let time = last.duration(to: .now)
                longest = max(longest, Double(time.components.attoseconds) / 1e15 + Double(time.components.seconds) * 1000)
                last = .now
            }
        }
    }

    func stop() -> Double {
        isOver = true
        return longest
    }
}

/// Counts how often the line being typed is really drawn.
@MainActor
enum DrawCounter {
    static var count = 0

    final class Layout: NSLayoutManager {
        override func drawGlyphs(forGlyphRange range: NSRange, at origin: NSPoint) {
            super.drawGlyphs(forGlyphRange: range, at: origin)
            MainActor.assumeIsolated { DrawCounter.count += 1 }
        }
    }

    fileprivate static func watch(_ bench: Bench) {
        object_setClass(bench.editor.layout, Layout.self)
    }
}

/// Hears when the page being read has to be drawn anew. In a window outside an app, AppKit itself doesn't say.
private final class AskedToDraw: WritingView {
    static var isAsked = true

    static func watch(_ page: WritingView) {
        isAsked = true
        object_setClass(page, AskedToDraw.self)
    }

    override var needsDisplay: Bool {
        get { super.needsDisplay }
        set { if newValue { Self.isAsked = true }; super.needsDisplay = newValue }
    }

    override func setNeedsDisplay(_ rect: NSRect) {
        if rect.intersects(visibleRect) { Self.isAsked = true }
        super.setNeedsDisplay(rect)
    }

    override func setNeedsDisplay(_ rect: NSRect, avoidAdditionalLayout flag: Bool) {
        if owner?.isDrawnLater != true, rect.intersects(visibleRect) { Self.isAsked = true }
        super.setNeedsDisplay(rect, avoidAdditionalLayout: flag)
    }
}

extension Bench {
    /// Draws everything in view into a picture. A window outside an app draws nothing by itself. The real one
    /// draws only the lines that changed, so this measures more work than typing causes.
    fileprivate func draw() {
        // The page being read is drawn only when it asks for it, as in a real window.
        if let other = pages.other, AskedToDraw.isAsked {
            draw(other.page)
            AskedToDraw.isAsked = false
        }
        draw(page)
    }

    private func draw(_ page: WritingView) {
        page.viewWillDraw()
        page.layoutSubtreeIfNeeded()
        let area = page.visibleRect
        if canvas?.size != area.size { canvas = page.bitmapImageRepForCachingDisplay(in: area) }
        if let canvas { page.cacheDisplay(in: area, to: canvas) }
    }
}

extension OpenedProject.Recovery {
    var isQuiet: Bool { if case .nothing = self { true } else { false } }
}
