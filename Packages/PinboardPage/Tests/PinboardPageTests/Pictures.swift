import AppKit
import BoardSurface
import InventedText
import ProjectModel
import Testing
@testable import PinboardPage
@testable import ProjectSession

/// Pictures of the pinboard for looking at, only when a folder for them is named. No window is needed.
@Suite("Pictures of the pinboard", .enabled(if: ProcessInfo.processInfo.environment["BOARD_PICTURES"] != nil)) @MainActor
struct Pictures {
    private func fill(_ table: Table) throws {
        let desk = table.desk
        func pin(_ incoming: Incoming?, _ x: CGFloat, _ y: CGFloat, _ owners: Subject...) throws -> PinID {
            let incoming = try #require(incoming)
            let id = try #require(try desk.pin([incoming], at: CGPoint(x: x, y: y), isDropped: true).first)
            for owner in owners { try desk.give([id], to: owner) }
            return id
        }
        _ = try pin(.picture(InventedText.drawing(width: 1200, height: 860), name: "The boat"), 135, 100, table.larkhouse)
        let clipping = try pin(.pin(.clipping("The keepers were paid in oil as often as in coin, and a careful one could sell a third of it before spring.", source: "A history of small lights")), 125, 330)
        let pdf = try pin(.pdf(ComingInTests.pdf(pages: 12), name: "Tide tables"), 660, 120)
        let note = try pin(.note("She writes the letters at night, and burns every second one."), 420, 280, table.ilse, table.larkhouse, table.scene)
        _ = try pin(.link(try #require(URL(string: "https://lights.example/lens")), title: "How a lens is cleaned"), 430, 440)
        let smell = try pin(.note("It smells of paraffin and wet wool."), 740, 330)
        let ilse = try #require(try desk.show(table.ilse, at: PinPlace(x: 330, y: 30)))
        _ = try desk.show(table.scene, at: PinPlace(x: 330, y: 130))
        try table.session.tiePins(clipping, note)
        if let thread = try table.session.tiePins(note, smell) { try table.session.labelThread(thread, "the same night") }
        try table.session.tiePins(ilse, pdf)
    }

    private func settle(_ table: Table) async throws {
        for _ in 0..<200 where table.pins.contains(where: { pin in if pin.shows.asset != nil, case .waiting = table.page.pictures.shown(pin.shows) { true } else { false } }) {
            try await Task.sleep(for: .milliseconds(20))
        }
        table.page.refresh()
    }

    private func write(_ view: NSView, _ name: String) throws {
        view.layoutSubtreeIfNeeded()
        // The board draws a few cards at a time.
        var map: NSBitmapImageRep?
        for _ in 0..<12 {
            map = view.bitmapImageRepForCachingDisplay(in: view.bounds)
            view.effectiveAppearance.performAsCurrentDrawingAppearance { if let map { view.cacheDisplay(in: view.bounds, to: map) } }
        }
        // Lists and cards have no ground of their own. In the app they stand on that of a panel.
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
        try map?.representation(using: .png, properties: [:])?.write(to: URL(filePath: folder).appending(path: "app-pinboard-\(name).png"))
    }

    @Test(arguments: [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)])
    func pictures(_ name: String, _ appearance: NSAppearance.Name) async throws {
        let table = try Table(appearance: appearance)
        try write(table.page.view, "empty-\(name)")
        try fill(table)
        try await settle(table)
        table.board.zoomToFit(nil)
        table.board.picked = []
        try write(table.page.view, "full-\(name)")

        table.page.beginNote(at: CGPoint(x: 680, y: 450))
        let paper = try table.paper()
        paper.insertText("Who buys the oil? Somebody in the harbour knows", replacementRange: paper.selectedRange())
        try write(table.page.view, "writing-\(name)")
        table.page.endWriting()

        let narrow = try Table(size: CGSize(width: 380, height: 560), appearance: appearance)
        try write(narrow.page.view, "narrow-empty-\(name)")
        try fill(narrow)
        try await settle(narrow)
        narrow.board.zoomToFit(nil)
        narrow.board.picked = []
        try write(narrow.page.view, "narrow-\(name)")

        // A thread with no room for its words: a gap that is too small for them, one that is too small for a loop, and from far away.
        for (kind, gap) in [("close", 34.0), ("narrow", 5), ("room", 150)] {
            let near = try Table(size: CGSize(width: 640, height: 360), appearance: appearance), width = Double(BoardCard.size.width)
            let one = try #require(try near.desk.show(near.ilse, at: PinPlace(x: 0, y: 40))), other = try #require(try near.desk.show(near.larkhouse, at: PinPlace(x: width + gap, y: 52)))
            let boat = try #require(Incoming.picture(InventedText.drawing(width: 1200, height: 860), name: "The boat"))
            let photo = try #require(try near.desk.pin([boat], at: CGPoint(x: width, y: 270), isDropped: true).first)
            if let thread = try near.session.tiePins(one, other) { try near.session.labelThread(thread, "where she grew up") }
            if let thread = try near.session.tiePins(one, photo) { try near.session.labelThread(thread, "the last summer") }
            try await settle(near)
            near.board.viewport = BoardViewport(center: CGPoint(x: width + gap / 2, y: 190), zoom: 0.9)
            near.board.picked = kind == "room" ? [near.page.name(photo)] : []
            try write(near.page.view, "loop-\(kind)-\(name)")
        }
        table.board.zoomToFit(nil)
        table.board.viewport = BoardViewport(center: table.board.viewport.center, zoom: 0.4)
        try write(table.page.view, "far-\(name)")

        // The part of a card that is for the author: nothing yet, some, a long one and many, and while they write.
        for (kind, notes) in [
            ("empty", []), ("some", ["She writes the letters at night, and burns every second one.", "Salt"]),
            ("long", [String(repeating: "He worked on the boats before the war, and never says with whom. ", count: 9)]), ("many", (1...10).map { "Note \($0), about the lamp and who was with her." }),
        ] {
            let table = try Table(appearance: appearance), side = NSView(frame: CGRect(x: 0, y: 0, width: 280, height: kind == "many" ? 480 : 320)), own = OwnPinsView(table.desk, heading: "In your head", margin: 20)
            for note in notes { try table.desk.addNote(note, belongingTo: table.larkhouse) }
            if kind == "some" { try table.desk.pin([#require(.picture(InventedText.drawing(width: 60, height: 40), name: "The boat"))], belongingTo: table.larkhouse) }
            (own.most, own.lines) = (.greatestFiniteMagnitude, 8)
            side.appearance = NSAppearance(named: appearance)
            side.wantsLayer = true
            side.addSubview(own)
            NSLayoutConstraint.activate([own.leadingAnchor.constraint(equalTo: side.leadingAnchor), own.trailingAnchor.constraint(equalTo: side.trailingAnchor), own.topAnchor.constraint(equalTo: side.topAnchor)])
            own.show(table.larkhouse, named: "Larkhouse")
            try write(side, "card-\(kind)-\(name)")
            guard kind == "empty" || kind == "some" else { continue }
            own.writeNew()
            try write(side, "card-\(kind)-begun-\(name)")
            own.page?.insertText("The lamp was lit every night but one, and nobody in the village will say which night that was.", replacementRange: NSRange(location: 0, length: 0))
            try write(side, "card-\(kind)-written-\(name)")
        }

        let owners = OwnerPage(table.choices, chosen: [table.ilse]) { _ in }
        owners.loadView()
        owners.view.appearance = NSAppearance(named: appearance)
        owners.view.frame.size = owners.view.fittingSize
        try write(owners.view, "belongs-\(name)")
    }
}
