import Foundation
import LanguageModels
import ProjectModel
import StoryFacts
import StoryMemory
import StoryTime

/// How far the model is with a book it doesn't know yet.
public struct ReadingProgress: Hashable, Sendable {
    /// Between 0 and 1. Never goes back while it shows.
    public var fraction: Double
    /// How many chapters have been read in full, of how many.
    public var sectionsRead: Int
    public var sections: Int
    /// A guess from how long the questions took so far.
    public var timeLeft: Duration
    /// Set while nothing is read, with the reason.
    public var waiting: Waiting?
}

/// What a model would be asked that waits for the author to say so.
public struct ReadingAmount: Hashable, Sendable {
    public var chapters: Int
    /// How many words would leave this Mac, or be paid for. Counted as whoever sends them does.
    public var words: Int
    public var questions: Int
    /// About how much a model has to read for them, with the instructions that go along with each.
    public var tokens: Int

    public init(chapters: Int, words: Int, questions: Int, tokens: Int) {
        (self.chapters, self.words, self.questions, self.tokens) = (chapters, words, questions, tokens)
    }
}

/// The same for each job, because each may have a model of its own.
public struct ReadingAmounts: Hashable, Sendable {
    private var each: [ReadingJob: ReadingAmount]
    /// In how many chapters anything waits.
    public var chapters: Int

    public init(_ each: [ReadingJob: ReadingAmount], chapters: Int) { (self.each, self.chapters) = (each, chapters) }

    public subscript(job: ReadingJob) -> ReadingAmount? { each[job] }
    public var words: Int { each.values.reduce(0) { $0 + $1.words } }
}

