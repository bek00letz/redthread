import Foundation
import InventedText
import ProjectModel
import Testing
@testable import ProjectSession

@Suite("Adding, naming, deleting and moving", .serialized) @MainActor
struct SectionTests {
    private func open(_ project: Project) throws -> (desk: Desk, session: ProjectSession) {
        let desk = try Desk()
        return (desk, try desk.open(try desk.save(project, as: "Book")))
    }

    private func offer(_ role: SectionRole, _ form: FormID = .novel) throws -> ProjectForm.Offer {
        try #require(ProjectForm.named(form).offers.first { $0.role == role })
    }

    private func named(_ title: ExactString, _ project: Project) throws -> SectionID {
        try #require(project.sections.values.first { $0.title == title }).id
    }

    private func roles(_ session: ProjectSession, _ zone: OutlineZone) -> [SectionRole] {
        session.project.outline[zone].compactMap { session.project.sections[$0.section]?.header.role }
    }

    private func rows(_ items: [ContentsItem]) -> [ContentsItem] { items.flatMap { [$0] + rows($0.children) } }

    /// The writing itself, whatever order it is in.
    private func words(_ project: Project) -> [String] {
        project.sections.values.flatMap(\.blocks).map(\.plainText).filter { !$0.isEmpty }.sorted()
    }

    @Test("A book opens on its first chapter, not on the part around it")
    func firstToWrite() throws {
        let (_, session) = try open(InventedText.novel()), first = try #require(session.project.outline[.body].first)
        #expect(session.project.sections[first.section]?.header.role == .part)
        #expect(session.firstToWrite == first.children.first?.section)
    }

    // MARK: Adding

