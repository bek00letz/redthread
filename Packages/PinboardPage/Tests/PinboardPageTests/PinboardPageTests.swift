import AppKit
import BoardSurface
import InventedText
import ProjectModel
import Testing
@testable import PinboardPage
@testable import ProjectSession

@Suite("The pinboard page") @MainActor
struct PinboardPageTests {
    let table: Table
    init() throws { table = try Table() }

    private var desk: PinboardDesk { table.desk }
    private func pin(_ incoming: Incoming, at place: CGPoint = .zero) throws -> PinID { try #require(try desk.pin([incoming], at: place, isDropped: true).first) }

    /// Also far from where the first pin lies. An empty board has nothing out there to look at, so the pins come first.
    @Test func theAuthorLooksWhereTheyLookedLast() throws {
        let table = try Table()
        for x in [0, 5000] { _ = try table.desk.pin([.pin(.note("Salt"))], at: CGPoint(x: x, y: x), isDropped: true) }
        table.board.viewport = BoardViewport(center: CGPoint(x: 4900, y: 4950), zoom: 1)
        let was = table.board.viewport
        table.page.disappear()
        let page = PinboardController(PinboardDesk(table.session, clipboard: "test.fragment"))
        page.view.frame = table.page.view.frame
        page.view.layoutSubtreeIfNeeded()
        page.appear()
        let now = page.board.viewport
        #expect(abs(now.center.x - was.center.x) < 1 && abs(now.center.y - was.center.y) < 1 && now.zoom == was.zoom, "\(now), not \(was)")
    }

    @Test("A double click begins a note, its first letter pins it, and what is written in one go is one undo")
    func writing() throws {
        table.page.board(table.board, asksForNewAt: CGPoint(x: 200, y: 100))
        #expect(table.pins.isEmpty && table.board.contents.things.count == 1 && table.undos.isEmpty)
        let paper = try table.paper(), shown = table.board.contents.things[0].id
        for letter in ["O", "i", "l"] { paper.insertText(letter, replacementRange: paper.selectedRange()) }
        #expect(table.pins.map(\.shows) == [.note("Oil")] && table.undos == ["Note"])
        // Still the same thing on the board, so it doesn't blink.
        #expect(table.board.contents.things.map(\.id) == [shown] && table.page.writing != nil)
        table.page.endWriting()
        #expect(table.pins.count == 1 && table.page.writing == nil && table.board.contents.things.map(\.id) == [shown])
        table.session.undo()
        #expect(table.pins.isEmpty && table.board.contents.things.isEmpty)
    }

    @Test("A note without words goes away, and one that Undo takes away is no longer written in")
    func empty() throws {
        table.page.beginNote(at: .zero)
        table.page.endWriting()
        #expect(table.pins.isEmpty && table.undos.isEmpty && table.board.contents.things.isEmpty)
        table.page.beginNote(at: .zero)
        let paper = try table.paper()
        paper.insertText("A", replacementRange: paper.selectedRange())
        table.session.undo()
        #expect(table.page.writing == nil && table.pins.isEmpty)
        let note = try pin(.note("Gone soon"))
        table.page.edit(try #require(table.pins.first))
        try table.paper().selectAll(nil)
        try table.paper().insertText("", replacementRange: NSRange(location: 0, length: 9))
        #expect(table.pins.map(\.id) == [note])
        table.page.endWriting()
        #expect(table.pins.isEmpty)
    }

    @Test("VoiceOver finds everything that is pinned, by its name, from the page down")
    func spoken() throws {
        /// Everything it comes by on its way, as the names it says.
        func said(_ element: Any) -> [String] {
            guard let element = element as? any NSAccessibilityProtocol else { return [] }
            let own = element.isAccessibilityElement() ? [element.accessibilityLabel(), element.accessibilityValue() as? String].compactMap(\.self).filter { !$0.isEmpty } : []
            return own + (element.accessibilityChildren() ?? []).flatMap(said)
        }
        #expect(said(table.page.view).contains("Nothing pinned yet"))
        _ = try pin(.note("Who buys the oil?"))
        _ = try desk.show(table.ilse)
        let all = said(table.page.view)
        #expect(all.first == "Pinboard" && table.board.accessibilityRole() == .layoutArea)
        #expect(all.contains("Note, Who buys the oil?") && all.contains { $0.hasPrefix("Ilse Brandt") } && !all.contains("Nothing pinned yet"), "\(all)")
    }

    @Test("Given to somebody's card on the board, it belongs to them, and lies where it lay")
    func giving() throws {
        let note = try pin(.note("Counts boats")), card = try #require(try desk.show(table.ilse)), before = try #require(table.pins.first).at
        let things = Set([table.page.name(note)]), someone = table.page.name(card)
        #expect(table.page.board(table.board, mayGive: things, to: someone))
        #expect(!table.page.board(table.board, mayGive: [someone], to: table.page.name(note)) && !table.page.board(table.board, mayGive: [someone], to: someone))
        table.page.board(table.board, didGive: things, to: someone)
        let pin = try #require(table.pins.first)
        #expect(table.session.project.belongings.owners(of: pin) == [table.ilse] && pin.at == before)
        #expect(table.undos.last == "Belongs to")
        // Once is enough.
        #expect(!table.page.board(table.board, mayGive: things, to: someone))
        #expect(try table.thing(note).spokenName == "Note, Counts boats, belongs to Ilse Brandt")
    }

    @Test("Somebody is on the board once, with the name and kind they have now, and as a plain card when they are gone")
    func cards() throws {
        let card = try #require(try desk.show(table.ilse)), place = PinPlace(x: 500, y: 40)
        #expect(try desk.show(table.ilse) == card && table.pins.count == 1)
        #expect(try desk.show(table.ilse, at: place) == card && table.pins[0].at == place)
        guard case .card(let shown) = try table.thing(card).face else { return #expect(Bool(false)) }
        #expect(shown.name == "Ilse Brandt" && shown.kind == "Person" && shown.icon == "person" && shown.shortName == "Ilse")
        try table.session.change("Rename") { project, _ in
            try project.updateItem(ItemID(table.ilse.uuid)) { $0.name = "Ilse Holm" }
            return nil
        }
        #expect(try table.thing(card).spokenName == "Ilse Holm, Person")
        let last = try #require(table.session.project.outline.all.last), chapter3 = try #require(try desk.show(.section(last)))
        #expect(try table.thing(chapter3).spokenName == "A coat on the hook, Chapter 3")
        try table.session.change("Delete") { project, _ in
            _ = try project.deleteSection(last)
            return nil
        }
        #expect(try table.thing(chapter3).spokenName == "Card, A coat on the hook")
        let scene = try #require(try desk.show(table.scene))
        guard case .card(let chapter) = try table.thing(scene).face else { return #expect(Bool(false)) }
        #expect(chapter.kind == "Scene" && !chapter.name.isEmpty && !chapter.detail.isEmpty)
    }

    @Test("Somebody the reading found becomes part of the book in the same undo as the pin")
    func confirming() throws {
        let someone = Subject(form: .item, uuid: UUID())
        table.found = (someone, "Greta Holm")
        let pin = try #require(try desk.pin([.note("Afraid of birds")], belongingTo: someone).first)
        #expect(table.session.project.belongings.pins(of: someone).map(\.id) == [pin])
        #expect(table.undos == ["Pin"])
        table.session.undo()
        #expect(table.pins.isEmpty && table.session.project.item(ItemID(someone.uuid)) == nil)
    }

    @Test("Several at once are one undo, and don't lie on each other")
    func several() throws {
        let new = try desk.pin((1...5).map { .note("Note \($0)") }, at: CGPoint(x: 100, y: 100), isDropped: true)
        #expect(new.count == 5 && table.undos == ["Pin 5 things"])
        let frames = table.board.contents.things.map(\.frame)
        for (index, frame) in frames.enumerated() { #expect(!frames.dropFirst(index + 1).contains { $0.intersects(frame) }) }
        #expect(try desk.addNote(" \n ") == nil && table.pins.count == 5)
    }

    @Test("In somebody's head: the note the book keeps, then the notes from the board, then the rest")
    func inTheirHead() throws {
        let picture = try #require(Incoming.picture(InventedText.drawing(width: 60, height: 40), name: "The lamp"))
        try desk.pin([picture], belongingTo: table.ilse)
        let note = try #require(try desk.addNote("Counts boats", belongingTo: table.ilse))
        try table.session.write("Never sleeps", in: .item(ItemID(table.ilse.uuid)), at: nil)
        let view = OwnPinsView(desk, heading: "In your head", margin: 20)
        view.frame = CGRect(x: 0, y: 0, width: 280, height: 300)
        view.show(table.ilse)
        view.layoutSubtreeIfNeeded()
        #expect(view.rows.map(\.words) == ["Never sleeps", "Counts boats", "The lamp"] && !view.isHidden)
        // One note, wherever it is changed.
        let before = view.rows
        try table.session.write("Counts every boat", in: .pin(note), at: nil)
        try table.session.write("Never sleeps, nor sits", in: .item(ItemID(table.ilse.uuid)), at: nil)
        table.session.attention.turned()
        view.refresh()
        #expect(view.rows.map(\.words) == ["Never sleeps, nor sits", "Counts every boat", "The lamp"])
        #expect(view.rows.map { $0.accessibilityLabel() } == view.rows.map(\.words))
        #expect(view.rows.elementsEqual(before, by: ===))
        view.show(table.larkhouse)
        #expect(view.isHidden && view.rows.isEmpty)
    }

    @Test("A note that is being written stays while it has no words, and goes when it is closed")
    func emptied() throws {
        let id = ItemID(table.ilse.uuid)
        try table.session.write("Never sleeps", in: .item(id), at: nil)
        try table.session.write("", in: .item(id), at: nil)
        #expect(OwnPinsView.entries(of: table.ilse, in: table.session.project, writing: id.uuid) == [.own(id, "")])
        #expect(OwnPinsView.entries(of: table.ilse, in: table.session.project).isEmpty)
    }

    private func card(_ subject: Subject, named name: String) -> OwnPinsView {
        let view = OwnPinsView(desk, heading: "In your head", margin: 20)
        (view.most, view.lines) = (.greatestFiniteMagnitude, 8)
        view.frame = CGRect(x: 0, y: 0, width: 280, height: 600)
        view.show(subject, named: name)
        view.layoutSubtreeIfNeeded()
        return view
    }

    @Test("On a card another note can always be written, in its place, and it is one of the pinboard's")
    func written() throws {
        let view = card(table.ilse, named: "Ilse Brandt")
        #expect(!view.isHidden && view.rows.isEmpty && view.line.superview != nil && view.line.words == "Write what you know about Ilse Brandt…")
        view.line.performClick(nil)
        view.layoutSubtreeIfNeeded()
        let page = try #require(view.page)
        #expect(view.line.superview == nil && table.pins.isEmpty, "Without a letter there is no note")
        let low = try #require(page.enclosingScrollView).frame.height
        page.insertText("Counts boats", replacementRange: page.selectedRange())
        #expect(table.session.project.belongings.pins(of: table.ilse).map { table.session.words(of: .pin($0.id))?.string } == ["Counts boats"])
        page.insertText("\nand gulls\nand never the days", replacementRange: page.selectedRange())
        view.layoutSubtreeIfNeeded()
        let high = try #require(page.enclosingScrollView).frame.height
        #expect(high > low, "It grows with the words")
        page.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        view.layoutSubtreeIfNeeded()
        #expect(view.page == nil && view.rows.map(\.words) == ["Counts boats\nand gulls\nand never the days"] && view.line.superview != nil)
        #expect(abs(view.rows[0].frame.height - high) <= 1, "Nothing moves when the author is done")
        // The next one is another.
        view.writeNew()
        try #require(view.page).insertText("Afraid of gulls", replacementRange: NSRange(location: 0, length: 0))
        view.show(table.larkhouse, named: "Larkhouse")
        #expect(view.page == nil && view.rows.isEmpty && table.session.project.belongings.pins(of: table.ilse).count == 2)
    }

    @Test("A note that stays empty, or is emptied, leaves nothing behind")
    func leftEmpty() throws {
        let view = card(table.ilse, named: "Ilse Brandt")
        view.writeNew()
        try #require(view.page).doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        #expect(table.pins.isEmpty && view.rows.isEmpty && view.page == nil)
        view.writeNew()
        let page = try #require(view.page)
        page.insertText("No", replacementRange: NSRange(location: 0, length: 0))
        page.insertText("", replacementRange: NSRange(location: 0, length: 2))
        page.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        #expect(table.pins.isEmpty && view.rows.isEmpty)
    }

    @Test("Somebody only the reading found is in the book with the first letter about them, and out again with one undo")
    func foundByReading() throws {
        var ids = IdentityMaker(InventedText.Dice(7))
        let tobin = Subject.item(ids.make())
        table.found = (tobin, "Tobin")
        let view = card(tobin, named: "Tobin")
        view.writeNew()
        try #require(view.page).insertText("Salt in his hair", replacementRange: NSRange(location: 0, length: 0))
        #expect(table.session.project.item(ItemID(tobin.uuid)) != nil && table.session.project.belongings.pins(of: tobin).count == 1)
        table.session.undo()
        #expect(table.session.project.item(ItemID(tobin.uuid)) == nil && table.pins.isEmpty)
    }

    @Test("A note that is there already is written in its place, also the one the book keeps")
    func changed() throws {
        try table.session.write("Never sleeps", in: .item(ItemID(table.ilse.uuid)), at: nil)
        try desk.addNote("Counts boats", belongingTo: table.ilse)
        let view = card(table.ilse, named: "Ilse Brandt")
        for (index, old) in ["Never sleeps", "Counts boats"].enumerated() {
            let place = view.rows[index].frame
            view.rows[index].performClick(nil)
            view.layoutSubtreeIfNeeded()
            let page = try #require(view.page), scroll = try #require(page.enclosingScrollView)
            #expect(page.string == old && view.rows.count == 1 && view.line.superview != nil)
            #expect(scroll.convert(scroll.bounds, to: view.line.superview).integral == place.integral)
            page.insertText(" at all", replacementRange: NSRange(location: old.count, length: 0))
            page.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
            view.layoutSubtreeIfNeeded()
        }
        #expect(view.rows.map(\.words) == ["Never sleeps at all", "Counts boats at all"] && table.pins.count == 1)
    }

    @Test("A note is seen whole, or ends with “…”", arguments: [
        ("Salt", false), ("Salt\n", false), ("\n\n Salt", false), ("Salt\n\n\n\n\nHe worked on the boats before the war.", false),
        ("One\nTwo\nThree\nFour\nFive", true), ("One\nTwo\nThree\nFour", false),
        (String(repeating: "He worked on the boats before the war. ", count: 12), true), (String(repeating: "salt", count: 90), true),
    ])
    func cut(words: String, isCut: Bool) {
        let row = PinRow(.note(PinID(UUID()), words)), height = row.height(for: 240, lines: 4)
        #expect(row.seen.hasSuffix("…") == isCut)
        #expect(height <= 4 * 20 + 16 && height >= PinRow.least)
        if !isCut { #expect(row.seen.split(whereSeparator: \.isWhitespace) == words.split(whereSeparator: \.isWhitespace)) }
    }

    @Test("A card in the panel takes pins from the board only while the pointer is on it")
    func panel() throws {
        let note = try pin(.note("Tar and old rope")), panel = TakingView(desk)
        panel.frame = CGRect(x: 0, y: 0, width: 200, height: 300)
        panel.subject = { [table] in table.larkhouse }
        #expect(!panel.holds([note], at: nil) && !panel.holds([note], at: CGPoint(x: 400, y: 20)))
        #expect(panel.holds([note], at: CGPoint(x: 100, y: 100)) && panel.isAnswering)
        panel.take([note])
        #expect(!panel.isAnswering && table.session.project.belongings.pins(of: table.larkhouse).map(\.id) == [note])
        #expect(!panel.holds([note], at: CGPoint(x: 100, y: 100)), "It belongs there already")
    }

    @Test("Threads: one between two, taken off with Delete, and the board forgets nothing on the way")
    func threads() throws {
        let one = try pin(.note("One")), two = try pin(.note("Two"), at: CGPoint(x: 400, y: 0)), (from, to) = (table.page.name(one), table.page.name(two))
        #expect(table.page.board(table.board, mayTie: from, to: to))
        table.page.board(table.board, didTie: from, to: to)
        #expect(!table.page.board(table.board, mayTie: to, to: from) && table.session.project.belongings.owners(of: table.pins[0]).isEmpty)
        let thread = try #require(table.session.project.board?.threads.first)
        table.page.board(table.board, asksToRemove: [BoardID(thread.id.uuid)])
        #expect(table.session.project.board?.threads.isEmpty == true && table.pins.count == 2)
        table.board.picked = [from]
        table.page.board(table.board, asksToRemove: [from])
        #expect(table.pins.map(\.id) == [two] && table.undos.last == "Remove pin")
    }

    @Test("Nothing is worked out while nobody looks, and the board opens where the author left it")
    func outOfSight() throws {
        let hidden = try Table(isShown: false)
        try hidden.desk.pin([.note("Unseen")], at: CGPoint(x: 900, y: 900), isDropped: true)
        #expect(hidden.board.contents.things.isEmpty && hidden.pins.count == 1)
        hidden.page.appear()
        hidden.board.viewport = BoardViewport(center: CGPoint(x: 880, y: 860), zoom: 1.5)
        hidden.page.disappear()
        #expect(hidden.session.memory.pinboard == PinboardPlace(x: 880, y: 860, zoom: 1.5) || hidden.session.memory.pinboard?.zoom == 1.5)
        hidden.page.appear()
        #expect(hidden.board.viewport.zoom == 1.5 && hidden.board.contents.things.count == 1)
    }

    @Test("Whoever comes back to the board finds nothing picked, and one Escape leads out again")
    func comingBack() throws {
        let table = try Table()
        var timesLeft = 0
        table.page.onLeave = { timesLeft += 1 }
        try table.desk.pin([.note("One")], at: .zero, isDropped: true)
        func escape() throws {
            table.board.keyDown(with: try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: "\u{1B}",
                charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53
            )))
        }
        table.page.reveal(table.pins[0].id)
        try escape()
        #expect(table.board.picked.isEmpty && timesLeft == 0, "One step at a time")
        // They leave with a shortcut while it is picked.
        table.page.reveal(table.pins[0].id)
        table.page.disappear()
        table.page.closed()
        table.page.appear()
        #expect(table.board.picked.isEmpty)
        try escape()
        #expect(timesLeft == 1 && table.pins.count == 1)
    }

    @Test("A photo is made larger by hand and keeps its shape, in one undo, and is read again sharper")
    func sizes() async throws {
        let photo = try pin(try #require(.picture(InventedText.drawing(width: 1200, height: 860), name: "The boat"))), note = try pin(.note("One"))
        try desk.give([photo], to: table.larkhouse)
        let before = try table.thing(photo), id = table.page.name(photo), sizing = try #require(before.sizing)
        #expect(sizing.foot == PinFace.Strip.height)
        #expect(try table.thing(note).sizing == nil)
        let undos = table.undos.count, shape = (before.frame.height - sizing.foot) / before.frame.width
        table.board.picked = [id]
        #expect(table.board.resizePicked(larger: true) && table.undos.count == undos + 1)
        let after = try table.thing(photo)
        #expect(after.frame.width > before.frame.width * 1.2 && abs((after.frame.height - sizing.foot) / after.frame.width - shape) < 0.001)
        #expect(abs(after.frame.midX - before.frame.midX) < 0.01 && abs(after.frame.midY - before.frame.midY) < 0.01)
        try table.session.undo()
        #expect(try table.thing(photo).frame == before.frame)
        // Larger than the first reading is sharp enough for. The one before stays until the next is there.
        let shows = try #require(table.pins.first { $0.id == photo }).shows, pictures = table.page.pictures, large = CGSize(width: 600, height: 430)
        func edge(_ size: CGSize) -> Int? { if case .picture(let image) = pictures.shown(shows, at: size) { image.cgImage(forProposedRect: nil, context: nil, hints: nil)?.width } else { nil } }
        for _ in 0..<200 where edge(.zero) == nil { try await Task.sleep(for: .milliseconds(20)) }
        #expect(edge(.zero) == 1000 && edge(large) == 1000)
        for _ in 0..<200 where edge(large) == 1000 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(edge(large) == 1200, "It has no more than that")
    }

    @Test("Each menu holds what can be done there, and nothing else")
    func menus() throws {
        func titles(_ picked: Set<BoardID>) -> [String] { table.page.board(table.board, menuFor: picked, at: .zero)?.items.filter { !$0.isSeparatorItem }.map(\.title) ?? [] }
        #expect(titles([]) == ["New note", "Paste", "Choose a file…", "Import from iPhone or iPad"])
        let note = try pin(.note("One")), card = try #require(try desk.show(table.ilse))
        #expect(titles([table.page.name(note)]) == ["Write", "Belongs to…", "Tie a thread", "Bring to front", "Take off the pinboard"])
        #expect(titles([table.page.name(card)]) == ["Open the card", "Tie a thread", "Take off the pinboard"])
        let photo = try pin(try #require(.picture(InventedText.drawing(width: 40, height: 30))))
        #expect(titles([table.page.name(photo)]) == ["Show large", "Belongs to…", "Name…", "Make larger", "Make smaller", "Tie a thread", "Take off the pinboard"])
        try table.session.undo()
        table.page.open(try #require(table.pins.last))
        #expect(table.opened == [table.ilse])
    }

    @Test("Belongs to: a few letters find the name, and choosing one that is ticked takes it back")
    func owners() throws {
        var answers: [Subject?] = []
        let page = OwnerPage(table.choices, chosen: [table.ilse]) { answers.append($0) }
        page.loadView()
        #expect(page.shown.map(\.id) == [table.scene, table.ilse, table.larkhouse] && page.table.selectedRow == 0)
        page.find("lark")
        #expect(page.shown.map(\.id) == [table.larkhouse])
        page.find("nobody")
        #expect(page.shown.isEmpty)
        page.find("ILSE")
        page.choose()
        page.choose()
        #expect(answers == [table.ilse])
    }

    @Test("Where it can be somebody new, what is typed is the last line, unless somebody has that name")
    func somebodyNew() throws {
        var answers: [Subject?] = [], added: [String] = []
        let page = OwnerPage(table.choices, add: { added.append($0) }) { answers.append($0) }
        page.loadView()
        #expect(page.new == nil && page.table.numberOfRows == 3)
        page.find("lark")
        #expect(page.shown.map(\.id) == [table.larkhouse] && page.new == "lark" && page.table.numberOfRows == 2 && page.table.selectedRow == 0)
        page.find(" larkhouse ")
        #expect(page.new == nil && page.table.numberOfRows == 1)
        page.find(" Nilla ")
        #expect(page.shown.isEmpty && page.table.numberOfRows == 1 && page.table.selectedRow == 0)
        page.choose()
        page.choose()
        #expect(added == ["Nilla"] && answers.isEmpty)
    }
}
