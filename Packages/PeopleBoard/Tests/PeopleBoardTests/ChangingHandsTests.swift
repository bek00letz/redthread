import AppKit
@testable import BoardSurface
import PracticeBook
import ProjectModel
import ProjectSession
import StoryReading
import Testing
@testable import PeopleBoard

/// Two who are told apart or become one keep the places the author gave them, and a long book is typed as fast as without a board.
@MainActor @Suite(.serialized) struct ChangingHandsTests {
    private func two() async throws -> (stage: Stage, first: OnBoard, second: OnBoard) {
        let stage = try await Stage(["At noon Mara Voss saw Tom. They liked Mara Voss and Tom.", "They found Tom asleep. Nobody missed Tom."], ["Mara Voss", "Tom"])
        try stage.desk.move([OnBoard(stage.id("Tom"))], by: CGVector(dx: 500, dy: 210))
        var separation = try #require(stage.reader.separation(of: stage.id("Tom")))
        separation.say(1, at: [2, 3])
        let people = try stage.reader.keep(separation)
        try await stage.settle()
        stage.page.refresh()
        return (stage, OnBoard(people[0]), OnBoard(people[1]))
    }

    @Test func whoeverHadTheCardKeepsThePlace() async throws {
        let (stage, first, second) = try await two(), size = PeopleLayout.size
        let places = stage.desk.places, mara = OnBoard(try stage.id("Mara Voss"))
        #expect(places.count == 3 && stage.reader.places(on: .people).keys.map(\.person) == [first.person])
        let one = CGRect(origin: try #require(places[first]), size: size), two = CGRect(origin: try #require(places[second]), size: size)
        #expect(!one.intersects(two) && !two.intersects(CGRect(origin: places[mara]!, size: size)))
        stage.openAgain()
        #expect(stage.desk.places == places)
        // Undo makes them one again, where they stood.
        stage.session.undo()
        try await stage.settle()
        stage.page.refresh()
        #expect(stage.desk.places == [mara: places[mara]!, first: places[first]!])
    }

    @Test func twoWhoBecomeOneHaveOnePlace() async throws {
        let (stage, first, second) = try await two(), before = stage.desk.places
        // Both were put somewhere. The one who had the card first stays.
        try stage.desk.move([second], by: CGVector(dx: -300, dy: 900))
        stage.page.refresh()
        let apart = stage.desk.places
        #expect(apart[first] == before[first] && apart[second]!.y == before[second]!.y + 900)
        try stage.reader.join(second.person, with: first.person)
        try await stage.settle()
        stage.page.refresh()
        let tom = OnBoard(try stage.id("Tom")), joined = stage.desk.places
        #expect(joined.count == 2 && joined[tom] == apart[first] && stage.reader.places(on: .people).count == 1)
        stage.openAgain()
        #expect(stage.desk.places == joined)
        stage.session.undo()
        try await stage.settle()
        stage.page.refresh()
        #expect(stage.desk.places == apart)
    }

    /// Only the second one was moved: then that is where the one of them stands.
    @Test func aPlaceIsNotLostWithWhoeverHadIt() async throws {
        let stage = try await Stage(["At noon Mara Voss saw Tom. They liked Mara Voss and Tom.", "They found Tom asleep. Nobody missed Tom."], ["Mara Voss", "Tom"])
        var separation = try #require(stage.reader.separation(of: stage.id("Tom")))
        separation.say(1, at: [2, 3])
        let people = try stage.reader.keep(separation)
        try await stage.settle()
        stage.page.refresh()
        try stage.desk.move([OnBoard(people[1])], by: CGVector(dx: 640, dy: 320))
        stage.page.refresh()
        let there = try #require(stage.desk.places[OnBoard(people[1])])
        try stage.reader.join(people[1], with: people[0])
        try await stage.settle()
        stage.page.refresh()
        #expect(try stage.desk.places[OnBoard(stage.id("Tom"))] == there && stage.desk.places.count == 2)
    }

    // MARK: Another name while something is open

    /// Another name brings another identity. A menu, a thread or a paper that was open meanwhile still means the same people, and
    /// whoever is picked stays picked.
    @Test func whateverWasOpenStillMeansTheSamePeople() async throws {
        let stage = try await Books.small(), page = stage.page, edda = try stage.name("Edda Lund"), tobin = try stage.name("Tobin"), before = try stage.id("Tobin")
        func item(_ menu: NSMenu?, _ title: String) throws -> NSMenuItem { try #require(menu?.items.first { $0.title.hasPrefix(title) }, "\(title)") }
        func press(_ item: NSMenuItem) { _ = item.target?.perform(item.action, with: item) }
        stage.board.picked = [tobin]
        page.board(stage.board, didPick: [tobin])
        let menu = page.board(stage.board, menuFor: [tobin], at: .zero), ties = page.tieMenu(edda, tobin)
        let line = try #require(page.lines.lines.first { $0.value.count == 1 && $0.value[0].ties.count == 1 && $0.value[0].ties[0].both.contains(before) }).key
        let paper = try #require(page.paper(for: line)), said = try #require(paper.parts[0].no)

        try stage.renameEverywhere("Tobin", "Rasmus")
        try await stage.settle()
        page.refresh()
        let now = try stage.id("Rasmus"), rasmus = try stage.name("Rasmus")
        #expect(now != before && stage.reader.reading?.record.entity(before) == nil, "Or there is nothing to test")
        #expect(page.current(tobin) == rasmus && page.lines.lines[page.current(line)] != nil && stage.board.picked == [rasmus])
        press(try item(menu, "Open the card"))
        #expect(stage.opened.last.map { stage.reader.reading?.current($0) } == now)
        press(try item(ties, "Friends"))
        #expect(stage.session.project.decisions.last?.kind == .related)
        try await stage.settle()
        page.refresh()
        #expect(stage.reader.reading?.ties.contains { $0.both == [now, (try? stage.id("Edda Lund")) ?? now] && $0.relation == .friends } == true)
        #expect(page.board(stage.board, mayTie: edda, to: tobin), "A thread that is being drawn")
        let other = said.one == before ? said.two : said.one
        func isThere() -> Bool { stage.reader.reading?.ties.contains { $0.both == [now, other] && $0.relation == said.relation } == true }
        #expect(isThere())
        page.say(said, isTrue: false)
        #expect(stage.session.project.decisions.last?.kind == .notRelated)
        try await stage.settle()
        page.refresh()
        #expect(!isThere(), "\(said.relation)")
    }

    /// The same as on the pinboard: nothing is picked when they come back, so one Escape leads out again.
    @Test func whoeverComesBackFindsNothingPicked() async throws {
        let stage = try await Books.small()
        var timesLeft = 0
        stage.page.onLeave = { timesLeft += 1 }
        func escape() throws {
            stage.board.keyDown(with: try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: "\u{1B}",
                charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53
            )))
        }
        stage.page.reveal(try stage.id("Tobin"))
        try escape()
        #expect(stage.board.picked.isEmpty && timesLeft == 0, "One step at a time")
        stage.page.reveal(try stage.id("Tobin"))
        #expect(stage.board.contents.threads.contains { $0.style == .tie })
        stage.page.disappear()
        stage.page.closed()
        stage.page.appear()
        #expect(stage.board.picked.isEmpty && !stage.board.contents.threads.contains { $0.style == .tie })
        try escape()
        #expect(timesLeft == 1)
    }

