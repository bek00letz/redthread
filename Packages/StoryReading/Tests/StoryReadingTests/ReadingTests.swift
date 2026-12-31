import Foundation
import PracticeBook
import ProjectModel
import ProjectSession
import StoryMemory
import Synchronization
import Testing
@testable import StoryReading

@MainActor @Suite(.serialized)
struct ReadingTests {
    let desk: Desk
    let book: Project

    init() throws {
        desk = try Desk()
        book = try PracticeBook.project(chapters: 4, wordsPerChapter: 300, scenes: 2)
    }

    // MARK: What it says

    @Test func readsABookOnceInFullAndThenOnlyWhatChanged() async throws {
        let session = try desk.open(book), suggester = PracticeSuggester(), reader = BookReader(session, suggester)
        #expect(reader.reading == nil)
        try await wait { reader.reading?.isComplete == true && reader.isCurrent }
        let reading = try #require(reader.reading), asked = suggester.asked
        #expect(reading.model == .ready && reading.record.entities.count > 10 && !reading.facts.facts.isEmpty && !reading.timeline.moments.isEmpty)

        let chapter = book.outline.all[2]
        try session.type("Mara Voss had red hair. ", replacing: 0..<0, in: chapter)
        #expect(!reader.isCurrent)
        try await wait { reader.isCurrent && reader.reading!.isComplete }
        #expect((1...4).contains(suggester.asked - asked))
        #expect(reader.reading!.difference(from: try await readingFromNothing(session.project)).isEmpty)
        await session.close()
    }

    /// Titles, notes, labels and targets are nothing to read.
    @Test func whatIsNoTextStartsNothing() async throws {
        let session = try desk.open(book), reader = BookReader(session, nil)
        try await wait { reader.isCurrent }
        let scene = session.project.sections[book.outline.all[0]]!.scenes[0].id
        try session.setTarget(500, for: .book)
        try session.change("Note") { project, _ in
            try project.updateScene(scene) { $0.note = "Mara Voss is somebody else here." }
            return nil
        }
        #expect(reader.isCurrent)
        await session.close()
    }

    /// Reads while somebody types, deletes, splits, moves, answers and undoes. What is shown is always from one state,
    /// passages always lead to their own words, and in the end it is what a first reading says.
    @Test(arguments: 1...6 as ClosedRange<UInt64>)
    func randomEditingWhileReading(_ seed: UInt64) async throws {
        var dice = Dice(seed)
        let session = try desk.open(book), suggester = PracticeSuggester(.slow(.milliseconds(3)), after: 20)
        let reader = BookReader(session, suggester)
        var checked: Project?, readings = 0
        func check() {
            guard let reading = reader.reading else { return }
            if checked != reading.project {
                checked = reading.project
                readings += 1
                #expect(reading.everyPassage.allSatisfy(reading.project.stillReads))
                #expect(Set(reading.order) == Set(reading.record.entities.map(\.id)) && reading.order.count == Set(reading.order).count)
            }
            for passage in reading.everyPassage.shuffled(using: &dice).prefix(40) {
                let place = reader.place(of: passage)
                if let now = place.passage {
                    #expect(session.project.stillReads(now) && now.quote == passage.quote)
                    #expect(session.project.sections[place.section!]!.everyBlock.contains { $0.id == now.block })
                }
                // Nothing happened to this paragraph, so nothing may be said to have.
                if session.project.passage(in: passage.block, 0..<Int.max)?.quote == reading.project.passage(in: passage.block, 0..<Int.max)?.quote {
                    #expect(place.passage == passage && !place.isBeingReadAgain)
                }
            }
        }
        for step in 1...60 {
            try change(session, reader, &dice)
            check()
            // Now and then the author stops to think.
            if step.isMultiple(of: 15) { try await wait { reader.isCurrent } }
            if Int.random(in: 0..<4, using: &dice) == 0 { try await Task.sleep(for: .milliseconds(Int.random(in: 0...150, using: &dice))) }
            check()
        }
        try await wait { reader.isCurrent && reader.reading!.isComplete }
        check()
        #expect(readings > 2)
        #expect(reader.reading!.difference(from: try await readingFromNothing(session.project)).isEmpty)
        await session.close()
    }