    @Test("Front and back matter keep the form's order, whichever is added first", arguments: ProjectForm.all.map(\.id))
    func order(_ id: FormID) throws {
        let form = ProjectForm.named(id)
        for seed in 0..<6 as Range<UInt64> {
            var dice = InventedText.Dice(seed)
            let session = try Desk().new()
            try session.change("Form") { project, _ in
                project.form = id
                return nil
            }
            let start = session.firstChapter
            for offer in form.offers.filter(\.isSingle).shuffled(using: &dice) { try session.add(offer, from: start) }
            #expect(roles(session, .front) == form.frontRoles)
            #expect(roles(session, .back) == form.backRoles)
            let body = roles(session, .body)
            #expect(body.contains(.prologue) == form.bodyRoles.contains(.prologue))
            if body.contains(.prologue) { #expect(body.first == .prologue && body.last == .epilogue) }
            for offer in form.offers where offer.isSingle { #expect(session.project.existing(offer) != nil) }
            #expect(session.project.problems() == [])
        }
    }

    @Test("A chapter never lands behind the epilogue")
    func beforeTheEpilogue() throws {
        let session = try Desk().new()
        let epilogue = try session.add(offer(.epilogue), from: session.firstChapter)
        try session.add(offer(.dedication), from: nil)
        try session.add(offer(.chapter), from: epilogue)
        try session.add(offer(.chapter), from: session.project.outline[.front][0].section)
        try session.add(offer(.part), from: epilogue)
        #expect(roles(session, .body) == [.chapter, .chapter, .chapter, .part, .epilogue])
    }

    @Test("A part begins at the current chapter and ends where the next part begins")
    func part() throws {
        let session = try Desk().new()
        let first = session.firstChapter
        let second = try session.add(offer(.chapter), from: first)
        let third = try session.add(offer(.chapter), from: second)
        try session.add(offer(.epilogue), from: nil)
        let before = session.project
        let part = try session.add(offer(.part), from: second)
        #expect(session.project.outline[.body].map(\.section).prefix(2) == [first, part])
        #expect(session.project.outline.node(part)?.children.map(\.section) == [second, third])
        #expect(roles(session, .body) == [.chapter, .part, .epilogue])
        // Inside a part, the rest of that part.
        let next = try session.add(offer(.part), from: third)
        #expect(session.project.outline.node(part)?.children.map(\.section) == [second])
        #expect(session.project.outline.node(next)?.children.map(\.section) == [third])
        #expect(session.project.problems() == [])
        session.undo()
        session.undo()
        #expect(session.project == before)
    }

    @Test("A dedication that was taken out of the book does not count as there")
    func existing() throws {
        let (desk, session) = try open(try InventedText.novel())
        let dedication = try #require(session.project.existing(offer(.dedication)))
        #expect(session.project.sections[dedication]?.header.role == .dedication)
        #expect(session.project.existing(try offer(.titlePage)) == nil)
        #expect(session.project.existing(try offer(.chapter)) == nil)
        let moves = try #require(Moves(.section(dedication), in: session.project, Contents(session.project)))
        try session.move(moves, to: try #require(moves.aside))
        #expect(session.project.existing(try offer(.dedication)) == nil)
        withExtendedLifetime(desk) {}
    }

    // MARK: Naming and deleting

    @Test("Names and deletions are one undo each, and undo says what comes back")
    func deleting() throws {
        let (desk, session) = try open(try InventedText.novel())
        let original = session.project
        let crossing = try named("The crossing", original)
        for item in rows(Contents(original).zones) where item.id.section != nil {
            let caret = ProjectSession.Place(section: crossing, range: 40..<40)
            try session.delete(item, at: caret)
            #expect(session.project.problems() == [])
            #expect(session.undoName == "Delete \(item.shortName)")
            let after = try #require(session.history.past.last?.after)
            #expect((session.project.sections[after.section]?.length ?? 0) > after.range.upperBound)
            #expect(session.undo())
            #expect(session.project == original)
            #expect(session.history.future.last?.before == caret)

            try session.rename(item, to: " A new\nname ", at: caret)
            #expect(Contents(session.project).item(item.id)?.title == "A new name")
            session.undo()
            #expect(session.project == original)
        }
        withExtendedLifetime(desk) {}
    }

    @Test("Undo names a row without a title by its number, and shortens a long one")
    func names() throws {
        var project = try InventedText.novel()
        try project.updateSection(try named("The crossing", project)) { $0.title = InventedText.longTitle }
        let names = rows(Contents(project).zones).map(\.shortName)
        #expect(names.contains("Chapter 3"))
        #expect(names.contains("“A letter under the chair”"))
        #expect(names.allSatisfy { $0.count <= 34 })
    }

    @Test("When a chapter is gone its neighbour is shown, not the back matter")
    func neighbour() throws {
        let old = try InventedText.novel()
        let last = try #require(old.outline.sections(in: .body).last)
        var new = old
        try new.deleteSection(last)
        #expect(new.nearest(to: last, in: old) == old.outline.sections(in: .body).dropLast().last)
        let crossing = try named("The crossing", old)
        new = old
        try new.deleteSection(crossing)
        #expect(new.nearest(to: crossing, in: old) == (try named("A letter under the chair", old)))
    }

    // MARK: Moving

    @Test("Every row can go to every place it is offered, with all its text, and one undo brings it back")
    func everyMove() throws {
        let (desk, session) = try open(try InventedText.novel())
        let original = session.project, contents = Contents(original)
        var count = 0
        for item in rows(contents.zones) where item.id.section != nil {
            let moves = try #require(Moves(item.id, in: original, contents))
            #expect(moves.slots.contains(moves.current), "\(item.title)")
            #expect(Set(moves.slots).count == moves.slots.count, "\(item.title)")
            for slot in moves.slots {
                // The line it is drawn at means the same place.
                let line = moves.line(of: slot)
                if line.index != nil || moves.current == slot {
                    #expect(moves.slot(on: line.row, at: line.index) == (slot == moves.current ? nil : slot), "\(item.title) \(slot)")
                }
                let caret = try #require(item.id.section.flatMap { original.sections[$0] })
                let place = ProjectSession.Place(section: caret.id, range: (caret.length - 1)..<(caret.length - 1))
                let after = try session.move(moves, to: slot, at: place)
                #expect(session.project.problems() == [], "\(item.title) \(slot)")
                #expect(words(session.project) == words(original), "\(item.title) \(slot)")
                if slot == moves.current {
                    #expect(session.project == original)
                    continue
                }
                count += 1
                // The caret is still behind the same word.
                let there = try #require(after)
                #expect(
                    session.project.sections[there.section]?.location(at: there.range.lowerBound).block
                        == caret.location(at: place.range.lowerBound).block
                )
                #expect(session.undo())
                #expect(session.project == original, "\(item.title) \(slot)")
            }
        }
        #expect(count > 100)
        withExtendedLifetime(desk) {}
    }

    @Test("Step by step, the keyboard reaches the top and the bottom and comes back the same way")
    func steps() throws {
        for title in ["The crossing", "High water"] as [ExactString] {
            let (desk, session) = try open(try InventedText.novel())
            let id = ContentsItem.ID.section(try named(title, session.project))
            func run(_ change: Int) throws -> [Outline] {
                var seen = [session.project.outline]
                while let moves = Moves(id, in: session.project, Contents(session.project)), let slot = moves.step(change) {
                    try session.move(moves, to: slot)
                    #expect(!seen.contains(session.project.outline))
                    seen.append(session.project.outline)
                    if seen.count > 60 { break }
                }
                return seen
            }
            _ = try run(-1)
            let down = try run(1), up = try run(-1)
            #expect(down.count > 3)
            #expect(up == down.reversed())
            withExtendedLifetime(desk) {}
        }
    }

    @Test("The keyboard moves the last chapter and the last scene to Not placed and back, also where there was none")
    func stepsAside() throws {
        var project = try InventedText.novel()
        for zone in [OutlineZone.unplaced, .back] {
            for node in project.outline[zone] { try project.deleteSection(node.section) }
        }
        let (desk, session) = try open(project), start = session.project
        #expect(start.outline[.unplaced].isEmpty)
        func step(_ change: Int, _ id: ContentsItem.ID) throws -> Bool {
            guard let moves = Moves(id, in: session.project, Contents(session.project)), let slot = moves.step(change) else { return false }
            try session.move(moves, to: slot)
            return true
        }
        let chapter = try #require(start.outline.sections(in: .body).last)
        var count = 0
        while session.project.outline.zone(of: chapter) != .unplaced, try step(1, .section(chapter)) { count += 1 }
        #expect(session.project.outline.sections(in: .unplaced) == [chapter] && count > 0)
        #expect(try !step(1, .section(chapter)), "There is nothing below")
        #expect(try step(-1, .section(chapter)) && session.project.outline.zone(of: chapter) == .body)
        while session.undoName != nil { session.undo() }
        #expect(session.project == start)

        let home = try #require(start.outline.sections(in: .body).last { start.sections[$0]?.scenes.isEmpty == false })
        let scene = try #require(start.sections[home]?.scenes.last)
        while session.project.sections.values.contains(where: { $0.looseScene == nil && $0.scenes.contains { $0.id == scene.id } }) {
            let holder = try #require(session.project.sections.values.first { $0.scenes.contains { $0.id == scene.id } })
            guard try step(1, .scene(scene.id, in: holder.id)) else { break }
        }
        let holder = try #require(session.project.outline.sections(in: .unplaced).first)
        #expect(session.project.sections[holder]?.scenes == [scene])
        #expect(try step(-1, .section(holder)))
        #expect(session.project.outline[.unplaced].isEmpty && session.project.problems() == [])
        withExtendedLifetime(desk) {}
    }

    @Test("Steps made one right after the other are one undo, also through Not placed, and none if they lead back")
    func stepsTogether() throws {
        let (desk, session) = try open(try InventedText.novel())
        let start = session.project
        func step(_ change: Int, _ find: (Project) throws -> ContentsItem.ID) throws -> Bool {
            let contents = Contents(session.project)
            guard let moves = Moves(try find(session.project), in: session.project, contents), let slot = moves.step(change) else { return false }
            try session.move(moves, to: slot, isStep: true)
            // As the page does when it follows a scene into another chapter.
            session.endRun()
            return true
        }
        let scene = try #require(start.sections[try named("The crossing", start)]?.scenes.last)
        func place(_ project: Project) throws -> ContentsItem.ID {
            let holder = try #require(project.sections.values.first { $0.scenes.contains { $0.id == scene.id } })
            return holder.looseScene == nil ? .scene(scene.id, in: holder.id) : .section(holder.id)
        }
        var count = 0
        while try step(1, place) { count += 1 }
        #expect(count > 3)
        let holder = try #require(try place(session.project).section)
        #expect(session.project.outline.zone(of: holder) == .unplaced)
        session.undo()
        #expect(session.project == start && session.undoName == nil)

        // Down and up again leaves nothing to undo.
        #expect(try step(1, place) && step(-1, place))
        #expect(session.project == start && session.undoName == nil)

        // Another row is another undo.
        let chapter = ContentsItem.ID.section(try named("A letter under the chair", start))
        #expect(try step(-1, place) && step(1) { _ in chapter })
        session.undo()
        #expect(session.project != start)
        session.undo()
        #expect(session.project == start)
        withExtendedLifetime(desk) {}
    }

    @Test("A closed row opens for what can go inside it, and for nothing else")
    func fitting() throws {
        let project = try InventedText.novel(), contents = Contents(project)
        func moves(_ title: ExactString) throws -> Moves { try #require(Moves(.section(try named(title, project)), in: project, contents)) }
        let crossing = try named("The crossing", project), part = ContentsItem.ID.section(try named("High water", project))
        let first = try #require(project.sections[crossing]?.scenes.first).id
        let scene = try #require(Moves(.scene(first, in: crossing), in: project, contents))
        #expect(scene.fits(inside: part) && scene.fits(inside: .section(crossing)))
        #expect(scene.fits(inside: .section(try named("A letter under the chair", project))))
        let chapter = try moves("A letter under the chair")
        #expect(chapter.fits(inside: part) && !chapter.fits(inside: .section(crossing)))
        #expect(!chapter.fits(inside: chapter.id))
        #expect(try !moves("Low water").fits(inside: part))
    }

    @Test("A scene goes to Not placed as itself, and back into a chapter with its title and note")
    func aside() throws {
        let (desk, session) = try open(try InventedText.novel())
        let crossing = try named("The crossing", session.project)
        let scene = try #require(session.project.sections[crossing]?.scenes[2])
        try session.change("Note") { project, _ in
            try project.updateScene(scene.id) { $0.note = "Whose hand?" }
            return nil
        }
        let kept = try #require(session.project.sections[crossing]?.scenes[2])
        var moves = try #require(Moves(.scene(scene.id, in: crossing), in: session.project, Contents(session.project)))
        try session.move(moves, to: try #require(moves.aside))
        let holder = try #require(session.project.outline[.unplaced].last?.section)
        let row = try #require(Contents(session.project).item(.section(holder)))
        #expect(row.title == "The lamp house, before")
        #expect(row.children.isEmpty)
        #expect(session.project.sections[holder]?.scenes == [kept])
        moves = try #require(Moves(row.id, in: session.project, Contents(session.project)))
        #expect(moves.aside == nil)
        let letter = try named("A letter under the chair", session.project)
        try session.move(moves, to: try #require(moves.slot(on: .section(letter), at: nil)))
        #expect(session.project.sections[letter]?.scenes.last == kept)
        #expect(session.project.sections[holder] == nil)
        #expect(session.project.problems() == [])
        withExtendedLifetime(desk) {}
    }

    @Test("What was set aside becomes a chapter when it goes back among the chapters")
    func backAmongChapters() throws {
        let (desk, session) = try open(try InventedText.novel())
        let cut = try named("Cut: the auction", session.project)
        let moves = try #require(Moves(.section(cut), in: session.project, Contents(session.project)))
        try session.move(moves, to: try #require(moves.slot(on: .zone(.body), at: 1)))
        #expect(session.project.sections[cut]?.header.role == .chapter)
        #expect(session.project.outline[.body][1].section == cut)
        withExtendedLifetime(desk) {}
    }

    @Test("A part is never put inside a part, and a scene never into a dedication")
    func refusals() throws {
        let project = try InventedText.novel(), contents = Contents(project)
        let low = try named("Low water", project), high = try named("High water", project)
        let part = try #require(Moves(.section(high), in: project, contents))
        #expect(part.slot(on: .section(low), at: 1) == nil, "Below that part is where it is")
        #expect(part.slot(on: .zone(.body), at: 0) == .section(in: .body, inside: nil, at: 0))
        #expect(part.slot(on: .zone(.front), at: 0) == nil)
        #expect(part.landing(at: .section(in: .body, inside: nil, at: 0)) == "Moved to the top of Manuscript")
        #expect(part.landing(at: .section(in: .unplaced, inside: nil, at: 1)) == "Moved below “Cut: the auction”")
        let crossing = try named("The crossing", project)
        let scene = try #require(project.sections[crossing]?.scenes[0].id)
        let moves = try #require(Moves(.scene(scene, in: crossing), in: project, contents))
        #expect(moves.slot(on: .section(project.outline[.front][0].section), at: nil) == nil)
        #expect(moves.slot(on: .zone(.front), at: 1) == nil)
        #expect(Moves(.zone(.body), in: project, contents) == nil)
    }
}

/// What a project is: a novel, a screenplay, a play.
@MainActor @Suite("The kind of project")
struct KindOfProjectTests {
    @Test("Saying it is one step, and one undo takes it back")
    func setting() throws {
        let desk = try Desk(), session = try desk.new()
        try session.type("The tide.")
        session.endRun()
        let before = session.project
        try session.setForm(.screenplay)
        #expect(session.project.form == .screenplay && session.text(session.firstChapter) == "The tide.\n")
        try session.setForm(.screenplay)
        #expect(session.undo() && session.project.sections == before.sections && session.project.form == .novel)
    }

    @Test("Every kind can be said in plain words, and a memoir doesn't lose what it is")
    func names() {
        #expect(ProjectForm.choices(with: .novel).map(SectionNames.name) == ["Novel", "Screenplay", "Stage play"])
        #expect(ProjectForm.choices(with: .memoir).map(SectionNames.name) == ["Memoir", "Novel", "Screenplay", "Stage play"])
    }

    @Test("One script is a script, and only a series counts them")
    func scripts() throws {
        let desk = try Desk(), session = try desk.new()
        try session.setForm(.screenplay)
        func names() -> [String] { session.project.outline[.body].map { SectionNames.all(in: session.project)[$0.section] ?? "" } }
        #expect(names() == ["Script"])
        try session.addChapter(after: session.firstChapter)
        #expect(names() == ["Script 1", "Script 2"])
    }
}
