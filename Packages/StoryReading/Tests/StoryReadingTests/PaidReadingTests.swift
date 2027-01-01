import Foundation
import LanguageModels
import PracticeBook
import ProjectModel
import ProjectSession
import StoryFacts
import StoryMemory
import Synchronization
import Testing
@testable import StoryReading

/// Says one tie wherever both are named. It can be held up, and remembers which chapters it was told about.
private final class PaidTies: TieSuggester {
    struct State { var asked = 0, chapters: [[String]] = [], isHeld = false, finished = 0, stopped = 0 }

    let fingerprint: String, tie: String, room = 100_000
    private let state = Mutex(State())

    init(_ fingerprint: String = "paid", tie: String = "uncle") { (self.fingerprint, self.tie) = (fingerprint, tie) }

    var seen: State { state.withLock { $0 } }
    func hold(_ isHeld: Bool) { state.withLock { $0.isHeld = isHeld } }

    func ties(in question: TieQuestion) async throws -> [SaidTie] {
        state.withLock {
            $0.asked += 1
            $0.chapters.append(Asking.chapters)
        }
        while seen.isHeld {
            do { try await Task.sleep(for: .milliseconds(5)) } catch {
                state.withLock { $0.stopped += 1 }
                throw error
            }
        }
        state.withLock { $0.finished += 1 }
        return [SaidTie("Tobin Hale", tie, "Mara Voss", quote: "had taught her to swim")]
    }
}

/// Does something once, in the middle of working out.
private final class Meanwhile: FactSource {
    let body = Mutex<(@Sendable () -> Void)?>(nil)
    func facts(in project: Project, about record: StoryRecord) -> ReadFacts {
        body.withLock { body in defer { body = nil }; return body }?()
        return ReadFacts()
    }
}

private struct Known: NameSuggester {
    var fingerprint = "known"
    func suggest(_ request: SuggestionRequest) async throws -> Suggestion {
        Suggestion(names: ["Mara Voss", "Tobin Hale"].filter(request.passage.contains).map { .init($0, .person) })
    }
}

/// Models that cost something: they begin when the author says so, finish what is paid, and lose nothing when they change.
@MainActor @Suite(.serialized)
final class PaidReadingTests {
    private let desk: Desk, sorter = PracticeSorter(PracticeSuggester())
    init() throws { desk = try Desk() }

    private func model(_ ties: PaidTies, line: ModelLine = ModelLine(), state: @escaping @Sendable (LanguageTag) -> ModelState = { _ in .ready }) -> ReadingModel {
        ReadingModel([
            .names: ReadingModel(names: Known(), phrases: sorter),
            .ties: ReadingModel(names: Known(), phrases: sorter, ties: ties, access: ModelAccess(line: line, waitsForAuthor: true, state: state)),
        ])
    }

    private func open(_ model: ReadingModel?, untilRest: Bool = true, source: (any FactSource)? = nil, pace: ReadingPace = .hurried) async throws -> (ProjectSession, BookReader) {
        var ids = IdentityMaker(Dice(5)), project = Project(id: ids.make(), title: "Trial")
        for text in ["Mara Voss came home late. Tobin Hale had taught her to swim.", "Mara Voss waited for Tobin Hale. Nobody else had taught her to swim."] {
            let id = try project.addSection(role: .chapter, ids: &ids)
            try project.setSection(ProjectSection(header: project.sections[id]!.header, scenes: [ProjectScene(id: ids.make(), blocks: [TextBlock(id: ids.make(), text: ExactString(text))])]))
        }
        let session = try desk.open(project), reader = BookReader(session, model: model, source: source, conditions: Weather(), pace: pace)
        if untilRest { try await wait { reader.isAtRest } }
        return (session, reader)
    }

    /// What a model says is asked and not claimed, so it is among the questions.
    private func ties(_ reader: BookReader) -> Set<String> {
        let asked = reader.questions.filter { if case .family = $0.subject { true } else { false } }.map { "\($0.subject)" }.joined()
        return Set(["uncle", "cousin"].filter(asked.contains))
    }