/// Does the reading, away from the main thread.
///
/// The two halves are apart. *Working out* is plain code: it takes everything known and makes one result from one state
/// of the text. *Asking* puts one question at a time to the model and only fills the file with answers. So being
/// stopped between two questions, or in the middle of one, costs that question and nothing else.
actor ReadingWorker {
    /// What came of asking one question.
    enum Step: Hashable, Sendable {
        /// It says nothing about the models for other jobs.
        case answered(ReadingJob)
        /// This one was not answered. There are others.
        case passed(ReadingJob)
        /// Enough is new to work out another result.
        case workOut
        case done
        case wait(Waiting)
        /// Nothing can be asked just now, or ever.
        /// - Parameter job: only the model for this. Who is in the book depends on the one for names alone.
        case without(ModelState, ReadingJob)
        case stopped
    }

    private enum Question: Sendable {
        case names(OpenPassage), kind(OpenPhrase), ties(OpenTies), facts(OpenFacts)

        var id: String {
            switch self { case .names(let open): open.id; case .kind(let open): open.id; case .ties(let open): open.id; case .facts(let open): open.id }
        }
        /// More than one if several passages are asked about together. What a model says about a question is kept for each.
        var ids: [String] { if case .names(let open) = self { open.each.map(\.id) } else { [id] } }
        var language: LanguageTag {
            switch self {
            case .names(let open): open.request.language
            case .kind(let open): open.question.language
            case .ties(let open): open.question.language
            case .facts(let open): open.question.language
            }
        }
        var section: SectionID {
            switch self { case .names(let open): open.section; case .kind(let open): open.section; case .ties(let open): open.section; case .facts(let open): open.section }
        }
        /// Whose model is asked.
        var job: ReadingJob { switch self { case .names, .kind: .names; case .ties: .ties; case .facts: .facts } }
    }

    /// How many questions, how many words of the book go with them, and how much a model reads in all.
    private struct Amount {
        var questions = 0, words = 0, tokens = 0

        init(_ asked: [ModelQuestion]?) {
            for question in asked ?? [] {
                questions += 1
                words += Asking.words(in: question.text)
                tokens += question.tokensToRead
            }
        }

        static func += (sum: inout Amount, one: Amount) { (sum.questions, sum.words, sum.tokens) = (sum.questions + one.questions, sum.words + one.words, sum.tokens + one.tokens) }
    }

    private let model: ReadingModel?
    nonisolated let gate: Gate
    private let conditions: any ReadingConditions
    private let pace: ReadingPace
    private let file: ReadingFile
    private let memory: MemoryReader
    private let facts: FactReader
    private let source: (any FactSource)?

    private var last: BookReading?
    private var lastTime: TimeReading?
    /// What is still shown while the next one is on its way. Kept until then, so it is never taken apart on the main thread.
    private var shown: BookReading?

    /// What is still to be asked, by section, names before phrases.
    private var open: [SectionID: ArraySlice<OpenPassage>] = [:]
    private var openPhrases: [SectionID: ArraySlice<OpenPhrase>] = [:]
    /// What is asked about whole chapters. It comes last, because every new name would change the question.
    private var openChapters: [SectionID: [Question]] = [:]
    /// Something was answered since the last result that may change who is in the book.
    private var isUnsettled = false
    private var sections: [SectionID] = []
    /// Sections with new names since the last result. Their phrases may be others by now.
    private var renewed: Set<SectionID> = []
    private var cost = Duration.zero, askedSince = Duration.zero, isNew = false
    /// Questions that failed, and how often. After the second time they wait for the next launch.
    private var failed: [String: Int] = [:]
    private var failuresInARow = 0
    /// Passages the model wouldn't read together with their neighbours. Each is asked about by itself.
    private var apart: Set<OpenPassage.ID> = []
    /// Too many of them, and a result comes before the rest that is due.
    private var needsRest = false
    private var trouble: [ReadingJob: ModelState] = [:]
    /// The author said that it may begin. Holds until everything was asked.
    private var isStarted = false
    /// A question that is finished whatever the author does meanwhile.
    private var flight: (question: Question, task: Task<Duration, any Error>)?
    private var isTurned = false
    /// What goes with each of them. Counting takes a while in a long book.
    private var amounts: [String: Amount] = [:]
    private var saved = ContinuousClock.now

    /// How long questions of each sort take, in seconds. The first values are what Apple's model needed.
    private var timePerPassage = RunningMean(5), timePerPhrase = RunningMean(0.7), timePerPart: [ReadingJob: RunningMean] = [:]
    private var asked = Duration.zero, fraction = 0.0, isShowingProgress = false

    /// Answers that came while a result is worked out. It began with what was kept before them, and would write over them.
    private var meanwhile: [@Sendable (inout StoredReading) -> Void]?

    init(model: ReadingModel?, secondOpinion: (any SecondOpinion)?, source: (any FactSource)?, conditions: any ReadingConditions, pace: ReadingPace, file: ReadingFile, gate: Gate) {
        self.model = model
        self.gate = gate
        self.conditions = conditions
        self.pace = pace
        self.file = file
        self.source = source
        memory = MemoryReader(suggester: model?.names, secondOpinion: secondOpinion, limits: pace.limits)
        facts = FactReader(sorter: model?.phrases, ties: model?.ties, facts: model?.facts)
    }

    // MARK: Working out

    /// How long to hold back beyond the usual pause. A long book costs more to work out, and passages follow their words
    /// meanwhile, so there is no hurry. Much less so when the Mac has to save.
    var rest: Duration { conditions.waiting == nil ? min(cost * 2, pace.pause * 2) : pace.retry / 2 }

    /// Everything that can be known now about this state of the project. Nil if it was stopped before the end.
    func workOut(_ project: Project) async -> BookReading? {
        let clock = ContinuousClock.now
        if !isTurned {
            let askers = askers
            file.change { $0.turn(to: askers) }
            isTurned = true
        }
        let stored = file.stored
        meanwhile = []
        defer { meanwhile = nil }
        let who = await memory.read(project, answers: project.authorAnswers, cache: stored.memory, isAsking: false, apart: apart.union(stored.setAside.keys))
        if Task.isCancelled { return nil }
        let time = TimeReader().read(project, record: who.record, previous: lastTime)
        let timeline = Timeline(time, answers: project.timeAnswers(who.record))
        if Task.isCancelled { return nil }
        let what = await facts.read(
            project, record: who.record, timeline: timeline, read: source?.facts(in: project, about: who.record) ?? ReadFacts(),
            answers: project.factAnswers(who.record), telling: project.tellingAnswers(who.record), cache: stored.facts, ties: stored.ties, saidFacts: stored.said, previous: last?.facts, isAsking: false
        )
        if Task.isCancelled { return nil }

        let current = Set(who.open.flatMap { [$0.id] + $0.each.map(\.id) } + what.open.map(\.id) + what.openTies.map(\.id) + what.openFacts.map(\.id))
        file.change { [meanwhile] stored in
            stored.memory = who.cache
            stored.facts = what.cache
            stored.ties = what.tieCache
            stored.said = what.saidFacts
            for keep in meanwhile ?? [] { keep(&stored) }
            stored.setAside = stored.setAside.filter { current.contains($0.key) }
        }
        let setAside = file.stored.setAside
        failed = failed.filter { current.contains($0.key) }
        amounts = amounts.filter { current.contains($0.key) }
        func isLeft(_ id: String) -> Bool { setAside[id] == nil && !Self.isGivenUp(failed[id]) }
        // Without a model for it nobody can be asked, however much is open.
        open = model?.names == nil ? [:] : Dictionary(grouping: who.open.filter { isLeft($0.id) }, by: \.section).mapValues { $0[...] }
        openPhrases = model?.phrases == nil ? [:] : Dictionary(grouping: what.open.filter { isLeft($0.id) }, by: \.section).mapValues { $0[...] }
        openChapters = Dictionary(grouping: (what.openTies.map(Question.ties) + what.openFacts.map(Question.facts)).filter { isLeft($0.id) }, by: \.section)
        sections = project.outline.all.filter { project.sections[$0] != nil }
        (renewed, askedSince, isNew, isUnsettled) = ([], .zero, false, false)

        let result = BookReading(
            project, memory: who, time: time, timeline: timeline, facts: what, setAside: setAside, model: modelState(project.language), after: last
        )
        (shown, last, lastTime) = (last, result, time)
        cost = clock.duration(to: .now)
        return result
    }

    private func modelState(_ language: LanguageTag) -> ModelState {
        guard let model, model.names != nil else { return .none }
        let state = model.access(for: .names).state(language)
        return state == .ready ? trouble[.names] ?? .ready : state
    }

    private var askers: StoredReading.Askers {
        .init(names: model?.names?.fingerprint, phrases: model?.phrases?.fingerprint, ties: model?.ties?.fingerprint, facts: model?.facts?.fingerprint)
    }

    private func access(_ question: Question) -> ModelAccess? { model?.access(for: question.job) }
    private func mayAsk(for job: ReadingJob) -> Bool { isStarted || !(model?.access(for: job).waitsForAuthor ?? true) }

    /// The author says that it may begin.
    func begin() { isStarted = true }

    /// What waits for the author. Nil if nothing does.
    var waitingForAuthor: ReadingAmounts? { isStarted ? nil : leftForAuthor }

    /// What only the author can let go on, also when they did already and it isn't done.
    var leftForAuthor: ReadingAmounts? {
        var all: [ReadingJob: [SectionID: Amount]] = [:]
        for question in everythingOpen where access(question)?.waitsForAuthor ?? false {
            all[question.job, default: [:]][question.section, default: Amount(nil)] += amount(question)
        }
        // Where it isn't known yet who is there, nobody can be asked about them. That comes as soon as it is, after the same yes, so
        // it has to be in what the author sees before.
        for (section, passages) in open {
            guard let request = passages.first?.request, let model else { continue }
            // So do the short phrases about everybody who is found.
            if model.access(for: .names).waitsForAuthor, let phrases = model.phrases {
                let words = passages.reduce(0) { $0 + Asking.words(in: $1.request.passage) }, known = openPhrases[section]?.count ?? 0
                let one = Amount(phrases.questions(for: PhraseQuestion(phrase: "had a plan", about: .person, language: request.language)))
                for _ in known..<max(known, words / Self.wordsPerPhrase) { all[.names, default: [:]][section, default: Amount(nil)] += one }
            }
            func whole(_ job: ReadingJob, _ questions: (String) -> [ModelQuestion]?) {
                guard model.access(for: job).waitsForAuthor, let asked = questions(passages.map(\.request.passage).joined(separator: "\n")) else { return }
                let guess = Amount(asked), known = all[job]?[section]
                if known.map({ $0.words < guess.words }) ?? true { all[job, default: [:]][section] = guess }
            }
            whole(.ties) { model.ties?.questions(for: TieQuestion(passage: $0, people: [], language: request.language)) }
            whole(.facts) { model.facts?.questions(for: FactQuestion(passage: $0, people: [], places: [], language: request.language)) }
        }
        let chapters = Set(all.values.flatMap(\.keys)).count
        return chapters == 0 ? nil : ReadingAmounts(all.mapValues { sections in
            let sum = sections.values.reduce(into: Amount(nil)) { $0 += $1 }
            return ReadingAmount(chapters: sections.count, words: sum.words, questions: sum.questions, tokens: sum.tokens)
        }, chapters: chapters)
    }

    /// In how many words of a book there is a phrase to ask about. In a novel it was 500, and a short chapter full of new people
    /// has more.
    private static let wordsPerPhrase = 200

    /// Whoever asks says what they send, so what the author is shown can't be something else.
    private func amount(_ question: Question) -> Amount {
        if let known = amounts[question.id] { return known }
        let asked: [ModelQuestion]? = switch question {
        case .names(let open): model?.names?.questions(for: open.request)
        case .kind(let open): model?.phrases?.questions(for: open.question)
        case .ties(let open): model?.ties?.questions(for: open.question)
        case .facts(let open): model?.facts?.questions(for: open.question)
        }
        let new = Amount(asked)
        amounts[question.id] = new
        return new
    }

    private var everythingOpen: [Question] {
        sections.flatMap { section in
            (open[section] ?? []).map(Question.names) + (openPhrases[section] ?? []).map(Question.kind) + (openChapters[section] ?? [])
        }
    }

    /// Puts what would be asked next to another model, which only looks at it. Nothing of its answer is kept.
    func show(to other: ReadingModel, for job: ReadingJob) async {
        switch everythingOpen.first(where: { $0.job == job && access($0)?.waitsForAuthor ?? false }) {
        case .names(let open): _ = try? await other.names?.suggest(open.request)
        case .kind(let open): _ = try? await other.phrases?.sort(open.question)
        case .ties(let open): _ = try? await other.ties?.ties(in: open.question)
        case .facts(let open): _ = try? await other.facts?.facts(in: open.question)
        case nil: break
        }
    }

    /// What failed twice waits for the next launch.
    private static func isGivenUp(_ failures: Int?) -> Bool { failures ?? 0 >= 2 }

    // MARK: Asking

    /// Puts the next question to the model, the ones nearest to where the author is first.
    func ask(near place: SectionID?) async -> Step {
        guard model != nil else { return .without(.none, .names) }
        if let flight { return await land(flight.question, flight.task) }
        guard let question = next(near: place).map({ insteadOfWaiting($0, near: place) }), let access = access(question) else {
            // What failed once is asked a second time, and the next result opens it again.
            if isNew || failed.values.contains(where: { !Self.isGivenUp($0) }) { return .workOut }
            needsRest = false
            (asked, fraction, isShowingProgress, isStarted) = (.zero, 0, false, false)
            return .done
        }
        if isNew, askedSince >= max(pace.betweenResults, cost * 10) { return .workOut }
        if file.stored.isPaused { return stop(.wait(.paused)) }
        if let waiting = conditions.waiting { return stop(.wait(waiting)) }
        if needsRest { return restFromFailing(question) }
        switch access.state(question.language) {
        case .ready: break
        case .unknownLanguage:
            setAside(question, .unsupportedLanguage)
            return .passed(question.job)
        case let state: return stop(.without(state, question.job))
        }

        if access.waitsForAuthor {
            let task = Task { try await put(question, access) }
            flight = (question, task)
            return await land(question, task)
        }
        do { return answered(question, try await put(question, access)) } catch { return failure(of: question, ModelProblem(error)) }
    }

    /// Waits for a question that is under way, as long as the author lets it. They come first, and it goes on without anybody
    /// waiting. Its answer is kept when it comes.
    private func land(_ question: Question, _ task: Task<Duration, any Error>) async -> Step {
        let result: Result<Duration, any Error>
        do { result = try await withDeadline(nil) { await task.result } } catch { return .stopped }
        flight = nil
        switch result {
        case .success(let time): return answered(question, time)
        case .failure(let error): return failure(of: question, ModelProblem(error))
        }
    }

    /// Asks, and keeps the answer.
    /// - Returns: how long it took.
    private func put(_ question: Question, _ access: ModelAccess) async throws -> Duration {
        // Other books and the author's own questions may be before it. Waiting is no part of how long an answer takes.
        let (answer, time) = try await access.line.turn(.reading, within: longest(question, access)) { [gate, memory, facts, askers] in
            guard gate.isOpen else { throw ModelProblem.notAsked }
            let clock = ContinuousClock.now
            // It is asked again before each question that leaves, because one of these can be two.
            let answer = try await Asking.$mayGo.withValue({ gate.isOpen }) {
                try await Asking.$chapters.withValue([question.section.description]) { try await Self.answer(question, memory, facts, askers) }
            }
            return (answer, clock.duration(to: .now))
        }
        keep(answer)
        return time
    }

    /// How long an answer may take. Whoever reaches a model that costs something knows how long it may think, and says so when it
    /// is over. Given up here before that, it would be paid, thrown away and paid again.
    private func longest(_ question: Question, _ access: ModelAccess) -> Duration? {
        if access.waitsForAuthor { return nil }
        let usual = switch question {
        case .names: pace.limits.timePerPiece
        case .kind: pace.timePerPhrase
        case .ties, .facts: pace.timePerChapter
        }
        return usual + access.extraTime
    }

    /// - Returns: what keeps the answer.
    private static func answer(
        _ question: Question, _ memory: MemoryReader, _ facts: FactReader, _ askers: StoredReading.Askers
    ) async throws -> @Sendable (inout StoredReading) -> Void {
        switch question {
        case .names(let passage):
            let answer = try await memory.ask(passage)
            return { if $0.current.names ?? askers.names == askers.names { $0.memory.keep(answer, about: passage) } }
        case .kind(let phrase):
            let answer = try await facts.ask(phrase)
            return { if $0.facts.sorter == askers.phrases { $0.facts.keep(answer, about: phrase) } }
        case .ties(let part):
            let answer = try await facts.ask(part)
            return { $0.ties.keep(answer, about: part) }
        case .facts(let part):
            let answer = try await facts.ask(part)
            return { $0.said.keep(answer, about: part) }
        }
    }

    private func keep(_ answer: @escaping @Sendable (inout StoredReading) -> Void) {
        file.change(answer)
        meanwhile?.append(answer)
    }

    private func answered(_ question: Question, _ time: Duration) -> Step {
        if case .names(let passage) = question { renewed.insert(passage.section) }
        if question.job == .names { isUnsettled = true }
        // What was open when this was asked may be old by now, but the words are the same, so the answer holds.
        remove(question)
        took(time, question)
        trouble[question.job] = nil
        (isNew, failuresInARow) = (true, 0)
        if saved.duration(to: .now) >= pace.betweenSaves {
            file.save()
            saved = .now
        }
        return .answered(question.job)
    }

    /// Before a wait that may be long, what was answered goes into a result.
    private func stop(_ step: Step) -> Step { isNew ? .workOut : step }

    private func restFromFailing(_ question: Question) -> Step {
        needsRest = isNew
        return stop(.without(.notAnswering, question.job))
    }

    /// The chapter the author is in, then the one after it, the one before, and so on.
    private func nearest(_ place: SectionID?) -> [Int] {
        let here = place.flatMap(sections.firstIndex) ?? 0
        return sections.indices.sorted { (abs($0 - here), $1) < (abs($1 - here), $0) }
    }

    private func next(near place: SectionID?) -> Question? {
        let near = nearest(place)
        for index in near where mayAsk(for: .names) {
            let section = sections[index]
            if let passage = open[section]?.first { return .names(passage) }
            if !renewed.contains(section), let phrase = openPhrases[section]?.first { return .kind(phrase) }
        }
        return nextAboutChapters(near)
    }

    private func nextAboutChapters(_ near: [Int]) -> Question? {
        // First a result with everybody in it.
        if isUnsettled { return nil }
        var waiting: Question?
        for index in near {
            for question in openChapters[sections[index]] ?? [] where mayAsk(for: question.job) {
                // Where the model for one job can't be asked, the other goes on.
                switch access(question)?.state(question.language) {
                case .ready, .unknownLanguage: return question
                default: waiting = waiting ?? question
                }
            }
        }
        return waiting
    }

    /// Where the model for names can't be asked for a long time, such as Apple's when it is switched off, whoever reads whole
    /// chapters doesn't wait for it. The author said yes to that one, and plain rules know most people.
    private func insteadOfWaiting(_ question: Question, near place: SectionID?) -> Question {
        guard question.job == .names, let access = access(question) else { return question }
        switch access.state(question.language) {
        case .none, .notOnThisMac, .switchedOff: return nextAboutChapters(nearest(place)) ?? question
        case .ready, .downloading, .busy, .unknownLanguage, .notAnswering: return question
        }
    }

    private func remove(_ question: Question) {
        for section in open.keys where open[section]?.first?.id == question.id { open[section]?.removeFirst() }
        for section in openPhrases.keys where openPhrases[section]?.first?.id == question.id { openPhrases[section]?.removeFirst() }
        openChapters[question.section]?.removeAll { $0.id == question.id }
    }

    private func setAside(_ question: Question, _ problem: ModelProblem) {
        let ids = question.ids
        file.change { for id in ids { $0.setAside[id] = problem } }
        failed[question.id] = nil
        remove(question)
        // So that the result says it.
        isNew = true
    }

    private func failure(of question: Question, _ problem: ModelProblem) -> Step {
        if case .names(let passage) = question, case let parts = passage.apart(after: problem), !parts.isEmpty {
            apart.formUnion(parts.map(\.id))
            remove(question)
            // The next result opens them.
            isNew = true
            return .passed(.names)
        }
        switch problem {
        // The author may have changed their mind twice while it stood in line.
        case .notAsked: return gate.isOpen && !Task.isCancelled ? .passed(question.job) : .stopped
        case .noModel, .notThisMac, .switchedOff, .downloading, .unavailable:
            trouble[question.job] = .busy
            return stop(.without(.busy, question.job))
        // A passage is short, so it was the answer that ran on, usually by repeating itself. Builds that people have don't know
        // the other name for it, and couldn't read the file.
        case .tooLong:
            setAside(question, .unreadable)
            return .passed(question.job)
        // The same words would get the same answer.
        case .refused, .unreadable, .unsupportedLanguage:
            setAside(question, problem)
            return .passed(question.job)
        case .tooSlow, .failed:
            failed[question.id, default: 0] += 1
            remove(question)
            failuresInARow += 1
            guard failuresInARow >= pace.limits.failuresBeforeStopping else { return .passed(question.job) }
            failuresInARow = 0
            trouble[question.job] = .notAnswering
            return restFromFailing(question)
        }
    }

    // MARK: Progress

    private func took(_ time: Duration, _ question: Question) {
        askedSince += time
        asked += time
        switch question {
        case .names: timePerPassage.add(time.inSeconds)
        case .kind: timePerPhrase.add(time.inSeconds)
        case .ties, .facts: timePerPart[question.job, default: RunningMean(20)].add(time.inSeconds)
        }
    }

    /// Nil unless the reading takes long enough to be worth a sign.
    func progress(_ waiting: Waiting? = nil) -> ReadingProgress? {
        // What waits for the author isn't under way.
        let (open, openPhrases) = mayAsk(for: .names) ? (open, openPhrases) : ([:], [:]), openChapters = openChapters.mapValues { $0.filter { mayAsk(for: $0.job) } }
        let passages = open.values.reduce(0) { $0 + $1.count }, phrases = openPhrases.values.reduce(0) { $0 + $1.count }
        let parts = openChapters.values.joined().reduce(0) { $0 + (timePerPart[$1.job] ?? RunningMean(20)).value }
        let left = Double(passages) * timePerPassage.value + Double(phrases) * timePerPhrase.value + parts
        guard left > 0, model != nil else { return nil }
        if !isShowingProgress {
            // Whoever pressed a button sees at once that it did something.
            isShowingProgress = isStarted || asked.inSeconds + left >= pace.worthProgress.inSeconds && (asked >= pace.beforeProgress || waiting != nil)
        }
        guard isShowingProgress else { return nil }
        fraction = max(fraction, asked.inSeconds / (asked.inSeconds + left))
        return ReadingProgress(
            fraction: fraction, sectionsRead: sections.count { (open[$0]?.isEmpty ?? true) && (openChapters[$0]?.isEmpty ?? true) }, sections: sections.count,
            timeLeft: .seconds(left), waiting: waiting
        )
    }
}

/// The mean of the last few, after a first guess.
private struct RunningMean {
    var value: Double
    private var count = 0.0

    init(_ guess: Double) { value = guess }

    mutating func add(_ new: Double) {
        count = min(count + 1, 8)
        value += (new - value) / count
    }
}

extension Duration {
    var inSeconds: Double { self / .seconds(1) }
}
