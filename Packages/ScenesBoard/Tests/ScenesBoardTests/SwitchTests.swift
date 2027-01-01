import AppKit
import BoardSurface
import OffScreen
import PeopleBoard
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
        #expect(first.kind == .people && first.tabs.selectedSegment == 0)
    }

    @Test func aBoardFromANewerVersionIsNoReasonToShowNothing() async throws {
        let stage = try await Stage(Books.short(), Books.names)
        stage.session.memory.board = "map"
        #expect(boards(stage).kind == .people)
    }

    @Test func theSwitchCoversNothing() async throws {
        let stage = try await Stage(Books.short(), Books.names), boards = boards(stage)
        for kind in StoryBoards.Kind.allCases {
            boards.show(kind)
            boards.view.layoutSubtreeIfNeeded()
            let board = kind == .people ? boards.people.board : boards.scenes.board
            #expect(board.safeAreaInsets.top >= boards.tabs.frame.height + 8)
        }
    }
}