    @Test func nothingIsAskedBeforeTheAuthorSaysSo() async throws {
        let paid = PaidTies(), (session, reader) = try await open(model(paid))
        #expect(paid.seen.asked == 0)
        #expect(Set(reader.reading!.record.entities.map(\.label)).isSuperset(of: ["Mara Voss", "Tobin Hale"]), "What is free is read by itself")
        let waiting = try #require(reader.waitingForAuthor?[.ties])
        #expect(reader.waitingForAuthor?[.names] == nil)
        #expect((waiting.chapters, waiting.questions) == (2, 2))
        #expect(waiting.words >= session.project.wordCount)

        reader.readNow()
        try await wait { reader.isAtRest && reader.waitingForAuthor == nil }
        #expect(paid.seen.asked == 2)
        let chapters = Set(paid.seen.chapters.flatMap(\.self))
        #expect(chapters == Set(session.project.outline.all.map(\.description)))
        #expect(ties(reader) == ["uncle"])

        // One press is for what there was. Later changes wait for the next.
        try session.type("Yes. ", replacing: 0..<0, in: session.project.outline.all[1])
        try await wait { reader.isAtRest && reader.waitingForAuthor?.chapters == 1 }
        #expect(paid.seen.asked == 2)
        await reader.close()
    }

    @Test func whatIsPaidIsFinishedWhileTheyWrite() async throws {
        let paid = PaidTies()
        paid.hold(true)
        let (session, reader) = try await open(model(paid))
        reader.readNow()
        try await wait { paid.seen.asked == 1 }
        // In the other chapter than the one that is asked about, so its words are the same afterwards.
        let asked = try #require(paid.seen.chapters.first?.first), other = try #require(session.project.outline.all.first { $0.description != asked })
        try session.type("Yes. ", replacing: 0..<0, in: other)
        try await wait { reader.isCurrent }
        #expect(paid.seen.asked == 1, "Nobody waits for it, and no second one is asked meanwhile")
        paid.hold(false)
        try await wait { reader.isAtRest && reader.waitingForAuthor == nil }
        let seen = paid.seen
        #expect(seen.asked == 2 && seen.finished == 2 && seen.stopped == 0)
        await reader.close()
    }

    /// A big model may think for minutes, and whoever reaches it knows how long that may be. Given up here, it would be paid,
    /// thrown away, and paid again.
    @Test func aSlowAnswerThatIsPaidIsWaitedFor() async throws {
        let paid = PaidTies(), (_, reader) = try await open(model(paid), pace: .impatient)
        paid.hold(true)
        reader.readNow()
        try await wait { paid.seen.asked == 1 }
        // Longer than any answer from this Mac may take.
        try await Task.sleep(for: ReadingPace.impatient.timePerChapter * 3)
        paid.hold(false)
        try await wait { reader.isAtRest && reader.waitingForAuthor == nil }
        let seen = paid.seen
        #expect(seen.asked == 2 && seen.finished == 2 && seen.stopped == 0)
        #expect(ties(reader) == ["uncle"])
        await reader.close()
    }

    @Test func aSecondModelLeavesTheAnswersOfTheFirst() async throws {
        let first = PaidTies("first"), second = PaidTies("second", tie: "cousin"), (_, reader) = try await open(model(first))
        reader.readNow()
        try await wait { reader.isAtRest && reader.waitingForAuthor == nil }
        reader.use(model(second))
        try await wait { reader.isAtRest && reader.waitingForAuthor?[.ties]?.questions == 2 }
        #expect(ties(reader) == ["uncle"], "It stays until the other one has said something")
        reader.readNow()
        try await wait { reader.isAtRest && reader.waitingForAuthor == nil }
        #expect(ties(reader) == ["cousin"])

        reader.use(model(first))
        try await wait { reader.isAtRest && self.ties(reader) == ["uncle"] }
        #expect(reader.waitingForAuthor == nil)
        #expect((first.seen.asked, second.seen.asked) == (2, 2))
        await reader.close()
    }

