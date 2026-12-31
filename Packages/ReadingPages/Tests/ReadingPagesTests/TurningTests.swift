import CoreGraphics
import PrintedPages
import Testing
@testable import ReadingPages

struct TurningTests {
    @Test func aBookOpensWithItsFirstPageAlone() {
        for pages in 0...9 {
            for (isBound, inPairs) in [(true, true), (false, true), (true, false)] {
                let openings = Openings(pages: pages, isBound: isBound, inPairs: inPairs)
                let all = (0..<openings.count).flatMap { openings.pages(in: $0).map(\.page) }
                #expect(all == Array(0..<pages), "Every page once and in order")
                for page in 0..<pages { #expect(openings.pages(in: openings.opening(with: page)).contains { $0.page == page }) }
            }
        }
        let book = Openings(pages: 6, isBound: true, inPairs: true)
        #expect(book.pages(in: 0).map(\.side) == [1])
        #expect(book.pages(in: 1).map(\.page) == [1, 2])
        #expect(Openings(pages: 6, isBound: false, inPairs: true).pages(in: 0).map(\.page) == [0, 1])
    }

    @Test func pagesFitAsAWhole() {
        for design in [PageDesign.book(.a5), .manuscript(.a4)] {
            for width in stride(from: 200.0, through: 3000, by: 170) {
                for height in stride(from: 160.0, through: 1800, by: 130) {
                    let fit = PageFit(design, in: CGSize(width: width, height: height), pixel: 0.5)
                    #expect(fit.size.width <= width && fit.size.height <= height)
                    #expect(fit.page.width > 20)
                }
            }
            #expect(PageFit(design, in: CGSize(width: 960, height: 684), pixel: 0.5).inPairs)
            #expect(!PageFit(design, in: CGSize(width: 460, height: 600), pixel: 0.5).inPairs)
        }
    }

    private func settled(_ turning: inout Turning) -> Int {
        var steps = 0
        while !turning.isAtRest, steps < 1000 {
            turning.advance(by: 1.0 / 120)
            steps += 1
        }
        return steps
    }

    @Test func aTurnArrivesSoonAndDoesNotSwing() {
        var turning = Turning()
        turning.last = 10
        let isTurned = turning.turn(by: 1)
        #expect(isTurned)
        var before = 0.0
        while !turning.isAtRest {
            turning.advance(by: 1.0 / 120)
            #expect(turning.position >= before && turning.position <= 1)
            before = turning.position
        }
        turning.turn(by: 1)
        #expect(settled(&turning) < 72, "It is there in well under a second")
        // However often a screen is drawn, it is as far.
        var often = Turning(), seldom = Turning()
        (often.last, seldom.last) = (3, 3)
        often.turn(by: 1)
        seldom.turn(by: 1)
        for _ in 0..<12 { often.advance(by: 0.01) }
        for _ in 0..<3 { seldom.advance(by: 0.04) }
        #expect(abs(often.position - seldom.position) < 0.000001)
    }

    @Test func fingersCatchItOnTheWay() {
        var turning = Turning()
        turning.last = 10
        turning.turn(by: 1)
        for _ in 0..<10 { turning.advance(by: 0.01) }
        let there = turning.position
        turning.hold()
        turning.advance(by: 0.1)
        #expect(turning.position == there && there > 0 && there < 1, "It stops under the fingers")
        turning.drag(by: -0.1)
        #expect(abs(turning.position - (there - 0.1)) < 0.000001)
        turning.letGo(speed: -3)
        #expect(turning.target == 0)
        _ = settled(&turning)
        #expect(turning.position == 0)
    }

    @Test func fingersTurnOneOpeningAtATime() {
        var turning = Turning()
        turning.last = 10
        turning.jump(to: 5)
        turning.drag(by: 0.3)
        turning.letGo(speed: 40)
        #expect(turning.target == 6)
        turning.jump(to: 5)
        turning.drag(by: 0.2)
        turning.letGo(speed: 0)
        #expect(turning.target == 5, "Too little, and back")
    }

    @Test func theEndsGiveALittle() {
        var turning = Turning()
        turning.last = 2
        turning.drag(by: -3)
        #expect(turning.position < 0 && turning.position > -0.3)
        turning.letGo(speed: -9)
        #expect(turning.target == 0)
        _ = settled(&turning)
        let isTurned = turning.turn(by: -1)
        #expect(!isTurned)
        #expect(!turning.isAtRest, "It moves, so that nobody thinks the key is broken")
        var furthest = 0.0
        while !turning.isAtRest {
            turning.advance(by: 0.01)
            furthest = min(furthest, turning.position)
        }
        #expect(furthest < -0.01 && furthest > -0.1 && turning.position == 0)
    }

    @Test func aShorterBookKeepsTheReaderInside() {
        var turning = Turning()
        turning.last = 9
        turning.jump(to: 9)
        turning.last = 4
        #expect(turning.target == 4 && turning.position == 4)
    }
}
