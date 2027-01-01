import AppKit
import BoardSurface
import OffScreen
import InventedText
import ProjectEditor
import ProjectModel
import ProjectSession
import StoryFacts
import StoryReading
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

        /// Everybody has room and could be read.
        var fits: Bool {
            let all = stage.board.contents.things.map(\.frame).reduce(CGRect.null) { $0.union($1) }, free = stage.board.safeAreaRect
            return min((free.width - 80) / all.width, (free.height - 80) / all.height) > 0.7
        }

        /// Whoever isn't wholly in sight, although everybody would fit.
        var hidden: [String] {
            let board = stage.board, free = board.safeAreaRect
            guard fits else { return [] }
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

    private func cast() async throws -> Stage {
        try await Stage([], ["Ilse Brandt", "Tobin", "Greta Holm", "Merrow"], book: InventedText.cast())
    }

    private func saysNo(_ stage: Stage, to line: BoardID) throws {
        let paper = try #require(stage.page.paper(for: line))
        _ = paper.view
        paper.buttons.last?.onPress()
    }

    /// The walk of `testTheAuthorSaysWhatTwoAre`: two are friends, that's not right, their own word, and one undo.
    @Test func everybodyStaysInSightWhileTheAuthorSaysWhatTwoAre() async throws {
        for (sidebar, panel) in Self.states { for opensEarly in [false, true] {
            let stage = try await cast(), sides = Sides(stage, width: panel ? 1380 : 1080, sidebar: sidebar, panel: panel), what = "\(sidebar) \(panel) \(opensEarly)"
            sides.open()
            func look(_ when: String) async throws {
                #expect(sides.hidden.isEmpty, "\(what), \(when), at once")
                try await stage.settle()
                stage.page.refresh()
                #expect(sides.hidden.isEmpty && stage.board.chosenViewport == nil, "\(what), \(when)")
            }
            let greta = try stage.id("Greta Holm"), tobin = try stage.id("Tobin"), world = try #require(stage.reader.reading?.entity(greta)).world
            stage.board.picked = [try stage.name("Greta Holm")]
            stage.page.say(Tie(greta, tobin, .friends, in: world, basis: .author), isTrue: true)
            try await look("friends")
            let line = try #require(stage.board.picked.first)
            #expect(stage.page.lines.lines[line] != nil)
            try saysNo(stage, to: line)
            try await look("not friends")
            try stage.page.say(Tie(greta, tobin, #require(TieWord("rival")).relation, in: world, word: "rival", basis: .author), isTrue: true)
            try await look("rivals")
            stage.session.undo()
            try await look("undo")
        } }
    }

    /// Ties, undo, other names, new people, and two who are one, in any order and with the panels coming and going.
    @Test(arguments: 0..<6) func everybodyStaysInSightWhateverHappens(seed: Int) async throws {
        var dice = InventedText.Dice(UInt64(seed + 1))
        let stage = try await cast(), sides = Sides(stage, width: [1080, 1380, 1700][seed % 3], sidebar: true, panel: false)
        // How many steps can be taken back before the book itself would go.
        var steps = 0, done: Set<Int> = [], fresh = ["Quinta", "Rasmus", "Sella", "Falk", "Dorin", "Olga", "Nils", "Perrin"]
        sides.open()
        for step in 0..<24 {
            let way = Int.random(in: 0..<7, using: &dice), before = stage.session.project
            let there = try #require(stage.reader.reading).record.entities.filter { one in stage.page.people.values.contains { $0.id == OnBoard(one.id) } }.map(\.label).sorted().shuffled(using: &dice)
            if let one = there.first, Bool.random(using: &dice) { stage.board.picked = [try stage.name(one)] }
            switch way {
            case 0, 1:
                guard there.count > 1 else { continue }
                let one = try stage.id(there[0]), two = try stage.id(there[1]), world = try #require(stage.reader.reading?.entity(one)).world
                stage.page.say(Tie(one, two, [.parent, .siblings, .married, .friends].randomElement(using: &dice)!, in: world, basis: .author), isTrue: true)
            case 2: if let line = stage.page.lines.lines.keys.sorted(by: { $0.name < $1.name }).first { try saysNo(stage, to: line) }
            case 3:
                guard steps > 0 else { continue }
                stage.session.undo()
                steps -= 2
            case 4:
                guard let old = there.first(where: { !$0.contains(" ") }), let new = fresh.popLast() else { continue }
                try stage.renameEverywhere(old, new)
            case 5: if there.count > 2 { _ = try? stage.reader.join(stage.id(there[0]), with: stage.id(there[1])) }
            default: sides.show(sidebar: .random(using: &dice), panel: .random(using: &dice))
            }
            if stage.session.project != before { steps += 1; done.insert(way) }
            #expect(sides.hidden.isEmpty, "\(seed), \(step), \(way), at once")
            try await stage.settle()
            stage.page.refresh()
            #expect(!stage.board.contents.things.isEmpty && sides.hidden.isEmpty && (!sides.fits || stage.board.chosenViewport == nil), "\(seed), \(step), \(way)")
        }
        #expect(done.count > 1, "Hardly anything happened")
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
