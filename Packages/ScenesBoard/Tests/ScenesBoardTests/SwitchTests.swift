import AppKit
import BoardSurface
import OffScreen
import PeopleBoard
import PracticeBook
import ProjectModel
import Testing
@testable import ScenesBoard

@Suite(.serialized) @MainActor
struct SwitchTests {
    private func boards(_ stage: Stage) -> StoryBoards {
        let boards = StoryBoards(PeopleDesk(stage.session, stage.reader), stage.session, stage.reader)
        boards.view.frame = CGRect(x: 0, y: 0, width: 1000, height: 640)
        boards.view.layoutSubtreeIfNeeded()
        return boards
    }

    @Test func theLastBoardIsTheOneThatOpens() async throws {
        let stage = try await Stage(Books.short(), Books.names), first = boards(stage)
        #expect(first.kind == .people && first.tabs.selectedSegment == 0 && first.people.view.superview != nil)
        first.tabs.selectedSegment = 1
        first.tabs.sendAction(first.tabs.action, to: first.tabs.target)
        #expect(first.kind == .scenes && first.scenes.view.superview != nil && first.people.view.superview == nil)
        #expect(first.placeForKeyboard === first.scenes.board)
        #expect(boards(stage).kind == .scenes)
        first.showNext()
        #expect(first.kind == .storylines && first.storylines.view.superview != nil && first.placeForKeyboard === first.storylines.board)
        first.showNext()
        #expect(first.kind == .people && first.tabs.selectedSegment == 0)
    }

    /// Two boards side by side must not seem to contradict each other, whether the stops are scenes or chapters.
    @Test(arguments: [false, true]) func bothBoardsCountTheSame(isLong: Bool) async throws {
        let stage = try await Stage(isLong ? Books.long(18, 4) : Books.short(), Books.names), boards = boards(stage), maren = try stage.card("Maren")
        // Both at once, which the page itself never does.
        boards.scenes.view.frame = boards.view.bounds
        boards.people.viewWillAppear()
        boards.scenes.viewWillAppear()
        func details(_ board: BoardView) -> [BoardID: String] {
            board.contents.things.reduce(into: [:]) { all, thing in if case .card(let card) = thing.face { all[thing.id] = card.detail } }
        }
        func compare() {
            let people = details(boards.people.board), scenes = details(boards.scenes.board)
            #expect(scenes.count > 3 && scenes.allSatisfy { people[$0.key] == $0.value }, "\(people) and \(scenes)")
        }
        compare()
        for page in [boards.people, boards.scenes] as [any BoardOwner] {
            let board = page === boards.people ? boards.people.board : boards.scenes.board
            board.picked = [maren]
            page.board(board, didPick: [maren])
        }
        compare()
        #expect(details(boards.scenes.board).values.contains { $0.hasSuffix(" in common") })
    }

    @Test func aBoardFromANewerVersionIsNoReasonToShowNothing() async throws {
        let stage = try await Stage(Books.short(), Books.names)
        stage.session.memory.board = "map"
        #expect(boards(stage).kind == .people)
    }

    @Test func aBookWithoutPeopleOpensWithItsChapters() async throws {
        let stage = try await Stage(PracticeBook.book([("", ["It rained."])]), []), desk = PeopleDesk(stage.session, stage.reader)
        #expect(boards(stage).kind == .storylines && StoryBoards.hasSomething(desk, stage.session.project))
        let empty = try await Stage(PracticeBook.book([("", [""])]), [])
        #expect(!StoryBoards.hasSomething(PeopleDesk(empty.session, empty.reader), empty.session.project))
    }

    @Test func theSwitchCoversNothing() async throws {
        let stage = try await Stage(Books.short(), Books.names), boards = boards(stage)
        for kind in StoryBoards.Kind.allCases {
            boards.show(kind)
            boards.view.layoutSubtreeIfNeeded()
            let board = switch kind {
            case .people: boards.people.board
            case .scenes: boards.scenes.board
            case .storylines: boards.storylines.board
            }
            #expect(board.safeAreaInsets.top >= boards.tabs.frame.height + 8)
        }
    }
}