    private func change(_ session: ProjectSession, _ reader: BookReader, _ dice: inout Dice) throws {
        let id = session.project.outline.all.randomElement(using: &dice)!, length = session.project.sections[id]!.length - 1
        let at = Int.random(in: 0...length, using: &dice), to = min(length, at + Int.random(in: 0...60, using: &dice))
        switch Int.random(in: 0..<12, using: &dice) {
        case 0...3: try session.type(["Oskar", " and Vell, ", ". Greta Holm had grey hair. ", "x"].randomElement(using: &dice)!, replacing: at..<at, in: id)
        case 4, 5: try session.type("", replacing: at..<to, in: id)
        case 6: try session.change("Return") { project, ids in try project.splitBlock(at: at, in: id, ids: &ids); return nil }
        case 7: session.undo()
        case 8: session.redo()
        case 9:
            try session.change("Move") { project, ids in
                let cut = try project.cut(at..<to, in: id, ids: &ids), other = project.outline.all[0]
                try project.paste(cut, replacing: 0..<0, in: other, ids: &ids)
                return nil
            }
        case 10: try session.change("Move") { project, _ in try project.moveSection(id, to: .body, at: 0); return nil }
        default:
            guard let question = reader.questions.randomElement(using: &dice), let reply = question.replies.randomElement(using: &dice) else { return }
            do {
                try reader.answer(question, reply)
                #expect(!reader.questions.contains { $0.id == question.id })
            } catch AnswerProblem.wordsChanged {}
        }
    }

    // MARK: Models that behave badly

    @Test func goesOnWithoutAModelAndSaysWhy() async throws {
        let states: [ModelState] = [.none, .notOnThisMac, .switchedOff, .downloading, .busy, .notAnswering]
        for state in states {
            let desk = try Desk(), session = try desk.open(book), suggester = PracticeSuggester()
            let reader = BookReader(session, model: state == .none ? nil : .practice(suggester) { _ in state }, conditions: Weather(), pace: .hurried)
            try await wait { reader.isCurrent }
            try await Task.sleep(for: .milliseconds(60))
            let reading = try #require(reader.reading)
            #expect(reading.model == state && suggester.asked == 0 && reader.progress == nil)
            // Dates need no names. The rest is said to be missing.
            #expect(!reading.timeline.moments.isEmpty && !reading.isComplete && reading.gaps.allSatisfy { $0.reason == .notYet })
            // Plain rules speak only where no model will.
            #expect(reading.record.entities.isEmpty == [.busy, .notAnswering].contains(state), "\(state)")
            await session.close()
        }
    }

    @Test func aModelThatArrivesLaterIsUsed() async throws {
        let session = try desk.open(book), suggester = PracticeSuggester(), weather = Weather(), isThere = Weather(.hot)
        let model = ReadingModel.practice(suggester) { _ in isThere.waiting == nil ? .ready : .downloading }
        let reader = BookReader(session, model: model, conditions: weather, pace: .hurried)
        try await wait { reader.reading?.model == .downloading }
        isThere.turn(nil)
        try await wait { reader.reading?.isComplete == true }
        #expect(reader.reading?.model == .ready)
        await session.close()
    }

    /// Knows every other name of the test below, and takes its time.
    private struct Halfway: NameSuggester {
        static let names = ["Tobin", "Ysmay", "Corrin", "Pell", "Oskar", "Lizzie", "Anselm", "Greta", "Viktor", "Nadia", "Hugo", "Winnie"]
        static let known = Set(names.enumerated().filter { $0.offset.isMultiple(of: 2) }.map(\.element))
        let fingerprint = "halfway"
        func suggest(_ request: SuggestionRequest) async throws -> Suggestion {
            try await Task.sleep(for: .milliseconds(40))
            return Suggestion(names: Self.known.sorted().filter { request.passage.contains($0) }.map { .init($0, .person) })
        }
    }

