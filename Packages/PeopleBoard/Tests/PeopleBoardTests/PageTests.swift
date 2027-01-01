import AppKit
import InventedText
@testable import BoardSurface
import ProjectModel
import ProjectSession
import StoryFacts
import StoryMemory
import StoryReading
import Testing
@testable import PeopleBoard

/// The board of people as the author uses it, without a window.
@MainActor @Suite(.serialized) struct PageTests {
    private func move(_ stage: Stage, _ name: String, by way: CGVector) throws {
        stage.page.board(stage.board, didMove: BoardMove(things: [try stage.name(name)], by: way))
    }

    // MARK: Who is there

    @Test func anEmptyBookHasNobody() async throws {
        let stage = try await Stage(["It rained."], [])
        #expect(!stage.desk.hasSomebody && stage.board.contents.things.isEmpty)
        #expect(stage.page.board(stage.board, menuFor: [], at: .zero) == nil)
    }

    @Test func aSmallBookDrawsItself() async throws {
        let stage = try await Books.small()
        #expect(stage.desk.hasSomebody && stage.board.contents.things.count == 6)
        // Whoever has no name yet stands beside the mother, and is a place kept open.
        let father = try stage.thing("Isolde", "father"), mother = try stage.thing("Maren Hallow")
        guard case .card(let card) = father.face else { Issue.record("Not a card"); return }
        #expect(card.isOpenPlace && card.detail == "Not named yet" && father.frame.minY == mother.frame.minY && father.frame.minX > mother.frame.maxX)
        #expect(try stage.card("Tobin").ended == "Died" && stage.card("Isolde").ended == nil)
        #expect(try stage.card("Maren Hallow").detail == "In 1 scene", "Only spoken of in the other two")
        #expect(try stage.card("Perrin Quill").detail == "In 3 scenes", "Once in each, and doing something there")
        #expect(try stage.card("Edda Lund").detail.hasPrefix("Mentioned"), "To write to somebody is not being there")
        for thread in stage.board.contents.threads { #expect(thread.name?.isEmpty == false, "Said by VoiceOver") }
    }

    /// The model supposes, the author decides. Until then nothing of it is a line.
    @Test func whatIsOnlySupposedIsNoLine() async throws {
        let stage = try await Stage(
            ["At noon Mara Voss opened the gate. In the yard Tobin Hale waited. That year Tobin Hale had taught her to swim. They liked Mara Voss."], ["Mara Voss", "Tobin Hale"],
            ties: [SaidTie("Tobin Hale", "friend", "Mara Voss", quote: "had taught her to swim")]
        )
        #expect(stage.board.contents.threads.isEmpty)
        #expect(try stage.card("Mara Voss").detail == "A question on the card" && stage.card("Tobin Hale").detail == "A question on the card")
        let question = try #require(stage.reader.questions.first { if case .family = $0.subject { true } else { false } })
        try stage.reader.answer(question, .yes)
        try await stage.settle()
        stage.page.refresh()
        #expect(stage.board.contents.threads.isEmpty, "Friends are shown for whoever is picked")
        let mara = try stage.name("Mara Voss")
        stage.board.picked = [mara]
        stage.page.board(stage.board, didPick: [mara])
        #expect(stage.board.contents.threads.map(\.label) == ["friends"] && stage.board.contents.threads.map(\.style) == [.tie])
        #expect(try stage.card("Mara Voss").detail == "In 1 scene")
    }

    @Test func aContradictionIsOneLineWithAQuestion() async throws {
        let stage = try await Stage(["At noon Mara Voss’s brother Tobin Hale waited.", "At night Mara Voss’s cousin Tobin Hale came."], ["Mara Voss", "Tobin Hale"])
        let line = try #require(stage.board.contents.threads.first)
        #expect(stage.board.contents.threads.count == 1 && line.label?.hasSuffix("?") == true && line.label?.contains("cousin") == true, "\(line.label ?? "")")
        let paper = try #require(stage.page.paper(for: line.id))
        #expect(paper.parts.count == 2 && paper.parts.allSatisfy { $0.places.count == 1 })
        _ = paper.view
        #expect(paper.buttons.map(\.words) == ["Go to these words", "That’s not right", "Go to these words", "That’s not right"])
        paper.buttons[2].onPress()
        #expect(stage.went.count == 1 && stage.went[0].quote.string.contains("cousin"))
        // A no to one of them settles it.
        paper.buttons[3].onPress()
        try await stage.settle()
        #expect(stage.board.contents.threads.map(\.id) == [line.id] && stage.board.contents.threads[0].label?.contains("?") == false, "\(stage.board.contents.threads.map(\.label))")
        #expect(!stage.reader.questions.contains { if case .twoFacts = $0.subject { true } else { false } })
    }

    @Test func twoWithOneNameAreToldApart() async throws {
        let stage = try await Stage(["At noon Mara Voss saw Tom. They liked Mara Voss and Tom.", "They found Tom asleep. Nobody missed Tom."], ["Mara Voss", "Tom"])
        try stage.say("Tom", .friends, "Mara Voss")
        try await stage.settle()
        var separation = try #require(stage.reader.separation(of: stage.id("Tom")))
        separation.say(1, at: [2, 3])
        _ = try stage.reader.keep(separation)
        try await stage.settle()
        stage.page.refresh()
        let toms = stage.desk.cast.people.filter { $0.name.contains("Tom") }
        #expect(toms.count == 2 && Set(toms.map(\.id)).count == 2 && toms.allSatisfy { $0.difference != nil } && toms[0].difference != toms[1].difference)
        #expect(stage.page.lines.threads.count == 1, "Whoever had the tie has it")
    }

    /// Counted in scenes, and by the same rule as on the board of scenes: whoever is only spoken of is in none.
    @Test func theOthersSayHowOftenTheyMeetWhoeverIsPicked() async throws {
        func told(_ who: String...) -> String { who.map { "Then \($0) came in, and \($0) sat down." }.joined(separator: " ") }
        let stage = try await Stage([told("Isolde", "Tobin"), told("Isolde", "Maren") + " Then Edda was forgotten.", told("Isolde", "Tobin")], ["Isolde", "Tobin", "Maren", "Edda"])
        #expect(try stage.card("Isolde").detail == "In 3 scenes")
        let tobin = try stage.name("Tobin")
        stage.board.picked = [tobin]
        stage.page.board(stage.board, didPick: [tobin])
        #expect(try stage.card("Isolde").detail == "2 scenes in common" && stage.card("Maren").detail == "Never together")
        #expect(try stage.card("Edda").detail == "Mentioned once" && stage.card("Tobin").detail == "In 2 scenes")
    }

    @Test func pickedSaysWhatTheyShare() async throws {
        let stage = try await Books.small(), perrin = try stage.name("Perrin Quill")
        stage.board.picked = [perrin]
        stage.page.board(stage.board, didPick: [perrin])
        let friends = try #require(stage.board.contents.threads.first { $0.label == "friends" })
        // A click on the line picks it, and it stays to be read.
        stage.board.picked = [friends.id]
        stage.page.board(stage.board, didPick: [friends.id])
        #expect(stage.board.contents.threads.contains { $0.id == friends.id })
        stage.board.picked = [perrin]
        stage.page.board(stage.board, didPick: [perrin])
        #expect(try stage.card("Isolde").detail == "Mentioned 4 times", "In no scene that could be compared")
        stage.board.picked = []
        stage.page.board(stage.board, didPick: [])
        #expect(try stage.card("Isolde").detail == "Mentioned 4 times")
        #expect(!stage.board.contents.threads.contains { $0.label == "friends" } && !stage.board.contents.threads.isEmpty)
    }

    /// The window tests look at this book, on a Mac without a model. They find everybody by what VoiceOver says, and write a few
    /// letters into it on their way.
    @Test func theSampleHasAFamily() async throws {
        let stage = try await Stage([], [], hasModel: false, book: InventedText.cast())
        func check() throws {
            stage.page.refresh()
            let people = stage.board.contents.things.map(\.spokenName), lines = stage.board.contents.threads.compactMap(\.name)
            for name in ["Tobin", "Ilse Brandt", "Greta Holm"] { #expect(people.count { $0.hasPrefix("\(name), Person") } == 1, "\(people)") }
            #expect(lines.count { $0.contains("are siblings") } == 1 && lines.allSatisfy { !$0.contains("friends") && !$0.contains("rival") }, "\(lines)")
        }
        try check()
        try stage.type("Begun [why].########")
        try await stage.settle()
        try check()
        let line = try #require(stage.board.contents.threads.first { $0.name?.contains("are siblings") == true }), greta = try stage.name("Greta Holm")
        #expect(stage.page.board(stage.board, mayTie: greta, to: nil))
        let paper = try #require(stage.page.paper(for: line.id)), place = try #require(paper.parts.first?.places.first)
        #expect(paper.parts.count == 1 && stage.desk.chapter(place.section) == "Chapter 1")
        // The words can be followed however often a letter was written behind them.
        let section = try #require(stage.session.project.sections[place.section]), behind = try #require(PagePlaces(section).range(of: place.passage)).upperBound
        try stage.session.change("Typing") { project, ids in
            try project.type("#", replacing: behind..<behind, in: place.section, ids: &ids)
            return nil
        }
        try await stage.settle()
        try check()
    }

    // MARK: Going on from there

    @Test func aClickOpensTheCard() async throws {
        let stage = try await Books.small()
        stage.page.board(stage.board, didClick: try stage.name("Isolde"))
        stage.page.board(stage.board, asksToOpen: try stage.name("Isolde", "father"))
        #expect(try stage.opened == [stage.id("Isolde"), stage.id("Isolde")])
        let before = stage.session.project
        let menu = try #require(stage.page.board(stage.board, menuFor: [stage.name("Isolde")], at: .zero))
        #expect(menu.items.filter { !$0.isSeparatorItem }.map(\.title) == ["Open the card", "Tie to somebody", "Has died"])
        #expect(stage.session.project == before)
    }

    @Test func everyLineHasItsWords() async throws {
        let stage = try await Books.small()
        for thread in stage.page.lines.threads {
            let paper = try #require(stage.page.paper(for: thread.id))
            #expect(!paper.parts.isEmpty && paper.parts.allSatisfy { !$0.sentence.isEmpty && ($0.isAuthors || !$0.places.isEmpty) }, "\(thread.name ?? "")")
            _ = paper.view
            #expect(paper.preferredContentSize.height > 40)
        }
        let friends = try #require(stage.page.lines.threads.first { $0.label == "friends" })
        #expect(stage.page.paper(for: friends.id)?.parts.map(\.isAuthors) == [true])
    }

    @Test func escapeLeadsBack() async throws {
        let stage = try await Books.small()
        var left = 0
        stage.page.onLeave = { left += 1 }
        let escape = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53
        ))
        stage.page.keyDown(with: escape)
        #expect(left == 1 && stage.page.placeForKeyboard === stage.board)
    }