    // MARK: Typing in a long book

    /// What a letter costs in a book of 150,000 words, with the board made and closed behind the page. Takes a while, so it only
    /// runs when asked for.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["BOARD_SPEED"] != nil)) func aLetterCostsNoMoreWithTheBoard() async throws {
        let book = try PracticeBook.project(chapters: 40, wordsPerChapter: 3_750), stage = try await Stage([], [], hasModel: false, book: book)
        let clock = ContinuousClock(), first = clock.measure { stage.page.refresh() }
        func letters() throws -> [Duration] { try (0..<200).map { _ in try clock.measure { try stage.type("a", in: 20) } }.sorted() }
        var shown: [Duration] = [], behind: [Duration] = []
        shown = try letters()
        try await stage.settle()
        stage.page.disappear()
        behind = try letters()
        try await stage.settle()
        // What of it is the board's own: to follow names, and to know whether there is anybody.
        let own = clock.measure { for _ in 0..<200 { stage.page.refresh(); _ = stage.desk.hasSomebody } } / 200
        let again = clock.measure { stage.page.appear() }
        print("SPEED \(stage.desk.cast.people.count) people, refresh \(first), a letter with the board shown \(shown[100]) at most \(shown[199]), behind the page \(behind[100]) at most \(behind[199]), of it the board \(own), coming back \(again)")
        #expect(behind[100] < .milliseconds(16) && own < .milliseconds(1))
    }
}
