import AppKit
import PracticeBoard
import ProjectEditor
import Testing
@testable import BoardSurface

/// Draws the board into memory and looks at the result. With BOARD_PICTURES set to a folder, the pictures are kept there.
@Suite("What the board looks like") @MainActor
struct PictureTests {
    private func picture(_ board: BoardView, _ look: NSAppearance.Name = .aqua, _ name: String? = nil) throws -> NSBitmapImageRep {
        board.appearance = NSAppearance(named: look)
        board.canvas.renew()
        let size = board.bounds.size
        let map = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        map.size = size
        // Until every word is sharp.
        repeat { board.canvas.cacheDisplay(in: board.canvas.bounds, to: map) } while !board.canvas.isFinished
        if let name, let folder = ProcessInfo.processInfo.environment["BOARD_PICTURES"] {
            try map.representation(using: .png, properties: [:])?.write(to: URL(filePath: folder).appending(path: "\(name).png"))
        }
        return map
    }

    /// How many points of the picture differ. Core Graphics smooths the edge of a slanted line a little differently when only
    /// a part of it is drawn, by less than anyone can see.
    private func differences(_ one: NSBitmapImageRep, _ other: NSBitmapImageRep, by most: Int = 64) throws -> Int {
        let a = try #require(one.bitmapData), b = try #require(other.bitmapData)
        return stride(from: 0, to: one.bytesPerRow * one.pixelsHigh, by: 4).count { place in (0..<3).contains { abs(Int(a[place + $0]) - Int(b[place + $0])) > most } }
    }

    @Test("The words on every card can be read, in every colour, also the author's own, light, dark and with more contrast")
    func readable() throws {
        let own = stride(from: 0, to: 0xFFFFFF, by: 0x0B3D91).map { NSColor(rgb: UInt32($0)) }
        for isDeep in [false, true] {
            for isHighContrast in [false, true] {
                for color in Pastel.allCases.map(\.choice.chosen) + own + [.black, .white, .gray] {
                    let colors = CardColors(color, isDeep: isDeep, isHighContrast: isHighContrast), what = "\(color), deep \(isDeep), high contrast \(isHighContrast)"
                    #expect(CardColors.contrast(colors.face, colors.ink) >= (isHighContrast ? 9 : 7), "\(what)")
                    #expect(CardColors.contrast(colors.face, colors.quiet) >= (isHighContrast ? 7 : 4.5), "\(what)")
                }
            }
        }
    }

    @Test("In the light a pastel is shown as the author chose it")
    func faithful() throws {
        let light = try #require(NSAppearance(named: .aqua))
        for pastel in Pastel.allCases {
            #expect(CardColors(pastel.choice.chosen, in: light).face == pastel.choice.chosen.usingColorSpace(.sRGB))
        }
    }