    // MARK: Where they stand

    @Test func whatTheAuthorMovesStays() async throws {
        let stage = try await Books.small(), start = stage.places, isolde = try stage.name("Isolde"), before = stage.session.project
        try move(stage, "Isolde", by: CGVector(dx: 400, dy: 333))
        var moved = start
        moved[isolde] = CGPoint(x: start[isolde]!.x + 400, y: start[isolde]!.y + 333)
        #expect(stage.places == moved)
        #expect(stage.session.project.decisions.count == before.decisions.count + 1, "Only who was moved is in the file")

        try stage.type("Nils Arden sang to Isolde. ", in: 3)
        try await stage.settle()
        stage.page.refresh()
        moved[try stage.name("Nils Arden")] = try stage.thing("Nils Arden").frame.origin
        #expect(stage.places == moved, "Nobody else moves")
        stage.openAgain()
        #expect(stage.places == moved)

        stage.session.undo()
        stage.session.undo()
        try await stage.settle()
        stage.page.refresh()
        #expect(stage.session.project == before && stage.places == start, "Undo puts them back")
    }

    @Test func whoeverIsNewMovesNobody() async throws {
        let stage = try await Stage(["Mara Voss saw Tobin Hale. They liked Mara Voss."], ["Mara Voss", "Tobin Hale", "Ilse Brandt", "Nils Arden"])
        let start = stage.places
        #expect(start.count == 2)
        try stage.type("They met Ilse Brandt and Nils Arden. ")
        try await stage.settle()
        stage.page.refresh()
        #expect(stage.places.count == 4 && start.allSatisfy { stage.places[$0.key] == $0.value })
        let four = stage.places
        try stage.say("Ilse Brandt", .married, "Nils Arden")
        try await stage.settle()
        stage.page.refresh()
        let stay = try [stage.name("Mara Voss"), stage.name("Tobin Hale")], ilse = try stage.thing("Ilse Brandt").frame, nils = try stage.thing("Nils Arden").frame
        #expect(stay.allSatisfy { stage.places[$0] == four[$0] })
        #expect(ilse.minY == nils.minY && ilse.maxY < start.values.map(\.y).min()!, "The two stand together, and the strangers stay last")
        let now = stage.places
        stage.openAgain()
        #expect(stage.places == now)
    }

