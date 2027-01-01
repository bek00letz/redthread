import Foundation
import InventedText
import ProjectModel
import Testing
@testable import ProjectSession

/// What a command does when several rows of the sidebar are selected.
@Suite("Several rows at once", .serialized) @MainActor
struct RowsTests {
    private let desk: Desk, session: ProjectSession, original: Project

    init() throws {
        desk = try Desk()
        session = try desk.open(try desk.save(try InventedText.novel(), as: "Book"))
        original = session.project
    }

    private func listed(_ project: Project) -> [ContentsItem] {
        func rows(_ items: [ContentsItem]) -> [ContentsItem] { items.flatMap { [$0] + rows($0.children) } }
        return rows(Contents(project).zones).filter { $0.id.section != nil }
    }

    private func row(_ title: String) throws -> ContentsItem.ID { try #require(listed(session.project).first { $0.title == title }).id }
    private func rows(_ ids: [ContentsItem.ID]) -> Rows { Rows(ids, in: session.project, Contents(session.project)) }
    private func rows(_ titles: String...) throws -> Rows { rows(try titles.map(row)) }

    private func words(_ project: Project) -> [String] {
        project.sections.values.flatMap(\.blocks).map(\.plainText).filter { !$0.isEmpty }.sorted()
    }

    /// Chapters and scenes as the book tells them, by what stays the same wherever they go.
    private func order(_ project: Project) -> [UUID] {
        project.outline.all.flatMap { id -> [UUID] in
            guard let section = project.sections[id] else { return [] }
            return (section.scenes.count == 1 && section.header.role == .loose ? [] : [id.uuid]) + section.scenes.map(\.id.uuid)
        }
    }

    private func lasting(_ id: ContentsItem.ID, in project: Project) -> UUID? {
        switch id {
        case .zone: nil
        case .section(let id): project.sections[id]?.looseScene?.id.uuid ?? id.uuid
        case .scene(let id, _): id.uuid
        }
    }

    // MARK: Which rows

    @Test("One of several selected stands for all of them, and any other row only for itself")
    func meant() throws {
        let one = try row("The crossing"), two = try row("High water"), three = try row("Cut: the auction")
        #expect(Rows.meant(pointedAt: one, selected: [one, two], orAt: three) == [one, two])
        #expect(Rows.meant(pointedAt: three, selected: [one, two], orAt: one) == [three])
        #expect(Rows.meant(pointedAt: nil, selected: [one, two], orAt: three) == [one, two])
        #expect(Rows.meant(pointedAt: nil, selected: [], orAt: three) == [three])
        #expect(Rows.meant(pointedAt: nil, selected: [], orAt: nil) == [])
    }

    @Test("Each counts once, in the order of the list, and only one row can be given a name")
    func once() throws {
        let part = try row("Low water"), chapter = try row("The crossing"), scene = try row("The lamp house, before")
        let all = rows([scene, chapter, part, chapter, .zone(.body)])
        #expect(all.all.map(\.id) == [part, chapter, scene])
        #expect(all.outermost.map(\.id) == [part] && all.moves?.ids == [part])
        #expect(all.leaving.map(\.id) == [part, chapter], "The chapter takes its scene along, and the part leaves its chapters")
        #expect(all.single == nil && all.sections?.count == 1)
        #expect(rows([chapter]).single?.id == chapter)
        #expect(try rows([scene]).sections == nil && rows([scene, row("High water")]).sections == nil)
        #expect(rows([]).moves == nil && !session.canChange(rows([])) && !session.canChange(rows([.zone(.body)])))
    }

    @Test("The menus and Undo say how many, and of what")
    func names() throws {
        #expect(try rows("The crossing").nameOfLeaving == "“The crossing”")
        #expect(try rows("The crossing", "A letter under the chair").nameOfLeaving == "2 chapters")
        #expect(try rows("Low water", "High water").nameOfLeaving == "2 parts")
        #expect(try rows("Low water", "The crossing").nameOfLeaving == "2 rows")
        #expect(try rows("Low water", "The crossing").moves?.name == "“Low water”")
        let scenes = listed(original).filter { if case .scene = $0.id { true } else { false } }.map(\.id)
        #expect(rows(Array(scenes.prefix(3))).nameOfLeaving == "3 scenes")
    }

    // MARK: Deleting

    @Test("Everything selected is deleted, nothing else is, and one undo brings it back")
    func deleting() throws {
        let all = listed(original)
        for seed in 0..<40 as Range<UInt64> {
            var dice = InventedText.Dice(seed)
            let chosen = Array(all.shuffled(using: &dice).prefix(2 + Int(seed % 5))), rows = rows(chosen.map(\.id))
            let away = Set(rows.all.compactMap { lasting($0.id, in: original) })
            let home = try #require(all.shuffled(using: &dice).first?.id.section)
            let after = try session.delete(rows, at: .init(section: home, range: 0..<0))
            #expect(session.undoName == "Delete \(rows.nameOfLeaving)")
            #expect(session.project.problems() == [])
            let left = Set(order(session.project))
            #expect(left.isDisjoint(with: away))
            let taken = rows.all.flatMap { item -> [UUID] in
                guard case .section(let id) = item.id else { return [] }
                return original.sections[id]?.scenes.map(\.id.uuid) ?? []
            }
            #expect(left == Set(order(original)).subtracting(away).subtracting(taken), "\(rows.all.map(\.title))")
            if let after { #expect(session.project.sections[after.section] != nil) }
            #expect(session.undo() && session.project == original)
        }
    }

    @Test("A part selected with one of its chapters goes with that one, and its other chapters stay")
    func partAndChapter() throws {
        let part = try #require(try row("Low water").section), children = try #require(original.outline.node(part)?.children.map(\.section))
        #expect(children.count > 1)
        try session.delete(rows([.section(part), .section(children[0])]))
        #expect(session.project.sections[part] == nil && session.project.sections[children[0]] == nil)
        #expect(session.project.outline[.body].map(\.section).starts(with: children.dropFirst()))
    }

    @Test("Even all of them can be deleted, and one undo brings the book back")
    func deletingAll() throws {
        let rows = rows(listed(original).map(\.id))
        let after = try session.delete(rows, at: .init(section: session.firstChapter, range: 0..<0))
        #expect(session.project.outline.all.isEmpty && session.project.problems() == [] && after != nil)
        #expect(session.undo() && session.project == original)
    }

    // MARK: Moving

    /// Every place that several rows are offered, for many selections of every kind.
    @Test("They go anywhere they are offered as one block, in their order, and one undo brings them back", arguments: 0..<8 as Range<UInt64>)
    func everyMove(_ seed: UInt64) throws {
        let all = listed(original), contents = Contents(original)
        var dice = InventedText.Dice(seed), count = 0
        for size in 2...5 {
            let chosen = Array(all.shuffled(using: &dice).prefix(size)).map(\.id), rows = Rows(chosen, in: original, contents)
            let moves = try #require(rows.moves), moving = rows.outermost.compactMap { lasting($0.id, in: original) }
            #expect(Set(moves.slots).count == moves.slots.count)
            for slot in moves.slots {
                let line = moves.line(of: slot), isHere = moves.isWhereTheyAre(slot)
                if line.index != nil || isHere { #expect(moves.slot(on: line.row, at: line.index) == (isHere ? nil : slot), "\(rows.all.map(\.title)) \(slot)") }
                try session.move(moves, to: slot)
                #expect(session.project.problems() == [] && words(session.project) == words(original))
                if isHere {
                    #expect(session.project == original)
                    continue
                }
                count += 1
                let now = Contents(session.project), places = rows.now(in: session.project, now)
                #expect(places.count == rows.all.count && Set(places).count == places.count)
                // In their order, and with nothing between them that was not inside one of them.
                let order = order(session.project), at = moving.compactMap(order.firstIndex)
                #expect(at.count == moving.count && at == at.sorted(), "\(rows.all.map(\.title)) \(slot)")
                let block = Rows(places, in: session.project, now).moves
                #expect(block?.areTogether == true, "\(rows.all.map(\.title)) \(slot)")
                #expect(session.undoName?.hasPrefix("Move ") == true && session.undo())
                #expect(session.project == original)
            }
        }
        #expect(count > 0)
    }

    @Test("They can go where every one of them can, and nowhere else")
    func together() throws {
        let scene = try row("The lamp house, before"), chapter = try row("A letter under the chair"), part = try row("High water")
        func places(_ ids: ContentsItem.ID...) throws -> Set<Slot> { Set(try #require(rows(ids).moves).slots) }
        func areAside(_ slots: Set<Slot>) -> Bool { slots.allSatisfy { if case .section(.unplaced, nil, _) = $0 { true } else { false } } }
        // A scene and a chapter only meet under Not placed.
        #expect(try areAside(places(scene, chapter)) && !places(scene, chapter).isEmpty)
        #expect(try places(part, chapter).allSatisfy { if case .section(_, nil, _) = $0 { true } else { false } }, "No part goes inside a part")
        #expect(rows([scene, chapter]).moves?.aside != nil)

        // A scene that stands alone goes among the scenes with another scene, and among the chapters with a chapter.
        let crossing = try #require(scene.section), other = try #require(original.sections[crossing]?.scenes.first).id
        try session.move(try #require(rows([scene]).moves), to: try #require(rows([scene]).moves?.aside))
        let alone = try row("The lamp house, before")
        #expect(try places(alone, .scene(other, in: crossing)).contains(.scene(in: crossing, at: 0)))
        #expect(try places(alone, chapter).contains(.section(in: .body, inside: nil, at: 0)))
        #expect(try !places(alone, chapter).contains(.scene(in: crossing, at: 0)))
    }

    @Test("Step by step they go to the top and the bottom together, and the steps are one undo")
    func steps() throws {
        var chosen = try [row("The crossing"), row("A letter under the chair")]
        func run(_ change: Int) throws -> [Outline] {
            var seen = [session.project.outline]
            while let moves = rows(chosen).moves, let slot = moves.step(change), seen.count < 60 {
                let old = rows(chosen)
                try session.move(moves, to: slot, isStep: true)
                session.endRun()
                chosen = old.now(in: session.project, Contents(session.project))
                #expect(rows(chosen).moves?.areTogether == true && !seen.contains(session.project.outline))
                seen.append(session.project.outline)
            }
            return seen
        }
        _ = try run(-1)
        let down = try run(1), up = try run(-1)
        #expect(down.count > 3 && up == down.reversed())
        #expect(session.undo() && session.project == original && session.undoName == nil)
    }

    @Test("Scenes go step by step from chapter to chapter and out of the book, and back")
    func sceneSteps() throws {
        let crossing = try #require(try row("The crossing").section), scenes = try #require(original.sections[crossing]?.scenes.prefix(2).map(\.id))
        var chosen = scenes.map { ContentsItem.ID.scene($0, in: crossing) }, count = 0
        func step(_ change: Int) throws -> Bool {
            let old = rows(chosen)
            guard let moves = old.moves, let slot = moves.step(change) else { return false }
            try session.move(moves, to: slot, isStep: true)
            chosen = old.now(in: session.project, Contents(session.project))
            return true
        }
        while try step(1) { count += 1 }
        #expect(count > 3)
        #expect(session.project.outline[.unplaced].suffix(2).compactMap { session.project.sections[$0.section]?.looseScene?.id } == scenes)
        while count > 0, try step(-1) { count -= 1 }
        #expect(count == 0 && session.project == original && session.undoName == nil)
    }

    @Test("Those that are apart come together with the first step, up from the first and down from the last")
    func apart() throws {
        let part = try #require(try row("Low water").section), new = try session.addChapter(after: try #require(original.outline.node(part)?.children.last?.section))
        let children = try #require(session.project.outline.node(part)?.children.map(\.section))
        #expect(children.count >= 3 && children.last == new)
        let ends = rows([.section(children[0]), .section(new)]), moves = try #require(ends.moves)
        #expect(!moves.areTogether)
        try session.move(moves, to: try #require(moves.slot(on: .section(children[0]), at: nil)))
        #expect(session.project.outline.node(part)?.children.map(\.section) == [children[0], new] + children.dropFirst().dropLast())
        session.undo()
        // Nothing is below the last row of the list, so there they meet.
        let all = session.project.outline.sections(in: .unplaced), first = ContentsItem.ID.section(children[0])
        let low = rows([first, .section(try #require(all.last))]), down = try #require(low.moves?.step(1))
        try session.move(try #require(low.moves), to: down)
        #expect(session.project.outline.sections(in: .unplaced).suffix(2) == [children[0], all.last])
    }

    // MARK: Labels

    @Test("All of them get a label with one undo, and the menu knows if only some have it")
    func labels() throws {
        let label = try #require(session.project.labels.first?.id)
        let ids = try [row("The crossing"), row("The lamp house, before"), row("Cut: the auction")]
        #expect(rows(ids).wear(label) == false && rows(ids).wear(nil) == true)
        try session.setLabel(label, of: [ids[1]])
        #expect(rows(ids).wear(label) == nil && rows(ids).wear(nil) == nil)
        try session.setLabel(label, of: ids)
        #expect(rows(ids).wear(label) == true && rows(ids).wear(nil) == false)
        #expect(Contents(session.project).count(of: label) == 3)
        session.undo()
        session.undo()
        #expect(session.project == original)
    }

    @Test("Several are put on a storyline beside their label, and choosing it again takes all of them off")
    func storylines() throws {
        let label = try #require(session.project.labels.first?.id), boat = try #require(try session.addStoryline(named: "The boat", .palette("sky")))
        let ids = try [row("The crossing"), row("The lamp house, before"), row("Cut: the auction")]
        try session.setLabel(label, of: ids)
        try session.chooseLabel(boat, of: [ids[1]])
        #expect(rows(ids).wear(boat) == nil && rows(ids).wear(label) == true)
        try session.chooseLabel(boat, of: ids)
        #expect(rows(ids).wear(boat) == true && rows(ids).wear(label) == true)
        let whole = session.project
        try session.chooseLabel(boat, of: ids)
        #expect(rows(ids).wear(boat) == false && rows(ids).wear(label) == true)
        session.undo()
        #expect(session.project == whole)
    }
}