    /// It is the same with names and phrases, also after the book was closed.
    @Test func goingBackAsksNothingTwice() async throws {
        let book = try PracticeBook.project(chapters: 2, wordsPerChapter: 400), one = PracticeSuggester(fingerprint: "one"), two = PracticeSuggester(.failing(.refused), after: 3, fingerprint: "two")
        let session = try desk.open(book), reader = BookReader(session, one)
        try await wait { reader.isAtRest }
        let names = reader.reading!.gist, asked = one.asked
        reader.use(.practice(two))
        try await wait { reader.isAtRest && two.asked > 3 }
        let refused = two.asked
        await reader.close()
        await session.close()

        let again = BookReader(try desk.open(book), one)
        try await wait { again.isAtRest }
        #expect(one.asked == asked)
        #expect(again.reading!.gist == names)
        again.use(.practice(two))
        try await wait { again.isAtRest }
        #expect(two.asked == refused, "Not even what it wouldn't read")
        again.use(nil)
        try await wait { again.isAtRest }
        #expect(!again.reading!.record.entities.isEmpty, "Without one, what was found stays")
        await again.close()
    }

    @Test func aStopOfTheOneForTiesSaysNothingAboutNames() async throws {
        let isStopped = Mutex(true), paid = PaidTies()
        let (_, reader) = try await open(model(paid) { _ in isStopped.withLock { $0 } ? .busy : .ready })
        reader.readNow()
        try await wait { reader.without == .ties }
        #expect(reader.reading!.model == .ready)
        #expect(reader.waitingForAuthor == nil && paid.seen.asked == 0, "They said so once, and that holds")
        #expect(await reader.leftForAuthor()?[.ties]?.questions == 2, "And how much is left can be told")
        isStopped.withLock { $0 = false }
        reader.tryAgain()
        try await wait { reader.isAtRest }
        #expect(reader.without == nil && paid.seen.asked == 2)
        await reader.close()
    }

    @Test func theNextQuestionCanBeSeenBefore() async throws {
        let paid = PaidTies(), look = PaidTies(), (_, reader) = try await open(model(paid))
        await reader.showNextQuestion(to: ReadingModel(names: Known(), phrases: sorter, ties: look), for: .ties)
        #expect((look.seen.asked, paid.seen.asked) == (1, 0))
        // Names are read without a word here, so there is nothing to show about them.
        await reader.showNextQuestion(to: ReadingModel(names: Known(), phrases: sorter, ties: look), for: .names)
        #expect(look.seen.asked == 1)
        #expect(reader.waitingForAuthor?[.ties]?.questions == 2)
        await reader.close()
    }

    /// Apple's model is switched off in System Settings, and another one was added for ties.
    @Test func tiesDontWaitForAModelThatIsSwitchedOff() async throws {
        let paid = PaidTies(), off = ReadingModel(names: Known(), phrases: sorter, state: { _ in .switchedOff })
        let (_, reader) = try await open(ReadingModel([.names: off, .ties: model(paid)]), untilRest: false)
        try await wait { reader.waitingForAuthor?[.ties] != nil }
        reader.readNow()
        try await wait { paid.seen.finished == 2 }
        #expect(reader.reading?.model == .switchedOff)
        await reader.close()
    }

    // MARK: The author's last word

