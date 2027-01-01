import CoreGraphics
import Testing
@testable import ScenesBoard

struct LayoutTests {
    private func layout(_ rows: Int, _ stops: [(who: Set<Int>, chapter: Int)], near: [Int: Set<Int>] = [:], loose: Set<Int> = []) -> ScenesLayout {
        ScenesLayout(rows: rows, main: 0, stops: stops.enumerated().map { .init(who: $1.who, near: near[$0] ?? [], chapter: $1.chapter, isLoose: loose.contains($0)) })
    }

    @Test func whoeverMeetsStandsSideBySide() throws {
        let layout = layout(3, [([0, 1, 2], 0), ([0], 0), ([0, 1, 2], 1)])
        let all = (0..<3).map { layout.y($0, 0) }
        #expect(all == all.sorted() && all[1] - all[0] == layout.slot && all[2] - all[1] == layout.slot)
        #expect(layout.y(0, 0) == layout.home(0), "They come to the red line")
        let frame = try #require(layout.frame(of: 0))
        #expect(all.allSatisfy { frame.minY < $0 && $0 < frame.maxY } && abs(frame.midX - layout.x[0]) < 0.001)
    }

    @Test func aStopWithoutAnybodyHasNoFrame() { #expect(layout(1, [([0], 0), ([], 0), ([0], 0)]).frame(of: 1) == nil) }

    @Test func aLongAbsenceIsSaidAndAShortOneIsNot() {
        func pieces(_ away: Int) -> [ScenesLayout.Piece.Kind] { layout(2, [([0, 1], 0)] + Array(repeating: ([0], 0), count: away) + [([0, 1], 1)]).pieces[1].map(\.kind) }
        #expect(pieces(4) == [.there])
        #expect(pieces(5) == [.there, .away(5), .there])
    }

    @Test func beingNamedBreaksAnAbsence() {
        let stops = [(who: Set([0, 1]), chapter: 0)] + Array(repeating: (who: Set([0]), chapter: 0), count: 7) + [(who: Set([0, 1]), chapter: 1)]
        #expect(layout(2, stops).pieces[1].map(\.kind) == [.there, .away(7), .there])
        #expect(layout(2, stops, near: [4: [1]]).pieces[1].map(\.kind) == [.there])
    }

    @Test func aLineStopsOnlyWhereTheBookGoesOn() {
        let layout = layout(3, [([0, 1, 2], 0), ([0, 1], 0), ([0], 1), ([0, 2], 2), ([0], 2)])
        #expect(layout.pieces.map { $0.last!.ends } == [false, true, false], "The last chapter is no end")
    }

    @Test func scenesWithoutAPlaceStandApart() {
        let layout = layout(2, [([0, 1], 0), ([0], 0), ([0, 1], 1)], loose: [2])
        #expect(layout.x[2] - layout.x[1] == layout.step + 34)
        #expect(layout.pieces[1].count == 2 && layout.pieces[1][1].from == 2, "No line leads there")
    }

    /// Every piece goes on where the one before it ended, never back to the left, and stays a number.
    @Test(arguments: [1, 2, 7, 40, 160]) func linesHoldTogether(_ count: Int) {
        var seed: UInt64 = 11
        func roll(_ sides: UInt64) -> UInt64 { seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return (seed >> 33) % sides }
        let layout = layout(6, (0..<count).map { index in (Set((0..<6).filter { $0 == 0 || roll(4) == 0 }), index / 4) })
        for pieces in layout.pieces {
            for piece in pieces {
                #expect(piece.points.count > 1 && piece.points.allSatisfy { $0.x.isFinite && $0.y.isFinite })
                #expect(zip(piece.points, piece.points.dropFirst()).allSatisfy { $0.x <= $1.x + 0.01 })
            }
            for (one, next) in zip(pieces, pieces.dropFirst()) { #expect(one.points.last == next.points.first) }
        }
    }
}
