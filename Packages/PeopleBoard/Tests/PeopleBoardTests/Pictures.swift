import AppKit
import BoardSurface
import ProjectModel
import StoryFacts
import StoryReading
import Testing
@testable import PeopleBoard

/// The books the board is looked at with. All of them invented.
enum Books {
    static let small = [
        "Maren Hallow lit the lamp. Maren Hallow’s sister Edda Lund had come for a week. Isolde’s mother Maren Hallow let her sleep.",
        "Maren Hallow’s son Tobin rowed out. Isolde’s father had built the boat. Perrin Quill waited for Tobin and Isolde.",
        "They never found Tobin. Perrin Quill went home with Isolde, and Edda Lund wrote to Maren Hallow.",
        "Perrin Quill came back.",
    ]
    static let smallNames = ["Maren Hallow", "Edda Lund", "Isolde", "Tobin", "Perrin Quill"]

    /// Everybody is in so many chapters, fewer the later they come.
    static func crowd(_ count: Int, chapters: Int = 12) -> [String] {
        let names = Crowd.names(count)
        return (0..<chapters).map { chapter in
            names.enumerated().filter { index, _ in index % chapters == chapter || index < count / (chapter + 2) }.map { "At noon \($1) came." }.joined(separator: " ")
        }
    }

    @MainActor static func small(_ appearance: NSAppearance.Name = .aqua) async throws -> Stage {
        let stage = try await Stage(small, smallNames, size: CGSize(width: 960, height: 560), appearance: appearance)
        try stage.say("Tobin", .friends, "Perrin Quill")
        try stage.reader.setDead(stage.id("Tobin"), true)
        try await stage.settle()
        // As for somebody who opens it now, and didn't watch it grow.
        stage.page.putInOrder(nil)
        return stage
    }

    /// Somebody with three families, and two who are no family.
    @MainActor static func families(_ appearance: NSAppearance.Name = .aqua) async throws -> Stage {
        let names = Crowd.names(16), stage = try await Stage(crowd(16, chapters: 6), names, size: CGSize(width: 1000, height: 1080), appearance: appearance)
        let children = [1: [4, 5, 6], 2: [7, 8], 3: [9]]
        for (wife, all) in children.sorted(by: { $0.key < $1.key }) {
            try stage.say(names[0], .married, names[wife])
            for child in all {
                try stage.say(names[0], .parent, names[child], word: "father")
                try stage.say(names[wife], .parent, names[child], word: "mother")
            }
        }
        try stage.say(names[5], .married, names[10])
        try stage.say(names[5], .parent, names[11], word: "mother")
        try stage.say(names[10], .parent, names[11], word: "father")
        try stage.say(names[12], .worksFor, names[0])
        try stage.say(names[13], .enemies, names[0])
        try await stage.settle()
        // As for somebody who opens it now, and didn't watch it grow.
        stage.page.putInOrder(nil)
        return stage
    }

    @MainActor static func large(_ count: Int, _ appearance: NSAppearance.Name = .aqua) async throws -> Stage {
        let names = Crowd.names(count), stage = try await Stage(crowd(count), names, size: CGSize(width: 1280, height: 860), appearance: appearance)
        try stage.say(names[2], .married, names[7])
        for child in [11, 30] {
            try stage.say(names[2], .parent, names[child], word: "mother")
            try stage.say(names[7], .parent, names[child], word: "father")
        }
        try stage.say(names[1], .siblings, names[14], word: "brother")
        try stage.say(names[1], .friends, names[2])
        try stage.say(names[40], .worksFor, names[21])
        try await stage.settle()
        // As for somebody who opens it now, and didn't watch it grow.
        stage.page.putInOrder(nil)
        return stage
    }
}

/// Pictures for looking at, only when a folder for them is named. No window is needed.
@Suite("Pictures of the people", .enabled(if: ProcessInfo.processInfo.environment["BOARD_PICTURES"] != nil), .serialized) @MainActor
struct Pictures {
    private func write(_ view: NSView, _ name: String, _ look: String) throws {
        view.layoutSubtreeIfNeeded()
        // The board draws a few cards at a time.
        var map: NSBitmapImageRep?
        for _ in 0..<40 {
            map = view.bitmapImageRepForCachingDisplay(in: view.bounds)
            view.effectiveAppearance.performAsCurrentDrawingAppearance { if let map { view.cacheDisplay(in: view.bounds, to: map) } }
        }
        if let shown = map, let ground = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
            view.effectiveAppearance.performAsCurrentDrawingAppearance {
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: ground)
                NSColor.windowBackgroundColor.setFill()
                view.bounds.fill()
                shown.draw(in: view.bounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                NSGraphicsContext.restoreGraphicsState()
            }
            map = ground
        }
        let folder = try #require(ProcessInfo.processInfo.environment["BOARD_PICTURES"])
        try map?.representation(using: .png, properties: [:])?.write(to: URL(filePath: folder).appending(path: "built-people-\(name)-\(look).png"))
    }

    @Test(arguments: [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)])
    func pictures(_ look: String, _ appearance: NSAppearance.Name) async throws {
        let small = try await Books.small(appearance)
        small.board.zoomToFit(nil)
        small.board.picked = []
        try write(small.page.view, "1-small", look)
        small.board.picked = [try small.name("Perrin Quill")]
        small.page.board(small.board, didPick: small.board.picked)
        try write(small.page.view, "2-picked", look)
        let line = try #require(small.page.lines.threads.first { $0.label == "sisters" || $0.label == "sister" })
        let paper = try #require(small.page.paper(for: line.id))
        paper.view.appearance = NSAppearance(named: appearance)
        try write(paper.view, "3-words", look)

        // Smaller and smaller, down to where names can't be read any more. Words stay whole until then.
        small.board.picked = [try small.name("Perrin Quill")]
        small.page.board(small.board, didPick: small.board.picked)
        for (index, zoom) in [0.7, 0.45, 0.32].enumerated() {
            small.board.viewport = BoardViewport(center: small.board.viewport.center, zoom: zoom)
            try write(small.page.view, "8-smaller-\(index + 1)", look)
        }
        let families = try await Books.families(appearance)
        families.board.zoomToFit(nil)
        families.board.picked = [try families.name(Crowd.names(1)[0])]
        families.page.board(families.board, didPick: families.board.picked)
        try write(families.page.view, "4-three-families", look)
        for (count, name) in [(60, "5-sixty"), (300, "6-three-hundred")] {
            let large = try await Books.large(count, appearance)
            large.openAgain(appearance)
            try write(large.page.view, name, look)
            large.board.zoomToFit(nil)
            if count == 300 { try write(large.page.view, "\(name)-all", look) }
        }
        let empty = try await Stage(["It rained."], [], size: CGSize(width: 760, height: 460), appearance: appearance)
        try write(empty.page.view, "7-empty", look)
    }
}