    /// Holds the line as another book would, until it is told to go.
    private func hold(_ line: ModelLine) async throws -> (go: () -> Void, done: Task<Void, any Error>) {
        final class Box: Sendable { let isHeld = Mutex(true), isIn = Mutex(false) }
        let box = Box(), task = Task {
            try await line.turn(.reading) {
                box.isIn.withLock { $0 = true }
                while box.isHeld.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(5)) }
            }
        }
        try await wait { box.isIn.withLock { $0 } }
        return ({ box.isHeld.withLock { $0 = false } }, task)
    }

    enum Change: CaseIterable { case pause, close, noModel, anotherModel }

    @Test(arguments: Change.allCases) func whatStandsInLineDoesntGoAfterwards(_ change: Change) async throws {
        let paid = PaidTies(), line = ModelLine(), (_, reader) = try await open(model(paid, line: line)), other = try await hold(line)
        reader.readNow()
        try await wait { line.waiting > 0 }
        switch change {
        case .pause: reader.pause()
        case .close: await reader.close()
        case .noModel: reader.use(nil)
        case .anotherModel: reader.use(model(PaidTies("other")))
        }
        other.go()
        try await other.done.value
        // Behind it in line, so it is done with by then.
        try await line.turn(.reading) {}
        #expect(paid.seen.asked == 0)
        if change == .pause {
            reader.resume()
            try await wait { reader.isAtRest && reader.waitingForAuthor == nil }
            #expect(paid.seen.asked == 2, "It goes on where it was")
        }
        await reader.close()
    }

    @Test func aMindChangedTwiceIsNoStop() async throws {
        let paid = PaidTies(), line = ModelLine(), (_, reader) = try await open(model(paid, line: line)), other = try await hold(line)
        reader.readNow()
        try await wait { line.waiting > 0 }
        reader.pause()
        reader.resume()
        other.go()
        try await wait { reader.isAtRest && reader.waitingForAuthor == nil }
        #expect(paid.seen.asked == 2)
        await reader.close()
    }

    /// It comes while everything is worked out anew, which starts from what was kept before it. It is paid, so it has to stay.
    @Test func anAnswerThatComesWhileTheBookIsWorkedOutIsKept() async throws {
        let paid = PaidTies(), source = Meanwhile(), (_, reader) = try await open(model(paid), source: source)
        paid.hold(true)
        reader.readNow()
        try await wait { paid.seen.asked == 1 }
        source.body.withLock {
            $0 = {
                paid.hold(false)
                while paid.seen.finished == 0 { usleep(1_000) }
            }
        }
        reader.tryAgain()
        try await wait { reader.isAtRest && reader.waitingForAuthor == nil }
        #expect(paid.seen.asked == 2, "Nothing is paid twice")
        await reader.close()
    }

    /// A model on this Mac may have to be loaded first. Apple's doesn't get that long.
    @Test func aSlowModelGetsItsExtraTime() async throws {
        var pace = ReadingPace.hurried
        pace.timePerChapter = .milliseconds(20)
        for (extra, isRead) in [(Duration.seconds(60), true), (.zero, false)] {
            let slow = PaidTies(), ties = ReadingModel(names: nil, phrases: nil, ties: slow, access: ModelAccess(extraTime: extra))
            slow.hold(true)
            let (_, reader) = try await open(ReadingModel([.names: ReadingModel(names: Known(), phrases: sorter), .ties: ties]), untilRest: false, pace: pace)
            try await wait { slow.seen.asked > 0 }
            try await Task.sleep(for: .milliseconds(100))
            #expect((slow.seen.stopped == 0) == isRead)
            slow.hold(false)
            await reader.close()
        }
    }

    // MARK: What the author is shown before

    /// Where nobody is known yet, no ties are open. They will be, after the same yes.
    @Test func tiesOfPeopleNobodyKnowsYetAreCountedBefore() async throws {
        let paid = PaidTies(), access = ModelAccess(waitsForAuthor: true), all = ReadingModel(names: Known(), phrases: sorter, ties: paid, access: access)
        let (session, reader) = try await open(all)
        let waiting = try #require(reader.waitingForAuthor)
        #expect(try #require(waiting[.names]).words >= session.project.wordCount)
        #expect(try #require(waiting[.ties]).words >= session.project.wordCount)
        reader.readNow()
        try await wait { reader.isAtRest && reader.waitingForAuthor == nil }
        #expect(paid.seen.asked == 2)
        await reader.close()
    }
}
