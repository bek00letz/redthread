import AppKit
@testable import BoardSurface
import PracticeBoard

/// How long one picture of a large board takes, at the size of a large window on a sharp screen.
@MainActor enum Measure {
    static let size = CGSize(width: 1440, height: 900), scale = 2

    static func run() {
        let grey = NSColor.systemGray
        let contents = PracticeBoard.large(things: 1_000, threads: 1_500, .init(person: .systemPurple, place: .systemGreen, question: .systemYellow, note: grey))
        var rows: [(String, String)] = []
        func note(_ name: String, _ times: [Double]) {
            let sorted = times.sorted()
            rows.append((name, String(format: "%.1f ms, slowest %.1f ms", sorted[sorted.count / 2], sorted[sorted.count - 1])))
        }
        func time(_ work: () -> Void) -> Double {
            let start = ContinuousClock.now
            work()
            let passed = start.duration(to: .now).components
            return Double(passed.seconds) * 1_000 + Double(passed.attoseconds) / 1e15
        }

        let board = BoardView(frame: CGRect(origin: .zero, size: size))
        board.movesInTests = false
        let keeper = Keeper(contents)
        board.owner = keeper
        board.layoutSubtreeIfNeeded()
        let canvas = Picture(size, scale)
        note("Showing 1,000 things and 1,500 threads, before drawing", (0..<9).map { _ in time { board.show(contents) } })

        func views(_ zoom: CGFloat, _ name: String) {
            let middle = CGPoint(x: 4_000, y: 2_300)
            board.viewport = BoardViewport(center: middle, zoom: zoom)
            board.canvas.forgetFaces()
            board.canvas.renew()
            let shown = board.plan.things(touching: board.camera.visible).count, threads = board.plan.threads(touching: board.camera.visible).count
            note("\(name): \(shown) things and \(threads) threads, first picture", [time { canvas.draw(board) }])
            while !board.canvas.isFinished { canvas.draw(board) }
            note("\(name): moving the view", (1...60).map { step in
                board.viewport = BoardViewport(center: CGPoint(x: middle.x + CGFloat(step) * 9, y: middle.y + CGFloat(step) * 4), zoom: zoom)
                return time { canvas.draw(board) }
            })
        }
        if CommandLine.arguments.contains("parts") {
            for (name, c) in [("nothing", BoardContents()), ("things", BoardContents(things: contents.things)), ("both", contents)] {
                board.show(c); board.advance(by: 1)
                for z in [1.0, 0.5] { rows = []; views(z, name); print(rows.last!) }
            }
            return
        }
        views(1, "Actual size")
        views(0.5, "Half size")
        board.zoomToFit(nil)
        let fit = board.viewport.zoom
        views(fit, "Everything")

        board.viewport = BoardViewport(center: CGPoint(x: 4_000, y: 2_300), zoom: 1)
        repeat { canvas.draw(board) } while !board.canvas.isFinished
        let inTheMiddle = board.plan.nearest(to: CGPoint(x: 4_000, y: 2_300))!, start = board.camera.toView(board.plan.frame(of: inTheMiddle)!)
        board.press(CGPoint(x: start.midX, y: start.midY))
        note("Dragging one thing at actual size, with its threads", (1...60).map { step in
            time {
                board.drag(to: CGPoint(x: start.midX + CGFloat(step) * 3, y: start.midY + CGFloat(step)), at: Double(step) / 60)
                canvas.draw(board)
            }
        })
        board.letGo()

        board.zoomToFit(nil)
        board.selectAll(nil)
        var ahead: [Double] = []
        repeat { ahead.append(time { canvas.draw(board) }) } while !board.canvas.isFinished
        note("Picking all 1,000: \(ahead.count) frames", ahead)
        let one = board.camera.toView(board.plan.frame(of: inTheMiddle)!)
        board.press(CGPoint(x: one.midX, y: one.midY))
        note("Dragging all 1,000 at once, everything in sight", (1...60).map { step in
            time {
                board.drag(to: CGPoint(x: one.midX + CGFloat(step), y: one.midY), at: Double(step) / 60)
                canvas.draw(board)
            }
        })
        var after: [Double] = []
        after.append(time { board.release(); canvas.draw(board) })
        repeat { after.append(time { canvas.draw(board) }) } while !board.canvas.isFinished
        note("Letting go of them: \(after.count) frames", after)

        func pinch(_ name: String, from start: CGFloat, to end: CGFloat) {
            let place = CGPoint(x: 700, y: 450)
            board.viewport = BoardViewport(center: CGPoint(x: 4_000, y: 2_300), zoom: start)
            repeat { canvas.draw(board) } while !board.canvas.isFinished
            let step = pow(end / start, 1.0 / 60) - 1
            note("Pinching from \(name)", (1...60).map { turn in
                time {
                    board.pinch(by: step, at: place, turn == 1 ? .begins : .goesOn)
                    canvas.draw(board)
                }
            })
            board.pinch(by: 0, at: place, .ends)
            var after: [Double] = []
            repeat { after.append(time { board.advance(by: 1.0 / 60); canvas.draw(board) }) } while !board.canvas.isFinished || board.canvas.isFading
            note("Afterwards, until all is sharp: \(after.count) frames", after)
        }
        board.picked = []
        board.movesInTests = true
        pinch("everything to actual size", from: fit, to: 1)
        pinch("actual size to everything", from: 1, to: fit)
        note("Finding what is under the pointer", (0..<500).map { step in
            time { _ = board.plan.hit(CGPoint(x: Double(step * 7 % 1_440), y: Double(step * 11 % 900)), board.camera) }
        })

        // The most a board can ask for: every thread says something, and far out all of that is loops.
        let wordy = PracticeBoard.large(things: 1_000, threads: 1_500, .init(person: .systemPurple, place: .systemGreen, question: .systemYellow, note: grey), wordsOnEvery: 1)
        board.owner = nil
        board.movesInTests = false
        note("Words on all 1,500 threads, before drawing", (0..<9).map { _ in time { board.show(wordy) } })
        for zoom in [1, 0.5, 0.25, fit] {
            views(zoom, "Words everywhere, \(Int((zoom * 100).rounded()))%")
            let one = board.plan.nearest(to: board.camera.viewport.center)!, at = board.camera.toView(board.plan.frame(of: one)!)
            board.picked = []
            repeat { canvas.draw(board) } while !board.canvas.isFinished
            board.press(CGPoint(x: at.midX, y: at.midY))
            note("Dragging one thing there", (1...60).map { step in
                time {
                    board.drag(to: CGPoint(x: at.midX + CGFloat(step) * 3, y: at.midY + CGFloat(step)), at: Double(step) / 60)
                    canvas.draw(board)
                }
            })
            board.letGo()
            note("Finding what is under the pointer there", (0..<300).map { step in
                time { _ = board.plan.hit(CGPoint(x: Double(step * 7 % 1_440), y: Double(step * 11 % 900)), board.camera) }
            })
        }

        let table = (["| \(Int(size.width)) × \(Int(size.height)) points at \(scale)× | Middle, slowest |", "|---|---|"] + rows.map { "| \($0.0) | \($0.1) |" })
            .joined(separator: "\n")
        print(table)
        if let path = ProcessInfo.processInfo.environment["BOARD_NUMBERS"] { try? (table + "\n").write(toFile: path, atomically: true, encoding: .utf8) }
    }
}

/// Memory to draw into, as large as a screen would need and laid out the same way.
@MainActor private struct Picture {
    let context: CGContext

    init(_ size: CGSize, _ scale: Int) {
        context = CGContext.forScreen(Int(size.width) * scale, Int(size.height) * scale, CGColorSpace(name: CGColorSpace.sRGB)!)!
        context.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
    }

    func draw(_ board: BoardView) {
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        board.canvas.draw(board.canvas.bounds)
        context.flush()
    }
}

/// Does what it is asked, as an app would.
@MainActor private final class Keeper: BoardOwner {
    private var contents: BoardContents
    init(_ contents: BoardContents) { self.contents = contents }

    func board(_ board: BoardView, didMove move: BoardMove) {
        for index in contents.things.indices where move.things.contains(contents.things[index].id) {
            contents.things[index].frame = contents.things[index].frame.offsetBy(dx: move.by.dx, dy: move.by.dy)
        }
        board.show(contents)
    }
}