    @Test func aNewNameKeepsThePlace() async throws {
        let stage = try await Books.small()
        try move(stage, "Isolde", by: CGVector(dx: 400, dy: 333))
        let isolde = try stage.thing("Isolde").frame, edda = try stage.thing("Edda Lund").frame
        stage.page.disappear()
        try stage.rename("Edda Lund", "Greta Fenn")
        try stage.rename("Isolde", "Quinta")
        try await stage.settle()
        stage.openAgain()
        #expect(try stage.thing("Greta Fenn").frame == edda && stage.thing("Quinta").frame == isolde)
        #expect(stage.board.contents.things.count == 6)
    }

    @Test func orderIsOneStepAndOneUndo() async throws {
        let stage = try await Books.small(), start = stage.places
        try move(stage, "Isolde", by: CGVector(dx: 400, dy: 333))
        try move(stage, "Tobin", by: CGVector(dx: -900, dy: 0))
        let moved = stage.places
        stage.page.putInOrder(nil)
        #expect(stage.places == start)
        stage.session.undo()
        stage.page.refresh()
        #expect(stage.places == moved)
    }

    // MARK: Many

    /// Names can be read when the board opens, and the beginning is what is seen.
    @Test func threeHundredStayReadable() async throws {
        let names = Crowd.names(300), stage = try await Stage(Books.crowd(300), names, size: CGSize(width: 1280, height: 860))
        #expect(stage.board.contents.things.count == 300 && Set(names).count == 300)
        #expect(stage.board.viewport.zoom >= 0.6)
        let first = try #require(stage.board.contents.things.first), seen = try #require(stage.board.place(of: first.id))
        #expect(stage.board.bounds.contains(seen))
        // Where the author looked is where they look again, also far from the middle.
        for place in [BoardViewport(center: CGPoint(x: 2600, y: 1300), zoom: 1), BoardViewport(center: CGPoint(x: 1700, y: 900), zoom: 0.35)] {
            stage.board.viewport = place
            let was = stage.board.viewport
            stage.openAgain()
            let now = stage.board.viewport
            #expect(abs(now.center.x - was.center.x) < 1 && abs(now.center.y - was.center.y) < 1 && abs(now.zoom - was.zoom) < 0.001, "\(now), not \(was)")
        }
        stage.page.putInOrder(nil)
        #expect(stage.board.viewport.zoom >= 0.6)
        let clock = ContinuousClock(), opened = clock.measure { stage.page.refresh() }
        #expect(opened < .milliseconds(400), "\(opened)")
        let asked = clock.measure { for _ in 0..<100 { _ = stage.desk.hasSomebody } }
        #expect(asked < .milliseconds(100), "\(asked) for a hundred letters")
    }
}
