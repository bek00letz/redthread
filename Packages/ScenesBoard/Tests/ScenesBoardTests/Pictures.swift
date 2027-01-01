import AppKit
import BoardSurface
import PeopleBoard
import PracticeBook
import ProjectEditor
import ProjectModel
import Testing
@testable import ScenesBoard

/// Pictures for looking at, only when a folder for them is named. No window is needed.
@Suite("Pictures of the scenes", .enabled(if: ProcessInfo.processInfo.environment["BOARD_PICTURES"] != nil), .serialized) @MainActor
struct Pictures {
    private func write(_ view: NSView, _ name: String, _ look: String) throws {
        view.layoutSubtreeIfNeeded()
        // The board draws a few things at a time.
        var map: NSBitmapImageRep?
        for _ in 0..<40 {
            map = view.bitmapImageRepForCachingDisplay(in: view.bounds)
            view.effectiveAppearance.performAsCurrentDrawingAppearance { if let map { view.cacheDisplay(in: view.bounds, to: map) } }
        }
        let shown = try #require(map), ground = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.effectiveAppearance.performAsCurrentDrawingAppearance {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: ground)
            NSColor.windowBackgroundColor.setFill()
            view.bounds.fill()
            shown.draw(in: view.bounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            NSGraphicsContext.restoreGraphicsState()
        }
        let folder = try #require(ProcessInfo.processInfo.environment["BOARD_PICTURES"])
        try ground.representation(using: .png, properties: [:])?.write(to: URL(filePath: folder).appending(path: "built-scenes-\(name)-\(look).png"))
    }

    @Test(arguments: [("light", NSAppearance.Name.aqua), ("dark", .darkAqua), ("contrast", .accessibilityHighContrastAqua)])
    func pictures(_ look: String, _ appearance: NSAppearance.Name) async throws {
        let short = try await Stage(Books.short(), Books.names, size: CGSize(width: 1560, height: 560), appearance: appearance)
        try write(short.page.view, "1-short", look)
        short.pick(try short.card("Maren"))
        try write(short.page.view, "2-followed", look)
        let paper = try #require(short.page.paper(for: short.stop(4)))
        paper.view.appearance = NSAppearance(named: appearance)
        try write(paper.view, "3-words", look)
        guard look != "contrast" else { return }
        let boards = StoryBoards(PeopleDesk(short.session, short.reader), short.session, short.reader)
        boards.scenes.chapter = short.page.chapter
        boards.view.appearance = NSAppearance(named: appearance)
        for (name, size, text) in [("9-with-the-switch", CGSize(width: 1000, height: 640), 1.0), ("10-narrow", CGSize(width: 480, height: 560), 1), ("11-large-text", CGSize(width: 1000, height: 640), 1.5)] {
            boards.view.frame.size = size
            boards.textSize = PageLook.usualSize * text
            boards.show(.scenes)
            boards.view.layoutSubtreeIfNeeded()
            boards.scenes.viewWillAppear()
            boards.scenes.board.lookFromTheBeginning()
            try write(boards.view, name, look)
        }
        let middle = try await Stage(Books.long(9, 4), Books.names, appearance: appearance)
        try write(middle.page.view, "4-middle", look)
        middle.board.viewport = BoardViewport(center: CGPoint(x: 900, y: 300), zoom: 1)
        try write(middle.page.view, "5-names-at-the-edge", look)
        let long = try await Stage(Books.long(30, 5), Books.names, appearance: appearance)
        try write(long.page.view, "6-chapters", look)
        long.page.turn()
        try write(long.page.view, "7-all-scenes", look)
        let empty = try await Stage(PracticeBook.book([("", ["It rained."])]), [], size: CGSize(width: 760, height: 460), appearance: appearance)
        try write(empty.page.view, "8-empty", look)
    }
}
