import AppKit
import InventedText
import ProjectFile
import ProjectModel
import ProjectSession
import Testing
@testable import ProjectEditor

/// Measured in an optimised build on GitHub's machine. The limits are generous; the numbers are in the report.
@Suite("Speed", .serialized, .enabled(if: ProcessInfo.processInfo.environment["SPEED_REPORT"] != nil)) @MainActor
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
    func typing() throws {
        let bench = try Bench(try Self.book())
        bench.window.orderFrontRegardless()
        DrawCounter.watch(bench)
        #expect(bench.text.split(whereSeparator: \.isWhitespace).count >= 20_000)
        for (name, position) in [("start", 40), ("middle", bench.current.length / 2), ("end", bench.current.length - 1)] {
            bench.select(bench.safe(position))
            bench.page.scrollRangeToVisible(bench.page.selectedRange())
            bench.draw()
            let letters = Array("and the lamps went out one by one along the wall ")
            let before = bench.current.length, drawn = DrawCounter.count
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
            }
            bench.check(name)
            // Otherwise this would have measured nothing.
            #expect(bench.current.length == before + 240)
            #expect(DrawCounter.count >= drawn + 240, "\(DrawCounter.count - drawn) of 240 letters were drawn")
            try report("Typing one letter, at the \(name) of the chapter", times)
            #expect(times.sorted()[times.count * 95 / 100] < 16, "\(name): a letter must fit in a frame")
        }
        let returns = measure(40) { _ in
            bench.page.insertNewline(nil)
            bench.draw()
        }
        try report("Return", returns)
        let undos = measure(40) { _ in
            bench.session.undo()
            bench.draw()
        }
        try report("Undo", undos)
    }

    @Test("Switching between chapters of 20,000 words")
    func switching() throws {
        let bench = try Bench(try Self.book())
        bench.window.orderFrontRegardless()
        let all = bench.session.project.outline.all
        let times = measure(24) { index in
            bench.editor.show(all[(index + 1) % all.count])
            bench.draw()
        }
        try report("Switching to another chapter", times)
        #expect(times.sorted()[times.count / 2] < 500)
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

extension Bench {
    /// Draws everything in view into a picture. A window outside an app draws nothing by itself. The real one
    /// draws only the lines that changed, so this measures more work than typing causes.
    fileprivate func draw() {
        page.layoutSubtreeIfNeeded()
        let area = page.visibleRect
        if canvas?.size != area.size { canvas = page.bitmapImageRepForCachingDisplay(in: area) }
        if let canvas { page.cacheDisplay(in: area, to: canvas) }
    }
}

extension OpenedProject.Recovery {
    var isQuiet: Bool { if case .nothing = self { true } else { false } }
}
