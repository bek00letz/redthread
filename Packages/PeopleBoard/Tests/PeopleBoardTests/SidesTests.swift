import AppKit
import BoardSurface
import OffScreen
import ProjectEditor
import Testing
@testable import PeopleBoard

/// The board where it stands in the app: in the page's place, between a sidebar and a panel, in a window on no screen.
@Suite("Between the sidebar and the panel", .serialized) @MainActor
struct SidesTests {
    @MainActor
    private final class Sides {
        let stage: Stage, host = PageHost(), window: NSWindow
        private let split = NSSplitViewController(), sidebar: NSSplitViewItem, panel: NSSplitViewItem

        init(_ stage: Stage, width: CGFloat, sidebar hasSidebar: Bool, panel hasPanel: Bool) {
            self.stage = stage
            let left = NSViewController(), right = NSViewController()
            (left.view, right.view) = (NSView(), NSView())
            (sidebar, panel) = (NSSplitViewItem(sidebarWithViewController: left), NSSplitViewItem(inspectorWithViewController: right))
            split.minimumThicknessForInlineSidebars = 0
            for side in [sidebar, panel] {
                (side.minimumThickness, side.maximumThickness, side.canCollapseFromWindowResize, side.collapseBehavior) = (240, 400, false, .useConstraints)
            }
            let page = NSSplitViewItem(viewController: host)
            page.minimumThickness = 220
            for item in [sidebar, page, panel] { split.addSplitViewItem(item) }
            (sidebar.isCollapsed, panel.isCollapsed) = (!hasSidebar, !hasPanel)
            window = OffScreenSeenWindow(NSSize(width: width, height: 756))
            window.styleMask.formUnion([.titled, .fullSizeContentView, .resizable])
            window.contentViewController = split
            resize(width)
        }

        func resize(_ width: CGFloat) {
            window.setContentSize(NSSize(width: width, height: 756))
            window.layoutIfNeeded()
        }

        func show(sidebar hasSidebar: Bool, panel hasPanel: Bool) {
            (sidebar.isCollapsed, panel.isCollapsed) = (!hasSidebar, !hasPanel)
            window.layoutIfNeeded()
        }

        func open() {
            host.cover(with: stage.page)
            window.layoutIfNeeded()
        }

        func leave() { host.uncover(isToWrite: false); stage.page.closed() }

        /// Whoever isn't wholly in sight, although everybody would fit and could be read.
        var hidden: [String] {
            let board = stage.board, all = board.contents.things.map(\.frame).reduce(CGRect.null) { $0.union($1) }
            let free = board.safeAreaRect, zoom = min((free.width - 80) / all.width, (free.height - 80) / all.height)
            guard zoom > 0.7 else { return [] }
            return board.contents.things.filter { !free.insetBy(dx: -0.01, dy: -0.01).contains(place($0)) }.map(\.spokenName)
        }

        /// Where somebody is seen once the board got there. It goes on a spring, and on no screen a spring stands still.
        func place(_ thing: BoardThing) -> CGRect {
            let board = stage.board, view = board.viewport
            return CGRect(
                x: (thing.frame.minX - view.center.x) * view.zoom + board.bounds.midX, y: (thing.frame.minY - view.center.y) * view.zoom + board.bounds.midY,
                width: thing.frame.width * view.zoom, height: thing.frame.height * view.zoom
            )
        }
    }

    private static let states = [(false, false), (true, false), (false, true), (true, true)]

    @Test(arguments: [820, 1080, 1500, 2300] as [CGFloat])
    func everybodyIsInSight(width: CGFloat) async throws {
        for (sidebar, panel) in Self.states {
            let sides = Sides(try await Books.small(), width: width, sidebar: sidebar, panel: panel)
            sides.open()
            #expect(sides.hidden.isEmpty, "\(sidebar) \(panel)")
            for (left, right) in Self.states + Self.states.reversed() {
                sides.show(sidebar: left, panel: right)
                #expect(sides.hidden.isEmpty, "\(sidebar) \(panel), then \(left) \(right)")
            }
            sides.resize(1000)
            #expect(sides.hidden.isEmpty, "\(sidebar) \(panel), and narrower")
            // They change while the author is elsewhere.
            sides.leave()
            sides.show(sidebar: !sidebar, panel: !panel)
            sides.resize(width)
            sides.open()
            #expect(sides.hidden.isEmpty, "\(sidebar) \(panel), and later")
        }
    }

    /// The book is still being read when the board opens, and whoever is found last stands beside the others.
    @Test func whoeverIsFoundLateIsInSight() async throws {
        let stage = try await Stage(["Ilse Brandt kept the lamp.\nHer brother Tobin was a baker."], ["Ilse Brandt", "Tobin", "Greta Holm", "Quinta"])
        let sides = Sides(stage, width: 1080, sidebar: true, panel: false)
        sides.open()
        let before = stage.board.contents.things.count
        try stage.type("Greta Holm waved. Quinta waved back.\n")
        try await stage.settle()
        stage.page.refresh()
        #expect(stage.board.contents.things.count > before)
        #expect(sides.hidden.isEmpty)
    }

    /// A click on somebody opens their card in the panel.
    @Test func whoeverIsPickedStaysInSight() async throws {
        let stage = try await Books.small(), sides = Sides(stage, width: 1080, sidebar: true, panel: false)
        sides.open()
        for thing in stage.board.contents.things {
            stage.board.viewport = BoardViewport(center: CGPoint(x: thing.frame.minX - 100, y: thing.frame.midY), zoom: 1)
            stage.board.picked = [thing.id]
            sides.show(sidebar: true, panel: true)
            #expect(stage.board.safeAreaRect.contains(sides.place(thing)), "\(thing.spokenName)")
            sides.show(sidebar: true, panel: false)
        }
    }

    /// Where the author moved the board, they find it, and a board they never moved is seen as a whole.
    @Test func onlyWhatTheAuthorMovedIsRemembered() async throws {
        let stage = try await Books.small(), sides = Sides(stage, width: 1080, sidebar: true, panel: false)
        sides.open()
        sides.leave()
        #expect(stage.session.memory.people == nil)
        sides.open()
        stage.board.viewport = BoardViewport(center: CGPoint(x: 300, y: 200), zoom: 1.25)
        let theirs = stage.board.viewport
        sides.show(sidebar: false, panel: true)
        sides.leave()
        sides.open()
        #expect(stage.board.viewport == theirs)
    }
}