    @Test("The system may let go of a picture on any thread, also after the board gave its memory back")
    func letGoAnywhere() async throws {
        final class Held: @unchecked Sendable {
            var image: CGImage?
            init(_ image: CGImage?) { self.image = image }
            func letGo() { autoreleasepool { image = nil } }
        }
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB)), picture = BoardSurface.Picture()
        picture.prepare(Camera(size: CGSize(width: 40, height: 30)), Sheet(screen: 2, space: space))
        let held = autoreleasepool { Held(picture.image) }
        #expect(held.image?.width == 80)
        picture.giveBack()
        await Task.detached { held.letGo() }.value
        #expect(held.image == nil)
    }

    @Test("A picture that was moved, changed in places or zoomed is the same as one drawn anew")
    func keptIsTrue() throws {
        let contents = PracticeBoard.large(things: 80, threads: 120, .own), desk = Desk(contents, size: CGSize(width: 700, height: 500)), board = desk.board
        board.viewport = BoardViewport(center: CGPoint(x: 700, y: 500), zoom: 1)
        func same(_ what: String) throws {
            let size = board.bounds.size
            draw(board)
            let map = try picture(of: board)
            board.canvas.renew()
            let anew = try picture(of: board)
            let count = try differences(map, anew)
            if count > 0, let folder = ProcessInfo.processInfo.environment["BOARD_PICTURES"] {
                for (name, map) in [("kept", map), ("anew", anew)] { try map.representation(using: .png, properties: [:])?.write(to: URL(filePath: folder).appending(path: "\(what)-\(name).png")) }
            }
            #expect(count == 0, "\(what), \(size), \(count) points")
        }
        try same("At first")
        for (x, y) in [(37.3, 0), (-12, 55.5), (0, -80), (-300, -201), (900, 0)] as [(CGFloat, CGFloat)] {
            board.viewport.center.x += x
            board.viewport.center.y += y
            try same("Moved by \(x), \(y)")
        }
        board.viewport = BoardViewport(center: CGPoint(x: 700, y: 500), zoom: 1)
        let id = try #require(board.plan.nearest(to: CGPoint(x: 700, y: 500)))
        desk.drag(desk.middle(id), by: CGVector(dx: 90, dy: 44), releases: false)
        try same("In the hand")
        board.release()
        try same("Let go")
        board.picked = Set(board.plan.threads(at: id))
        try same("Threads picked")
        board.selectAll(nil)
        try same("All picked")
        board.pinch(by: -0.2, at: CGPoint(x: 100, y: 100), .begins)
        board.pinch(by: 0, at: CGPoint(x: 100, y: 100), .ends)
        try same("Zoomed")
        // Many at once are put together from pictures of their own, first ahead of time and then without any.
        for isAhead in [true, false] {
            let start = desk.middle(id)
            if isAhead { draw(board) } else { board.canvas.renew() }
            desk.drag(start, by: CGVector(dx: 60, dy: -33), releases: false)
            board.viewport.center.x += 25
            try same("Many in the hand, ahead \(isAhead)")
            board.release()
            try same("Many let go, ahead \(isAhead)")
        }
        board.selectAll(nil)
        board.picked.remove(id)
        let other = try #require(board.plan.ids.first { board.picked.contains($0) && board.plan.frame(of: $0).map(board.camera.visible.contains) == true })
        desk.drag(desk.middle(other), by: CGVector(dx: -40, dy: 21), releases: false)
        try same("All but one in the hand")
        board.release()
        try same("All but one let go")
    }

    @Test("With words on every thread, what is drawn again in places is the same as all of it drawn anew", arguments: [1, 0.7, 0.5, 0.25] as [CGFloat])
    func wordyIsTrue(_ zoom: CGFloat) throws {
        let contents = PracticeBoard.large(things: 80, threads: 120, .own, wordsOnEvery: 1), desk = Desk(contents, size: CGSize(width: 700, height: 500)), board = desk.board
        board.viewport = BoardViewport(center: CGPoint(x: 900, y: 600), zoom: zoom)
        func same(_ what: String) throws {
            while !board.canvas.isFinished { draw(board) }
            let map = try picture(of: board)
            board.canvas.renew()
            #expect(try differences(map, picture(of: board)) == 0, "\(what)")
        }
        draw(board)
        let id = try #require(board.plan.nearest(to: CGPoint(x: 900, y: 600))), start = desk.middle(id)
        board.press(start)
        for step in 1...12 {
            board.drag(to: CGPoint(x: start.x + CGFloat(step) * 11, y: start.y + CGFloat(step % 5) * 9), at: Double(step) / 60)
            // Not started anew every time, so that what one step leaves behind is seen in the next.
            if step % 4 == 0 { try same("Step \(step)") } else { draw(board) }
        }
        board.release()
        try same("Let go")
        board.picked = Set(board.plan.threads(at: id))
        draw(board)
        try same("Threads picked")
        var without = board.contents
        without.things.removeAll { $0.id != id && board.plan.frame(of: $0.id)!.insetBy(dx: -200, dy: -120).contains(board.plan.frame(of: id)!.origin) }
        without.threads.removeAll { thread in [thread.from.thing, thread.to.thing].contains { end in end.map { end in !without.things.contains { $0.id == end } } ?? false } }
        board.show(without)
        draw(board)
        try same("Things gone")
        board.show(contents)
        draw(board)
        try same("Back again")
    }

    @Test("While threads curl up and straighten, nothing of the moment before is left behind")
    func curlingIsTrue() throws {
        let contents = PracticeBoard.large(things: 80, threads: 120, .own, wordsOnEvery: 1), desk = Desk(contents, size: CGSize(width: 700, height: 500)), board = desk.board
        board.viewport = BoardViewport(center: CGPoint(x: 900, y: 600), zoom: 1)
        draw(board)
        board.movesInTests = true
        let start = desk.middle(try #require(board.plan.nearest(to: CGPoint(x: 900, y: 600))))
        board.press(start)
        var most = 0
        for step in 1...24 {
            if step <= 12 { board.drag(to: CGPoint(x: start.x + CGFloat(step) * 11, y: start.y + CGFloat(step % 5) * 9), at: Double(step) / 60) }
            board.advance(by: 1.0 / 60)
            most = max(most, board.plan.curls.count)
            draw(board)
            guard step % 6 == 0 else { continue }
            let map = try picture(of: board)
            board.canvas.renew()
            #expect(try differences(map, picture(of: board)) == 0, "Step \(step)")
        }
        #expect(most > 0)
        board.movesInTests = false
        board.release()
    }

    @Test("With larger text everything at actual size is larger, and what was seen at actual size still is")
    func textSize() {
        let desk = Desk(), board = desk.board, middle = board.camera.viewport.center
        board.viewport = BoardViewport(center: middle, zoom: 1)
        board.textSize = 1.5
        #expect(board.camera.viewport == BoardViewport(center: middle, zoom: 1.5))
        board.zoomOut(nil)
        #expect(abs(board.camera.zoom - 1.2) < 0.001)
        board.zoomToActualSize(nil)
        #expect(board.camera.zoom == 1.5)
        // Smaller than this on the screen, words are only a name. Larger text comes to that sooner.
        #expect(Detail(zoom: 0.8, shown: CGSize(width: 147, height: 61), textSize: 1.5) == .name)
        #expect(Detail(zoom: 0.8, shown: CGSize(width: 147, height: 61)) == .full)
        board.textSize = 0
        #expect(board.textSize == 0.75)
        board.textSize = .nan
        #expect(board.textSize == 1)
        // Where the author looked is where they look again, whatever comes first.
        let other = BoardView(frame: CGRect(x: 0, y: 0, width: 600, height: 400))
        other.viewport = BoardViewport(center: middle, zoom: 1.5)
        other.textSize = 1.5
        other.layoutSubtreeIfNeeded()
        other.show(Desk.four)
        #expect(other.camera.zoom == 1.5)
    }

    @Test("A card shows what there is room for, and nothing is cut in half")
    func roomOnCards() {
        func lines(_ name: String, _ detail: String, _ height: CGFloat) -> CardLines {
            CardLines(BoardCard(name, detail: detail, kind: "Place", icon: "mappin", color: .gray), in: CGSize(width: BoardCard.size.width, height: height))
        }
        let long = "The lighthouse keeper's cottage at Stane"
        #expect(lines("Stane", "Six scenes", BoardCard.size.height).below == "Six scenes")
        #expect(lines(long, "Six scenes", BoardCard.size.height).name == 35, "Two lines")
        var plain = BoardCard(long, detail: "Six scenes", kind: "Person", showsKind: false, icon: "person", color: .gray)
        #expect([CardLines(plain, in: BoardCard.sizeWithoutKind)].allSatisfy { $0.name == 35 && $0.below == "Six scenes" && !$0.showsKind }, "The name comes first, over two lines")
        plain.name = "Stane"
        #expect(CardLines(plain, in: BoardCard.sizeWithoutKind).top == 12 && CardLines(plain, in: BoardCard.size).showsKind == false)
        #expect(BoardThing("one", frame: .zero, .card(plain)).spokenName == "Stane, Person, Six scenes")
        #expect(lines("Stane", "Six scenes", 44).showsKind && lines("Stane", "Six scenes", 44).below == nil)
        #expect(!lines(long, "Six scenes", 24).showsKind)
        for height in stride(from: 24.0, through: 140, by: 1) {
            for name in ["Stane", long] {
                for detail in ["", "Six scenes"] {
                    let lines = lines(name, detail, height), used = (lines.showsKind ? 16 : 0) + lines.name + (lines.below == nil ? 0 : 16)
                    #expect(lines.top >= 3 && lines.top * 2 + used <= height + 0.01, "\(name), \(height)")
                }
            }
        }
    }

    @Test("While the zoom changes nothing is drawn anew, what is outside comes from the small picture, and then all is sharp")
    func zooming() throws {
        let contents = PracticeBoard.large(things: 80, threads: 120, .own), desk = Desk(contents, size: CGSize(width: 700, height: 500), moves: true), board = desk.board
        board.viewport = BoardViewport(center: CGPoint(x: 700, y: 500), zoom: 1)
        draw(board)
        let place = CGPoint(x: 350, y: 250), sharp = try picture(of: board)
        board.pinch(by: -0.00001, at: place, .begins)
        // Hardly any different, so what is shown is what was there.
        let begun = try differences(sharp, picture(of: board))
        #expect(begun == 0, "\(begun)")
        board.pinch(by: -0.5, at: place, .goesOn)
        #expect(board.isZooming && !board.canvas.isFading)
        let small = try picture(of: board)
        #expect(try coloured(small, CGRect(x: 0, y: 0, width: 700, height: 100)) > 1_000, "The edge isn't empty")
        board.pinch(by: 0, at: place, .ends)
        draw(board)
        // The sharp one is there, and nothing of it is seen yet: the change begins from what was shown.
        #expect(board.canvas.isFading)
        let first = try differences(small, picture(of: board))
        #expect(first == 0, "\(first)")
        for _ in 1...40 { board.advance(by: 1.0 / 60) }
        #expect(!board.canvas.isFading)
        let last = try picture(of: board)
        board.canvas.renew()
        #expect(try differences(last, picture(of: board)) == 0)
    }

    /// Until nothing is left to do.
    private func draw(_ board: BoardView) { repeat { _ = try? picture(of: board) } while !board.canvas.isFinished }

    /// One frame, as it is.
    private func picture(of board: BoardView) throws -> NSBitmapImageRep {
        let map = try #require(board.canvas.bitmapImageRepForCachingDisplay(in: board.canvas.bounds))
        board.canvas.cacheDisplay(in: board.canvas.bounds, to: map)
        return map
    }

    /// How many points of a part have a colour, and not only the ground.
    private func coloured(_ map: NSBitmapImageRep, _ part: CGRect) throws -> Int {
        let bytes = try #require(map.bitmapData), scale = map.pixelsWide / 700
        var count = 0
        for y in Int(part.minY) * scale..<Int(part.maxY) * scale {
            for x in Int(part.minX) * scale..<Int(part.maxX) * scale {
                let place = y * map.bytesPerRow + x * map.samplesPerPixel, values = (0..<3).map { Int(bytes[place + $0]) }
                if values.max()! - values.min()! > 20 { count += 1 }
            }
        }
        return count
    }

    @Test("Someone who has died is crossed out in red, and nobody else is")
    func crossed() throws {
        func reds(_ ended: String?) throws -> Int {
            let card = BoardCard("Tobin Quill", kind: "Person", icon: "person", color: Pastel.lavender.choice.chosen, ended: ended)
            let desk = Desk(BoardContents(things: [BoardThing("one", frame: CGRect(origin: .zero, size: BoardCard.size), .card(card))]), size: CGSize(width: 400, height: 200))
            let map = try picture(desk.board), bytes = try #require(map.bitmapData)
            return stride(from: 0, to: map.bytesPerRow * map.pixelsHigh, by: 4).count { Int(bytes[$0]) - Int(bytes[$0 + 1]) > 60 }
        }
        #expect(try reds("Died in chapter 14") > 500)
        #expect(try reds(nil) == 0)
    }

    @Test("The whole look, light, dark and in the hand")
    func forTheAuthor() throws {
        var look = BoardLook()
        look.accent = PageColor.line
        func family(_ look: BoardLook) -> Desk {
            let desk = Desk(Self.pinned, size: CGSize(width: 1100, height: 720))
            desk.board.look = look
            desk.owner.ties = true
            return desk
        }
        for (name, appearance) in [("1-light", NSAppearance.Name.aqua), ("2-dark", .darkAqua)] {
            let desk = family(look)
            desk.board.picked = ["perrin"]
            _ = try picture(desk.board, appearance, name)
        }
        // Threads that pass cards they aren't tied to.
        let passing = Desk(Self.passing, size: CGSize(width: 900, height: 420))
        passing.board.look = look
        _ = try picture(passing.board, .aqua, "6-passing")
        // Large text, and a name that takes two lines.
        var contents = Self.pinned
        let place = contents.things.firstIndex { $0.id == "harbour" }!
        contents.things[place].face = .card(BoardCard(
            "The old harbour below Stane lighthouse", detail: "Six scenes", kind: "Place", icon: "mappin.and.ellipse", color: PracticeBoard.Colors.own.place
        ))
        let larger = Desk(contents, size: CGSize(width: 1100, height: 720))
        larger.board.look = look
        larger.board.viewport = BoardViewport(center: CGPoint(x: 480, y: 270), zoom: 1)
        larger.board.textSize = 1.5
        _ = try picture(larger.board, .aqua, "5-large-text")
        // A card in the hand, falling into line with two others.
        let desk = family(look), start = desk.middle("harbour"), goal = desk.board.camera.toView(CGPoint(x: 92 + 3, y: 480))
        desk.board.press(start)
        for step in 1...20 {
            let part = CGFloat(step) / 20
            desk.board.drag(to: CGPoint(x: start.x + (goal.x - start.x) * part, y: start.y + (goal.y - start.y) * part), at: Double(step))
        }
        #expect(!desk.board.guides.isEmpty)
        _ = try picture(desk.board, .aqua, "3-lining-up")
        desk.board.letGo()

        let large = Desk(PracticeBoard.large(things: 1_000, threads: 1_500, .own), size: CGSize(width: 1440, height: 900))
        large.board.look = look
        large.board.zoomToFit(nil)
        _ = try picture(large.board, .aqua, "4-everything")
    }

    static var passing: BoardContents {
        let colors = PracticeBoard.Colors.own
        func card(_ id: BoardID, _ name: String, _ kind: String, _ icon: String, _ color: NSColor, _ x: CGFloat, _ y: CGFloat) -> BoardThing {
            BoardThing(id, frame: CGRect(origin: CGPoint(x: x, y: y), size: BoardCard.size), .card(BoardCard(name, detail: "Six scenes", kind: kind, icon: icon, color: color)))
        }
        return BoardContents(things: [
            card("maren", "Maren Hallow", "Person", "person", colors.person, 0, 0), card("lamp", "Who left the lamp lit?", "Open question", "questionmark", colors.question, 280, 30),
            card("harbour", "Stane Harbour", "Place", "mappin.and.ellipse", colors.place, 560, 20), card("perrin", "Perrin Quill", "Person", "person", colors.person, 330, 230),
        ], threads: [
            BoardThread("past", from: .thing("maren"), to: .thing("harbour")), BoardThread("tied", from: .thing("lamp"), to: .thing("perrin")),
            BoardThread("also", from: .thing("maren"), to: .thing("perrin")),
        ])
    }

    /// A few of everything a board can show. Invented.
    static var pinned: BoardContents {
        let colors = PracticeBoard.Colors.own, size = BoardCard.size
        func at(_ x: CGFloat, _ y: CGFloat) -> CGRect { CGRect(origin: CGPoint(x: x, y: y), size: size) }
        func person(_ name: String, _ detail: String, ended: String? = nil, open: Bool = false) -> BoardThing.Face {
            .card(BoardCard(name, detail: detail, kind: "Person", icon: "person", color: colors.person, ended: ended, isOpenPlace: open))
        }
        let sketch = BoardDrawing("Sketch of the lighthouse", icon: "photo", color: colors.note, version: 1) { rect in
            NSGradient(starting: NSColor(rgb: 0xF6D9C2), ending: NSColor(rgb: 0x8FB4CF))?.draw(in: rect, angle: 90)
            NSColor(rgb: 0x33465A).setFill()
            CGRect(x: 0, y: rect.height * 0.8, width: rect.width, height: rect.height * 0.2).fill()
            NSColor(rgb: 0xFBF7F0).setFill()
            CGRect(x: rect.midX - 11, y: rect.height * 0.3, width: 22, height: rect.height * 0.52).fill()
            NSColor(rgb: 0xC98A4B).setFill()
            NSBezierPath(ovalIn: CGRect(x: rect.midX - 14, y: rect.height * 0.2, width: 28, height: 22)).fill()
        }
        return BoardContents(things: [
            BoardThing("father", frame: at(0, 0), person("Father", "Not named yet", open: true)),
            BoardThing("maren", frame: at(260, 0), person("Maren Hallow", "Keeps the light")),
            BoardThing("tobin", frame: at(0, 170), person("Tobin Hallow", "", ended: "Died in chapter 14")),
            BoardThing("isolde", frame: at(260, 170), person("Isolde Hallow", "Writes letters to nobody")),
            BoardThing("perrin", frame: at(590, 150), person("Perrin Quill", "Arrives with the storm")),
            BoardThing("harbour", frame: at(560, 340), .card(BoardCard("Stane Harbour", detail: "Six scenes", kind: "Place", icon: "mappin.and.ellipse", color: colors.place))),
            BoardThing("lamp", frame: at(210, 350), .card(BoardCard("Who left the lamp lit?", detail: "From chapter 3", kind: "Open question", icon: "questionmark", color: colors.question))),
            BoardThing("sketch", frame: CGRect(x: 610, y: -60, width: 190, height: 150), .drawing(sketch)),
        ], threads: [
            BoardThread("f-t", from: .thing("father", side: .bottom), to: .thing("tobin", side: .top), shape: .angled, style: .family),
            BoardThread("f-i", from: .thing("father", side: .bottom), to: .thing("isolde", side: .top), shape: .angled, style: .family),
            BoardThread("m-i", from: .thing("maren", side: .bottom), to: .thing("isolde", side: .top), shape: .angled, style: .family),
            BoardThread("i-p", from: .thing("isolde"), to: .thing("perrin"), shape: .straight, style: .tie, label: "in love"),
            BoardThread("m-s", from: .thing("maren"), to: .thing("sketch")),
            BoardThread("l-h", from: .thing("lamp"), to: .thing("harbour")),
            BoardThread("p-h", from: .thing("perrin"), to: .thing("harbour")),
            BoardThread("main", from: .loose(CGPoint(x: 0, y: 500)), to: .loose(CGPoint(x: 800, y: 500)), shape: .angled, style: .mainLine, label: "The storm"),
            BoardThread("side", from: .loose(CGPoint(x: 120, y: 540)), to: .loose(CGPoint(x: 620, y: 580)), shape: .angled, style: .sideLine(Pastel.sky.choice.mark(on: .white)), label: "The letters"),
        ])
    }
}
