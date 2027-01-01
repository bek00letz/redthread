import AppKit
import BoardSurface
import InventedText
import PracticeBook
import ProjectModel
import StoryReading
import StoryTime
import Testing
@testable import ScenesBoard

@Suite(.serialized) @MainActor
struct PageTests {
    @Test func everybodyWhoComesBackHasALine() async throws {
        let stage = try await Stage(Books.short(), Books.names)
        let cast = stage.page.cast
        #expect(Set(cast.rows.map(\.name)) == ["Isolde", "Maren", "Tobin", "Perrin"])
        #expect(cast.main == .item(try stage.item("Isolde")))
        let red = try stage.row("Isolde")
        #expect((1...2).contains(red), "The red line runs through the middle")
        #expect(cast.others.map(\.name) == ["Edda"])
        #expect(cast.stops.map(\.title).prefix(2) == ["The lamp goes out", "Salt on the stairs"])
        #expect(cast.stops.map(\.isLoose) == Array(repeating: false, count: 10) + [true])
        #expect(try stage.face("Maren").detail == "In 4 scenes")
    }

    @Test func nobodyIsRedWhereNobodyIsThereHalfTheTime() async throws {
        let scenes = [["Isolde", "Maren"], ["Isolde", "Tobin"], ["Maren"], ["Tobin"], ["Perrin"], ["Perrin"]]
        let stage = try await Stage(PracticeBook.book([("", scenes.map(Books.told))]), Books.names)
        #expect(stage.page.cast.main == nil && stage.page.cast.rows.count == 4)
        #expect(!stage.board.contents.threads.contains { $0.style.color == .red })
    }

    @Test func aStopSaysWhatAndWhereItIsAndWhoIsThere() async throws {
        let stage = try await Stage(Books.short(), Books.names), stop = try #require(stage.board.contents.things.first { $0.id == stage.stop(1) })
        #expect(stop.spokenName == "Salt on the stairs, Chapter 1. Isolde and Tobin")
        #expect(!stage.board.contents.things.contains { $0.id == stage.stop(7) }, "Nobody is there")
    }

    @Test func aNameOpensTheCardAndAStopItsWords() async throws {
        let stage = try await Stage(Books.short(), Books.names)
        stage.page.board(stage.board, didClick: try stage.card("Maren"))
        #expect(stage.opened == [.item(try stage.item("Maren"))])
        let paper = try #require(stage.page.paper(for: stage.stop(4)))
        #expect(paper.heading?.title == "The ledger" && paper.heading?.line == "Chapter 2")
        #expect(paper.parts.map(\.sentence) == ["Isolde", "Perrin", "Maren"] && paper.parts.allSatisfy { $0.places.count == 1 })
        let menu = try #require(stage.page.board(stage.board, menuFor: [stage.stop(4)], at: .zero))
        #expect(menu.items.map(\.title) == ["Show the words", "Go to this scene"])
        menu.performActionForItem(at: 1)
        #expect(stage.went.count == 1)
    }

    @Test func whoeverIsPickedIsFollowed() async throws {
        let stage = try await Stage(Books.short(), Books.names)
        stage.pick(try stage.card("Maren"))
        #expect(try stage.face("Isolde").detail == "3 scenes in common")
        #expect(try stage.face("Maren").detail == "In 4 scenes")
        stage.page.board(stage.board, didPick: [])
        #expect(try stage.face("Isolde").detail == "In 9 scenes" && stage.page.followed == nil)
    }

    @Test func arrowsGoAlongALine() async throws {
        let stage = try await Stage(Books.short(), Books.names), page = stage.page, maren = try stage.card("Maren")
        func step(_ id: BoardID?, _ way: BoardWay) -> BoardID? { if case .to(let next) = page.board(stage.board, goesFrom: id, way) { next } else { nil } }
        #expect(step(nil, .right) != nil)
        stage.pick(maren)
        #expect(step(maren, .right) == stage.stop(0))
        #expect(step(stage.stop(0), .right) == stage.stop(3))
        #expect(step(stage.stop(0), .left) == maren)
        #expect(step(stage.stop(8), .right) == nil)
    }

    @Test func whoeverHasNoLineCanGetOne() async throws {
        let stage = try await Stage(Books.short(), Books.names)
        // There is only one, so no menu comes between.
        stage.page.showMenu = { _, _ in Issue.record("A menu with one entry") }
        #expect(stage.board.contents.things.first { $0.id == "more" }?.spokenName == "Show Edda")
        stage.page.board(stage.board, didClick: "more")
        #expect(stage.page.followed == .item(try stage.item("Edda")) && stage.page.cast.rows.count == 5)
        #expect(!stage.board.contents.things.contains { $0.id == "more" })
        stage.page.closed()
        #expect(stage.page.followed == nil)
    }

    @Test func aLongBookIsShownByChapter() async throws {
        let stage = try await Stage(Books.long(18, 4), Books.names)
        #expect(stage.page.cast.isByChapter && stage.page.cast.stops.count == 18)
        #expect(stage.dashed.contains { $0.label?.hasPrefix("Away for ") == true && $0.label?.hasSuffix(" chapters") == true })
        #expect(try stage.face("Isolde").detail == "In 72 scenes", "Counted as on the board of people")
        let menu = try #require(stage.page.board(stage.board, menuFor: [], at: .zero))
        menu.performActionForItem(at: try #require(menu.items.firstIndex { $0.title == "Show scenes" }))
        #expect(try stage.face("Isolde").detail == "In 72 scenes")
        #expect(!stage.page.cast.isByChapter && stage.page.cast.stops.count == 72)
    }

    @Test func anAbsenceShowsTheLastWordsBeforeAndTheFirstAfter() async throws {
        let stage = try await Stage(Books.long(8, 4), Books.names), away = try #require(stage.dashed.first)
        let paper = try #require(stage.page.paper(for: away.id))
        #expect(paper.parts.map(\.sentence) == ["Last seen", "Back again"])
        #expect(paper.heading?.line.hasPrefix("Away for ") == true)
    }

    @Test func anEmptyBoardSaysWhenItBegins() async throws {
        let stage = try await Stage(PracticeBook.book([("", ["Then Isolde came in, and Isolde sat down."])]), Books.names)
        #expect(stage.board.contents.things.isEmpty && (stage.board.emptyView as? EmptyWords)?.title == "No lines yet")
        let german = try await Stage(PracticeBook.book([("", ["Isolde kam. Isolde setzte sich."])], language: "de"), Books.names)
        #expect((german.board.emptyView as? EmptyWords)?.title == "Nobody was found yet")
    }

    @Test func nothingCanBeMoved() async throws {
        let stage = try await Stage(Books.short(), Books.names)
        #expect(stage.board.contents.things.allSatisfy { $0.isFixed })
        let maren = try stage.card("Maren")
        #expect(!stage.page.board(stage.board, mayMove: [maren]))
    }

    /// The window tests look at this book, and run where nobody can look along.
    @Test func theSampleBookHasLines() async throws {
        let stage = try await Stage(InventedText.cast(), ["Ilse Brandt", "Ilse", "Tobin", "Greta Holm", "Greta", "Merrow", "Brandt"])
        #expect(stage.page.cast.rows.map(\.name) == ["Tobin", "Ilse Brandt"] && stage.page.cast.stops.count(where: { !$0.who.isEmpty }) > 1)
        #expect(stage.board.contents.threads.map(\.name) == ["Tobin, Chapter 1 to Chapter 2", "Ilse Brandt, Chapter 1 to Chapter 3"])
        #expect(stage.page.menuOfOthers().items.contains { $0.title == "Greta Holm, in 1 scene" })
    }
}
