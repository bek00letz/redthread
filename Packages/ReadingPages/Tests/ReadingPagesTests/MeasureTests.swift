import AppKit
import PrintedPages
import ProjectModel
import Testing
@testable import ReadingPages

/// How long everything takes with a long book, and what it keeps. Run by hand, in release:
/// `MEASURE_READING=1 swift test -c release -Xswiftc -enable-testing --filter MeasureTests`
@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["MEASURE_READING"] != nil))
struct MeasureTests {
    /// What the app holds on to. The pictures of the pages belong to Core Graphics and don't count here, so they are counted
    /// by themselves.
    private func megabytes() -> Double {
        var used = malloc_statistics_t()
        malloc_zone_statistics(nil, &used)
        return (Double(used.size_in_use) / 104_857.6).rounded() / 10
    }

    /// Asks the main thread for an answer every millisecond, as keys would, and keeps the longest wait.
    private final class Waits: @unchecked Sendable {
        private let lock = NSLock()
        private var longest = Duration.zero, isDone = false
        func begin() {
            Thread.detachNewThread { [self] in
                while !lock.withLock({ isDone }) {
                    let asked = ContinuousClock.now
                    DispatchQueue.main.async { let wait = ContinuousClock.now - asked; self.lock.withLock { self.longest = max(self.longest, wait) } }
                    Thread.sleep(forTimeInterval: 0.001)
                }
            }
        }
        func end() -> Duration { lock.withLock { isDone = true; return longest } }
    }

    @Test(arguments: [100_000, 300_000]) func aLongBook(words: Int) async throws {
        let clock = ContinuousClock()
        let reader = try Reader(size: CGSize(width: 1100, height: 760)) { try Invented.fill(&$0, &$1, chapters: words / 3000, words: 3000) }
        let id = reader.sections[words / 6000], block = reader.project.sections[id]!.scenes[2].blocks[0], page = reader.page
        reader.caret = .init(section: id, caret: .init(block: block.id, offset: 3))
        func isSeen() -> Bool { page.open.pictures >= 2 }
        try await Task.sleep(for: .milliseconds(500))
        let empty = megabytes(), waits = Waits()
        waits.begin()
        let first = await clock.measure {
            page.appear()
            while !isSeen() { try? await Task.sleep(for: .milliseconds(1)) }
        }
        let wait = waits.end()
        try await Task.sleep(for: .milliseconds(500))
        let open = megabytes(), pictures = page.open.pictures, size = page.open.fit!.page
        page.open.movesInTests = true
        var frames: [Duration] = []
        for _ in 0..<20 {
            page.open.turn(by: 1)
            for _ in 0..<30 { frames.append(clock.measure { page.open.advance(by: 1.0 / 120) }) }
            try await Task.sleep(for: .milliseconds(20))
        }
        frames.sort()
        page.closed()
        try await Task.sleep(for: .milliseconds(500))
        let closed = megabytes()
        let returning = clock.measure { page.appear() }
        let again = await clock.measure { while !isSeen() { try? await Task.sleep(for: .milliseconds(1)) } }
        page.closed()
        let letter = try clock.measure { try reader.write("A") }, next = try clock.measure { try reader.write("B") }
        try await Task.sleep(for: .milliseconds(1000))
        let written = megabytes()
        // Leaving while it is at work.
        page.appear()
        try await Task.sleep(for: .milliseconds(50))
        let leaving = clock.measure { page.closed() }
        print("""
        \(words) words
          first visit until the page is seen: \(first), the longest wait of the main thread meanwhile: \(wait)
          second visit: \(returning), and the page is drawn \(again) later
          a step of a turn: \(frames[frames.count / 2]), at most \(frames.last!)
          the first letter after it: \(letter), the next one: \(next), leaving in the middle of the work: \(leaving)
          memory: \(empty) MB before, \(open) open, \(closed) closed, \(written) after the first letter, and \(pictures) pictures of \((size.width * size.height * 4 / 1_048_576 * 10).rounded() / 10) MB while it is open
        """)
    }
}