    /// Switched off, or fetched anew, and back again while it reads. Whoever is shown stays, unless the model has read all of them and says no.
    @Test(arguments: [ModelState.switchedOff, .downloading])
    func noNameComesAndGoes(_ without: ModelState) async throws {
        var ids = IdentityMaker(Dice(3)), project = Project(id: ids.make(), title: "Trial")
        for (number, name) in Halfway.names.enumerated() {
            let id = try project.addSection(role: .chapter, ids: &ids), earlier = Halfway.names[max(0, number - 3)]
            try project.type("“No,” said \(name). They all liked \(name). “Yes,” said \(earlier).", replacing: 0..<0, in: id, ids: &ids)
        }
        let power = Weather()
        let model = ReadingModel(names: Halfway(), phrases: PracticeSorter(PracticeSuggester())) { _ in power.waiting == nil ? .ready : without }
        // On a busy Mac an answer may take longer than the other tests allow, and what fails twice is left for the next launch.
        var pace = ReadingPace.hurried
        (pace.limits.timePerPiece, pace.timePerPhrase) = (.seconds(20), .seconds(20))
        let session = try desk.open(project), reader = BookReader(session, model: model, conditions: Weather(), pace: pace)
        var shown: Set<String> = [], gone: Set<String> = [], back: Set<String> = [], tooEarly: Set<String> = [], isOff = false
        let watcher = NSObject()
        reader.observe(watcher) { change in
            guard change == .reading, let reading = reader.reading else { return }
            let now = Set(reading.record.entities.flatMap { $0.names.map(\.text) })
            // Until it is switched off, nobody is shown whom the model doesn't know.
            if !isOff { #expect(now.isSubset(of: Halfway.known)) }
            let unread = reading.gaps.flatMap(\.blocks).compactMap { reading.project.passage(in: $0, 0..<Int.max)?.quote.string }
            for name in shown.subtracting(now) {
                gone.insert(name)
                if unread.contains(where: { $0.contains(name) }) { tooEarly.insert(name) }
            }
            back.formUnion(gone.intersection(now))
            shown = now
        }
        try await wait { !shown.isEmpty }
        isOff = true
        power.turn(.hot)
        try await wait { reader.reading?.model == without && !shown.isSubset(of: Halfway.known) }
        #expect(!reader.reading!.isComplete)
        power.turn(nil)
        try await wait { reader.reading?.isComplete == true && reader.isAtRest }
        #expect(shown == Halfway.known && !gone.isEmpty)
        #expect(back.isEmpty && tooEarly.isEmpty, "\(back) \(tooEarly)")
        await session.close()
    }

    /// Knows nobody, and fails at every passage with this word until it is well again.
    private final class Stumbling: NameSuggester {
        let fingerprint = "stumbling", word: String
        private let state = Mutex<(isWell: Bool, failures: [ContinuousClock.Instant])>((false, []))
        init(at word: String) { self.word = word }
        var failures: [ContinuousClock.Instant] { state.withLock { $0.failures } }
        func recover() { state.withLock { $0.isWell = true } }
        func suggest(_ request: SuggestionRequest) async throws -> Suggestion {
            let fails = state.withLock { state in
                if state.isWell || !request.passage.contains(word) { return false }
                state.failures.append(.now)
                return true
            }
            if fails { throw SuggesterProblem.failed }
            return Suggestion(names: [])
        }
    }

    private func story(_ names: [String]) throws -> Project {
        var ids = IdentityMaker(Dice(5)), project = Project(id: ids.make(), title: "Trial")
        for name in names {
            let id = try project.addSection(role: .chapter, ids: &ids)
            try project.type("“No,” said \(name). They all liked \(name).", replacing: 0..<0, in: id, ids: &ids)
        }
        return project
    }

    @Test func whereItFailedTwiceTheRulesSpeakUntilTheNextLaunch() async throws {
        let project = try story(["Ysmay", "Tobin", "Corrin"]), stumbling = Stumbling(at: "Tobin")
        let model = ReadingModel(names: stumbling, phrases: PracticeSorter(PracticeSuggester())) { _ in .ready }
        // Long limits, so that nothing fails but what should.
        var pace = ReadingPace.hurried
        (pace.limits.timePerPiece, pace.timePerPhrase) = (.seconds(20), .seconds(20))
        func names(_ reader: BookReader) -> Set<String> { Set(reader.reading?.record.entities.flatMap { $0.names.map(\.text) } ?? []) }

        let session = try desk.open(project), reader = BookReader(session, model: model, conditions: Weather(), pace: pace)
        let watcher = NSObject()
        reader.observe(watcher) { _ in
            // Once is not enough, and nobody else is shown.
            if !names(reader).isEmpty { #expect(names(reader) == ["Tobin"] && stumbling.failures.count == 2) }
        }
        try await wait { reader.isAtRest }
        #expect(names(reader) == ["Tobin"] && stumbling.failures.count == 2)
        #expect(reader.reading?.gaps.map(\.reason) == [.notYet])
        await session.close()

        // It is asked again after a new start. Shown until then, and gone once the model has read it and says no.
        stumbling.recover()
        let again = BookReader(try desk.open(project), model: model, conditions: Weather(), pace: pace)
        try await wait { again.reading != nil }
        #expect(names(again) == ["Tobin"] || again.reading?.isComplete == true)
        try await wait { again.reading?.isComplete == true && again.isAtRest }
        #expect(names(again).isEmpty)
        await again.close()
    }

    /// One that only ever fails gets two tries at each passage, with a rest after every third failure. Then the rules have it all.
    @Test func aModelThatOnlyFailsLeavesTheBookToTheRules() async throws {
        let people = ["Ysmay", "Tobin", "Corrin", "Pell", "Oskar"], project = try story(people), stumbling = Stumbling(at: "said")
        let model = ReadingModel(names: stumbling, phrases: PracticeSorter(PracticeSuggester(.failing(.failed)))) { _ in .ready }
        let session = try desk.open(project), pace = ReadingPace.hurried
        let reader = BookReader(session, model: model, conditions: Weather(), pace: pace)
        try await wait { reader.isAtRest }
        #expect(Set(reader.reading!.record.entities.map(\.label)) == Set(people) && reader.reading!.gaps.count == people.count)
        let failures = stumbling.failures
        #expect(failures.count == people.count * 2)
        for (first, fourth) in zip(failures, failures.dropFirst(3)) { #expect(first.duration(to: fourth) >= pace.retry) }
        await session.close()
    }

    @Test func aLanguageTheModelDoesNotKnowIsSaidAndNotAskedAbout() async throws {
        let session = try desk.open(book), suggester = PracticeSuggester()
        let reader = BookReader(session, model: .practice(suggester) { .unknownLanguage($0) }, conditions: Weather(), pace: .hurried)
        try await wait { reader.reading?.gaps.allSatisfy { $0.reason == .unknownLanguage("en") } == true }
        #expect(suggester.asked == 0 && reader.reading?.model == .unknownLanguage("en") && !reader.reading!.gaps.isEmpty)
        await session.close()
    }

    @Test(arguments: [PracticeSuggester.Mood.failing(.failed), .failing(.tooSlow), .failing(.unavailable), .stuck])
    func aModelThatStopsHalfwayKeepsWhatItSaidAndGoesOnLater(_ mood: PracticeSuggester.Mood) async throws {
        let session = try desk.open(book), suggester = PracticeSuggester(mood, after: 5), reader = BookReader(session, suggester)
        let expected: ModelState = mood == .failing(.unavailable) ? .busy : .notAnswering
        try await wait { reader.reading?.model == expected && !reader.reading!.record.entities.isEmpty }
        #expect(!reader.reading!.isComplete)
        suggester.recover()
        let gaps = reader.reading!.gaps.count
        try await wait { reader.reading?.model == .ready && reader.reading!.gaps.count < gaps }
        // Nothing hangs on a question that failed. What failed twice waits for the next launch.
        await session.close()
        let again = BookReader(try desk.open(book), suggester)
        try await wait { again.reading?.isComplete == true }
        #expect(again.reading!.difference(from: try await readingFromNothing(book)).isEmpty)
        await again.close()
    }

    @Test(arguments: [PracticeSuggester.Mood.failing(.refused), .failing(.unreadable)])
    func whatItRefusesIsNotAskedTwice(_ mood: PracticeSuggester.Mood) async throws {
        let session = try desk.open(book), suggester = PracticeSuggester(mood, after: 3), reader = BookReader(session, suggester)
        try await wait { reader.isAtRest }
        #expect(!reader.reading!.gaps.isEmpty && reader.reading!.gaps.allSatisfy { $0.reason == .refused })
        #expect(reader.reading?.model == .ready)
        await session.close()
        let asked = suggester.asked, again = BookReader(try desk.open(book), suggester)
        try await wait { again.isAtRest }
        #expect(suggester.asked == asked && !again.reading!.gaps.isEmpty)
        await again.close()
    }

    @Test func strangeAnswersPutNobodyInTheBook() async throws {
        let session = try desk.open(book), reader = BookReader(session, PracticeSuggester(.strange))
        try await wait { reader.reading?.isComplete == true }
        let reading = reader.reading!
        #expect(!reading.record.entities.contains { $0.label.contains("Nobody") || $0.label.count > 80 })
        #expect(reading.everyPassage.allSatisfy(reading.project.stillReads))
        await session.close()
        // Nor their words, which may be the author's, on the disk.
        #expect(!(try written()).contains("I am sorry"))
    }

    // MARK: Quitting

    @Test func goesOnWhereItStopped() async throws {
        let full = PracticeSuggester(), expected = try await readingFromNothing(book, full)
        // Some launches end before anything is worked out, others well after. How long that takes depends on the Mac.
        let clock = ContinuousClock.now
        _ = try await readingFromNothing(book, nil)
        let most = clock.duration(to: .now) * 4
        var dice = Dice(5), asked = 0, launches = 0, reading: BookReading?
        while reading == nil {
            launches += 1
            let session = try desk.open(book), suggester = PracticeSuggester(.slow(.milliseconds(15)))
            let reader = BookReader(session, suggester)
            try await Task.sleep(for: most * Double.random(in: 0...1, using: &dice))
            // Sometimes it closes, and sometimes the power fails.
            if Bool.random(using: &dice) { await session.close() } else { await reader.stop() }
            asked += suggester.asked
            if reader.reading?.isComplete == true { reading = reader.reading }
            try #require(launches < 200)
        }
        #expect(reading!.difference(from: expected).isEmpty)
        #expect(launches > 2)
        // Each time the question under way is lost, and after a power cut what wasn't written yet.
        #expect(asked <= full.asked + launches * 8)
    }

    /// A crash loses at most what was answered since the last save, and saves come often enough.
    @Test func aCrashLosesOnlyTheLastAnswers() async throws {
        let session = try desk.open(book), suggester = PracticeSuggester(.slow(.milliseconds(15))), reader = BookReader(session, suggester)
        try await wait { suggester.asked >= 12 }
        await reader.stop()
        let asked = suggester.asked, again = BookReader(try desk.open(book), suggester)
        try await wait { again.isAtRest }
        let full = PracticeSuggester()
        _ = try await readingFromNothing(book, full)
        #expect(suggester.asked - asked < full.asked && suggester.asked <= full.asked + 8)
        await again.close()
    }

    @Test func closingDoesNotWaitForTheModel() async throws {
        let session = try desk.open(book), suggester = PracticeSuggester(.stuck)
        var pace = ReadingPace.hurried
        pace.limits.timePerPiece = .seconds(30)
        let reader = BookReader(session, suggester, pace: pace)
        try await wait { suggester.asked > 0 }
        let start = ContinuousClock.now
        await session.close()
        #expect(start.duration(to: .now) < .seconds(1))
        #expect(reader.reading != nil)
    }

    // MARK: The file on this Mac

    private var place: URL { desk.folders.reading(book.id) }
    private func written() throws -> String { String(decoding: try Data(contentsOf: place), as: UTF8.self) }

    @Test func aFileThatCannotBeUsedIsReadAgain() async throws {
        let session = try desk.open(book), reader = BookReader(session, PracticeSuggester())
        try await wait { reader.reading?.isComplete == true }
        await session.close()
        let good = try written()
        for bad in ["", "nonsense", String(good.dropLast(40)), good.replacing("\"version\":1", with: "\"version\":0"), good.replacing(book.id.description, with: UUID().uuidString.lowercased())] {
            #expect(bad != good)
            try Data(bad.utf8).write(to: place)
            let session = try desk.open(book), suggester = PracticeSuggester(), again = BookReader(session, suggester)
            try await wait { again.reading?.isComplete == true }
            #expect(suggester.asked > 0 && again.reading!.gist == reader.reading!.gist)
            await session.close()
            #expect(try written().count == good.count)
        }
    }

    @Test func holdsNamesAndNoSentences() async throws {
        let session = try desk.open(book), reader = BookReader(session, PracticeSuggester())
        try await wait { reader.reading?.isComplete == true }
        await session.close()
        let text = try written(), names = Set(PracticeBook.names.flatMap { $0.split(separator: " ").map(String.init) })
        for block in book.sections.values.flatMap(\.everyBlock) {
            let words = block.plainText.split { !$0.isLetter }.map(String.init)
            // Three words in a row that are not all names.
            for start in words.indices.dropLast(2) where !words[start..<(start + 3)].allSatisfy(names.contains) {
                #expect(!text.contains(words[start..<(start + 3)].joined(separator: " ")))
            }
        }
    }

    @Test func goesWithAProjectThatIsThrownAway() async throws {
        var ids = IdentityMaker()
        let session = ProjectSession(try OpenedProject.new(folders: desk.folders, language: "en", ids: &ids))
        let id = session.project.id, reader = BookReader(session, PracticeSuggester())
        try session.type("Mara Voss walked down to Vell.", replacing: 0..<0, in: session.project.outline.all[0])
        try await wait { reader.isAtRest }
        #expect(FileManager.default.fileExists(atPath: desk.folders.reading(id).path))
        await session.close(discarding: true)
        #expect(!FileManager.default.fileExists(atPath: desk.folders.reading(id).path))
    }

    // MARK: Good and bad moments

    @Test(arguments: [Waiting.lowBattery, .lowPowerMode, .hot])
    func waitsForABetterMoment(_ waiting: Waiting) async throws {
        var pace = ReadingPace.hurried
        pace.worthProgress = .seconds(1)
        let session = try desk.open(book), suggester = PracticeSuggester(), weather = Weather(waiting)
        let reader = BookReader(session, suggester, weather, pace: pace)
        try await wait { reader.progress?.waiting == waiting }
        #expect(suggester.asked == 0 && reader.reading != nil)
        weather.turn(nil)
        try await wait { reader.reading?.isComplete == true && reader.progress == nil }
        await session.close()
    }

    @Test func showsHowFarItIsOnlyWhenItTakesLongAndNeverGoesBack() async throws {
        var pace = ReadingPace.hurried
        pace.beforeProgress = .milliseconds(20)
        pace.worthProgress = .milliseconds(40)
        let session = try desk.open(book), suggester = PracticeSuggester(.slow(.milliseconds(5)))
        let reader = BookReader(session, suggester, pace: pace)
        var seen: [Double] = []
        let listener = NSObject()
        reader.observe(listener) { if $0 == .progress, let progress = reader.progress { seen.append(progress.fraction) } }
        try await wait { reader.reading?.isComplete == true && reader.progress == nil }
        #expect(seen.count > 3)
        #expect(seen == seen.sorted() && seen.allSatisfy { (0...1).contains($0) })
        seen = []
        try session.type("Tobin Hale came back. ", replacing: 0..<0, in: book.outline.all[1])
        try await wait { reader.isCurrent && reader.reading!.isComplete }
        #expect(seen.isEmpty)
        await session.close()
    }

    @Test func aPauseHoldsUntilTheAuthorGoesOn() async throws {
        let session = try desk.open(book), suggester = PracticeSuggester(.slow(.milliseconds(10))), reader = BookReader(session, suggester)
        try await wait { suggester.asked > 2 }
        reader.pause()
        try await wait { reader.isCurrent }
        try await Task.sleep(for: .milliseconds(40))
        let asked = suggester.asked
        try session.type("Tobin Hale came back. ", replacing: 0..<0, in: book.outline.all[1])
        try await wait { reader.isCurrent }
        try await Task.sleep(for: .milliseconds(80))
        #expect(suggester.asked == asked && reader.isPaused)
        await session.close()

        let again = BookReader(try desk.open(book), suggester)
        try await wait { again.isPaused }
        #expect(suggester.asked == asked)
        again.resume()
        try await wait { again.reading?.isComplete == true }
        await again.close()
    }

    @Test func theChapterTheAuthorIsInComesFirst() async throws {
        let session = try desk.open(book), here = book.outline.all[2]
        session.memory.place = WritingPlace(section: here, caret: .init(block: session.project.sections[here]!.blocks[0].id, offset: 0))
        let reader = BookReader(session, PracticeSuggester(.failing(.unavailable), after: 1))
        try await wait { reader.reading?.record.entities.isEmpty == false }
        #expect(reader.reading!.record.entities.flatMap(\.mentions).first { $0.section == here } != nil)
        #expect(reader.reading!.gaps.count { $0.section == here } < reader.reading!.gaps.count { $0.section == book.outline.all[1] } + 1)
        await session.close()
    }
}
