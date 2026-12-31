import AppKit
import Testing
@testable import ListDrops

@MainActor
@Suite("Letting go of a row while the list scrolls")
struct DropTests {
    /// Points from the bottom of the frame, as in a window.
    enum Edge: String, CaseIterable {
        /// Over the line of words, and just at its lower and its upper end.
        case footer, bottom, aboveFooter
        /// Over the toolbar, and right at the window's edge.
        case toolbar, top

        var point: NSPoint {
            let y: CGFloat = switch self {
            case .footer: 12
            case .bottom: 1
            case .aboveFooter: LongList.bottom - 1
            case .toolbar: LongList.size.height - 30
            case .top: LongList.size.height - 1
            }
            return NSPoint(x: 100, y: y)
        }
        var isDown: Bool { self == .footer || self == .bottom || self == .aboveFooter }
    }

    static let step = 1.0 / 30

    /// - Parameter moved: how far AppKit scrolls by itself after each question.
    private func hold(_ edge: Edge, for steps: Int, moved: CGFloat = 0) -> (list: LongList, hand: Hand) {
        let list = LongList(), hand = list.hand()
        if !edge.isDown { list.scroll(to: list.last) }
        hand.move(to: NSPoint(x: 100, y: LongList.size.height / 2))
        hand.move(to: edge.point)
        for _ in 0..<steps {
            list.time += Self.step
            hand.stay()
            if moved != 0 { list.scroll(to: list.place + (edge.isDown ? moved : -moved)) }
        }
        return (list, hand)
    }

    @Test("At every moment it lands where it is held, also when the list has come to its end", arguments: Edge.allCases, [0, 7, 40] as [CGFloat])
    func everyMoment(_ edge: Edge, _ moved: CGFloat) {
        var places: Set<CGFloat> = [], isAtEnd = 0
        for steps in 0..<100 where isAtEnd < 5 {
            let (list, hand) = hold(edge, for: steps, moved: moved), wanted = list.gap(at: edge.point)
            places.insert(list.place)
            if list.place == (edge.isDown ? list.last : list.first) { isAtEnd += 1 }
            #expect(hand.letGo(), "after \(steps) steps, at \(list.place)")
            #expect(list.landed == wanted, "after \(steps) steps, at \(list.place)")
        }
        #expect(isAtEnd == 5 && places.count > 10)
    }

    @Test("The same view is asked from the beginning to the end")
    func oneTarget() {
        let (list, hand) = hold(.footer, for: 200)
        #expect(list.place == list.last && hand.target === list.clip)
        // The end of the list has passed the pointer.
        #expect(list.list.convert(Edge.footer.point, from: nil).y > list.list.bounds.maxY)
        hand.move(to: NSPoint(x: 101, y: 12))
        #expect(hand.target === list.clip && list.proposed == 60)
    }

    @Test("It scrolls as fast as AppKit does at the edge, and stays still in the middle")
    func speed() {
        let (list, hand) = hold(.footer, for: 30)
        #expect(abs(list.place - list.first - 640) < 1)
        let place = list.place
        hand.move(to: NSPoint(x: 100, y: 350))
        for _ in 0..<30 { list.time += Self.step; hand.stay() }
        #expect(list.place == place)
        // After a pause it doesn't leap.
        list.time += 60
        hand.move(to: Edge.footer.point)
        #expect(list.place - place <= 64)
    }

    @Test("With something else in its place it takes nothing, also what was held over it before, and doesn't scroll on")
    func covered() {
        let (list, hand) = hold(.footer, for: 3)
        #expect(list.proposed != nil)
        list.scroll.isHidden = true
        #expect(list.proposed == nil)
        let place = list.place
        for _ in 0..<10 { list.time += Self.step; hand.stay() }
        #expect(list.place == place && list.proposed == nil)
        #expect(!hand.letGo() && list.landed == nil)
        // Back again, it takes them as before.
        list.scroll.isHidden = false
        hand.move(to: NSPoint(x: 100, y: 350))
        #expect(hand.letGo() && list.landed != nil)
    }

    @Test("Outside the frame it is refused, and nothing is left of the place")
    func outside() {
        let (list, hand) = hold(.footer, for: 3)
        hand.move(to: NSPoint(x: 400, y: 300))
        #expect(list.proposed == nil && !hand.letGo() && list.landed == nil)
    }
}
