@testable import LanguageModels
import Foundation
import Synchronization
import Testing

struct ModelLineTests {
    /// Lets the test decide when the work before the others ends.
    private final class Gate: Sendable {
        private let state = Mutex<(isOpen: Bool, go: CheckedContinuation<Void, Never>?)>((false, nil))
        func wait() async {
            await withCheckedContinuation { go in
                let isOpen = state.withLock { state in
                    if !state.isOpen { state.go = go }
                    return state.isOpen
                }
                if isOpen { go.resume() }
            }
        }
        func open() {
            state.withLock { state in
                state.isOpen = true
                return state.go
            }?.resume()
        }
    }

    private func wait(for count: Int, in line: ModelLine) async { while line.waiting < count { await Task.yield() } }

    @Test func theAuthorComesBeforeAnyReading() async throws {
        let line = ModelLine(), gate = Gate(), begun = Gate(), order = Mutex<[String]>([])
        func join(_ name: String, _ place: ModelLine.Place) -> Task<Void, any Error> {
            Task { try await line.turn(place) { order.withLock { $0.append(name) } } }
        }
        let first = Task { try await line.turn(.reading) { begun.open(); await gate.wait() } }
        await begun.wait()
        var others: [Task<Void, any Error>] = []
        for (name, place) in [("one book", ModelLine.Place.reading), ("another book", .reading), ("the author", .author), ("the author again", .author)] {
            others.append(join(name, place))
            await wait(for: others.count, in: line)
        }
        gate.open()
        try await first.value
        for other in others { try await other.value }
        #expect(order.withLock { $0 } == ["the author", "the author again", "one book", "another book"])
    }

    @Test func neverTwoAtOnceAndAFailureFreesTheLine() async {
        struct Broken: Error {}
        let line = ModelLine(), now = Mutex((inside: 0, most: 0, done: 0))
        await withTaskGroup { group in
            for number in 0..<200 {
                group.addTask {
                    try? await line.turn(number.isMultiple(of: 3) ? .author : .reading) {
                        now.withLock { $0.inside += 1; $0.most = max($0.most, $0.inside) }
                        await Task.yield()
                        now.withLock { $0.inside -= 1; $0.done += 1 }
                        if number.isMultiple(of: 5) { throw Broken() }
                    }
                }
            }
        }
        #expect(now.withLock { $0.most } == 1)
        #expect(now.withLock { $0.done } == 200)
    }

    /// A key press stops a reading that only waits, at once, and it is never asked later.
    @Test func whoStopsWaitingLeavesTheLine() async throws {
        let line = ModelLine(), gate = Gate(), begun = Gate(), wasAsked = Mutex(false)
        let first = Task { try await line.turn(.reading) { begun.open(); await gate.wait() } }
        await begun.wait()
        let second = Task { try await line.turn(.reading) { wasAsked.withLock { $0 = true } } }
        await wait(for: 1, in: line)
        second.cancel()
        await #expect(throws: CancellationError.self) { try await second.value }
        #expect(line.waiting == 0)
        gate.open()
        try await first.value
        #expect(try await line.turn(.reading) { 5 } == 5)
        #expect(!wasAsked.withLock { $0 })
    }

    /// Many come and leave at every possible moment, and the line is free afterwards.
    @Test func stoppingAtAnyMomentLosesNoTurn() async throws {
        let line = ModelLine()
        await withTaskGroup { group in
            for number in 0..<500 {
                group.addTask {
                    let task = Task { try await line.turn(.reading) { await Task.yield() } }
                    for _ in 0..<number % 7 { await Task.yield() }
                    if number % 2 == 0 { task.cancel() }
                    _ = await task.result
                }
            }
        }
        #expect(line.waiting == 0)
        #expect(try await line.turn(.reading) { true })
    }
}

struct QuoteTests {
    private let text = "“That’s Maud,” he said. The captain nodded. Maudlin songs, 12Vell."

    @Test(arguments: [
        ("Maud", "Maud"), ("“Maud,", "Maud"), ("That's Maud", "That’s Maud"), ("the captain", "The captain"), ("captain nodded", "captain nodded"),
    ])
    func findsWhatStandsThereAsItIsWritten(_ words: String, _ found: String) { #expect(Quote.find(words, in: text) == found) }

    @Test func everyPlaceIsFound() {
        #expect(Quote.places(of: "he", in: "He said he would. The end.").map { "He said he would. The end."[$0] } == ["he"])
        #expect(Quote.places(of: "Maud", in: "Maud, Maudlin, “Maud”").count == 2)
        #expect(Quote.isSame("O'Hara", "O’Hara") && !Quote.isSame("Hara", "O’Hara"))
    }

    @Test(arguments: ["Maudl", "Vell", "a captain", "Winnie", "", "…", "he said the captain"])
    func whatIsMadeUpIsNothing(_ words: String) { #expect(Quote.find(words, in: text) == nil) }
}

struct ModelCardTests {
    /// What is left for a text never depends on which model it is, only on how much it holds.
    @Test func aBiggerModelTakesMore() {
        #expect(ModelCard(name: "small", version: "1").room(beside: "Answer.", answer: 96) == 4_000 * 3 - 7)
        #expect(ModelCard(name: "big", version: "1", holds: 100_000).room(beside: "", answer: 1_000) == 297_000)
        // Never nothing at all, so that a book is always cut into something.
        #expect(ModelCard(name: "tiny", version: "1", holds: 10).room(beside: "Answer.", answer: 96) == 1_000)
    }
}

struct ModelProblemTests {
    @Test func aRefusalInWordsIsOne() {
        #expect(ModelProblem(notUnderstanding: "I’m sorry, I can’t help with that.") == .refused && ModelProblem(notUnderstanding: "Lamp") == .unreadable)
    }


    /// These names are in files on people's Macs, and in recordings.
    @Test func theNamesInFilesStay() {
        let names: [ModelProblem: String] = [.refused: "refused", .unreadable: "unreadable", .unsupportedLanguage: "unsupportedLanguage"]
        for (problem, name) in names { #expect(problem.rawValue == name) }
    }

    @Test func anyErrorMeansOneOfThem() {
        #expect(ModelProblem(ModelProblem.tooSlow) == .tooSlow)
        #expect(ModelProblem(CancellationError()) == .notAsked)
        #expect(ModelProblem(CocoaError(.fileNoSuchFile)) == .failed)
    }
}
