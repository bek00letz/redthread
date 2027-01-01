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
    private func write(_ view: NSView, _ name: String, _ look: String, of board: String = "scenes") throws {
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
        try ground.representation(using: .png, properties: [:])?.write(to: URL(filePath: folder).appending(path: "built-\(board)-\(name)-\(look).png"))
    }

    @Test(arguments: [("light", NSAppearance.Name.aqua), ("dark", .darkAqua), ("contrast", .accessibilityHighContrastAqua), ("dark-contrast", .accessibilityHighContrastDarkAqua)])
    func storylines(_ look: String, _ appearance: NSAppearance.Name) async throws {
        func show(_ name: String, _ stage: StorylineStage) throws { try write(stage.page.view, name, look, of: "overview") }
        let all = try await StorylineStage(StoryBooks.mystery(), size: CGSize(width: 1180, height: 820), appearance: appearance)
        try show("1-all", all)
        all.click(try all.line("Who wrote the letter?"))
        try show("2-one-storyline-picked", all)
        all.click(try all.cell("Who wrote the letter?", 16))
        try show("3-it-comes-out-here", all)
        all.click(all.page.stop(12))
        try show("4-a-scene-picked", all)
        all.click("new")
        try show("5-a-new-one", all)
        guard look == "light" || look == "dark" else { return }
        try await show("6-no-storylines", StorylineStage(StoryBooks.mystery(lines: 0), size: CGSize(width: 1180, height: 820), appearance: appearance))
        try await show("7-narrow", StorylineStage(StoryBooks.mystery(), size: CGSize(width: 560, height: 760), appearance: appearance))
        try await show("8-large-text", StorylineStage(StoryBooks.mystery(), size: CGSize(width: 1180, height: 820), appearance: appearance, textSize: 1.5))
        try await show("9-25-chapters", StorylineStage(StoryBooks.long(25, 3, lines: 6), size: CGSize(width: 1180, height: 820), appearance: appearance))
        let long = try await StorylineStage(StoryBooks.long(120, 5, lines: 20), size: CGSize(width: 1400, height: 820), appearance: appearance)
        try show("10-120-chapters", long)
        long.board.viewport = BoardViewport(center: CGPoint(x: long.board.viewport.center.x, y: 1400), zoom: 1)
        try show("11-names-at-the-top", long)
        long.board.zoomToFit(nil)
        try show("12-120-chapters-whole", long)
        try await show("13-one-chapter", StorylineStage(StoryBooks.long(1, 3, lines: 1), size: CGSize(width: 1180, height: 620), appearance: appearance))
        try await show("14-empty", StorylineStage(PracticeBook.book([("", [""])]), size: CGSize(width: 760, height: 460), appearance: appearance))
        try await show("15-right-to-left", StorylineStage(StoryBooks.hebrew(), size: CGSize(width: 1180, height: 620), appearance: appearance))
        try await show("16-screenplay", StorylineStage(StoryBooks.script(.script, "A winter ferry", 24), size: CGSize(width: 1180, height: 820), appearance: appearance))
        try await show("17-play", StorylineStage(StoryBooks.script(.act, "", 7, parts: 3), size: CGSize(width: 1180, height: 820), appearance: appearance))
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
