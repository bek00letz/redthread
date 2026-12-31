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

/// Does the reading, away from the main thread.
///
/// The two halves are apart. *Working out* is plain code: it takes everything known and makes one result from one state
/// of the text. *Asking* puts one question at a time to the model and only fills the file with answers. So being
/// stopped between two questions, or in the middle of one, costs that question and nothing else.
actor ReadingWorker {
    /// What came of asking one question.
    enum Step: Hashable, Sendable {
        case answered
        /// This one was not answered. There are others.
        case passed
        /// Enough is new to work out another result.
        case workOut
        case done
        case wait(Waiting)
        /// Nothing can be asked just now, or ever.
        case without(ModelState)
        case stopped
    }

    private enum Question {
        case names(OpenPassage), kind(OpenPhrase), ties(OpenTies)

        var id: String { switch self { case .names(let open): open.id; case .kind(let open): open.id; case .ties(let open): open.id } }
        var language: LanguageTag {
            switch self { case .names(let open): open.request.language; case .kind(let open): open.question.language; case .ties(let open): open.question.language }
        }
    }

    private let model: ReadingModel?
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
    /// Asked last, because every new name would change the question.
    private var openTies: [SectionID: ArraySlice<OpenTies>] = [:]
    /// Something was answered since the last result that may change who is in the book.
    private var isUnsettled = false
    private var sections: [SectionID] = []
    /// Sections with new names since the last result. Their phrases may be others by now.
    private var renewed: Set<SectionID> = []
    private var cost = Duration.zero, askedSince = Duration.zero, isNew = false
    /// Questions that failed, and how often. After the second time they wait for the next launch.
    private var failed: [String: Int] = [:]
    private var failuresInARow = 0
    /// Too many of them, and a result comes before the rest that is due.
    private var needsRest = false
    private var trouble: ModelState?
    private var saved = ContinuousClock.now

    /// How long questions of each sort take, in seconds. The first values are what Apple's model needed.
    private var timePerPassage = RunningMean(5), timePerPhrase = RunningMean(0.7), timePerPart = RunningMean(20)
    private var asked = Duration.zero, fraction = 0.0, isShowingProgress = false

    init(model: ReadingModel?, secondOpinion: (any SecondOpinion)?, source: (any FactSource)?, conditions: any ReadingConditions, pace: ReadingPace, file: ReadingFile) {
        self.model = model
        self.conditions = conditions
        self.pace = pace
        self.file = file
        self.source = source
        memory = MemoryReader(suggester: model?.names, secondOpinion: secondOpinion, limits: pace.limits)
        facts = FactReader(sorter: model?.phrases, ties: model?.ties, timePerPhrase: pace.timePerPhrase, timePerChapter: pace.timePerChapter)
    }

    // MARK: Working out

    /// How long to hold back beyond the usual pause. A long book costs more to work out, and passages follow their words
    /// meanwhile, so there is no hurry. Much less so when the Mac has to save.
    var rest: Duration { conditions.waiting == nil ? min(cost * 2, pace.pause * 2) : pace.retry / 2 }

    /// Everything that can be known now about this state of the project. Nil if it was stopped before the end.
    func workOut(_ project: Project) async -> BookReading? {
        let clock = ContinuousClock.now, stored = file.stored
        let who = await memory.read(project, answers: project.authorAnswers, cache: stored.memory, isAsking: false)
        if Task.isCancelled { return nil }
        let time = TimeReader().read(project, record: who.record, previous: lastTime)
        let timeline = Timeline(time, answers: project.timeAnswers(who.record))
        if Task.isCancelled { return nil }
        let what = await facts.read(
            project, record: who.record, timeline: timeline, read: source?.facts(in: project, about: who.record) ?? ReadFacts(),
            answers: project.factAnswers(who.record), cache: stored.facts, ties: stored.ties, previous: last?.facts, isAsking: false
        )
        if Task.isCancelled { return nil }

        let current = Set(who.open.map(\.id) + what.open.map(\.id) + what.openTies.map(\.id))
        file.change { stored in
            stored.memory = who.cache
            stored.facts = what.cache
            stored.ties = what.tieCache
            stored.setAside = stored.setAside.filter { current.contains($0.key) }
        }
        let setAside = file.stored.setAside
        failed = failed.filter { current.contains($0.key) }
        func isLeft(_ id: String) -> Bool { setAside[id] == nil && !Self.isGivenUp(failed[id]) }
        open = Dictionary(grouping: who.open.filter { isLeft($0.id) }, by: \.section).mapValues { $0[...] }
        openPhrases = Dictionary(grouping: what.open.filter { isLeft($0.id) }, by: \.section).mapValues { $0[...] }
        openTies = Dictionary(grouping: what.openTies.filter { isLeft($0.id) }, by: \.section).mapValues { $0[...] }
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
        guard let model else { return .none }
        let state = model.state(language)
        return state == .ready ? trouble ?? .ready : state
    }

    /// What failed twice waits for the next launch.
    private static func isGivenUp(_ failures: Int?) -> Bool { failures ?? 0 >= 2 }

    // MARK: Asking

    /// Puts the next question to the model, the ones nearest to where the author is first.
    func ask(near place: SectionID?) async -> Step {
        guard let model else { return .without(.none) }
        guard let question = next(near: place) else {
            // What failed once is asked a second time, and the next result opens it again.
            if isNew || failed.values.contains(where: { !Self.isGivenUp($0) }) { return .workOut }
            needsRest = false
            (asked, fraction, isShowingProgress) = (.zero, 0, false)
            return .done
        }
        if isNew, askedSince >= max(pace.betweenResults, cost * 10) { return .workOut }
        if file.stored.isPaused { return stop(.wait(.paused)) }
        if let waiting = conditions.waiting { return stop(.wait(waiting)) }
        if needsRest { return restFromFailing() }
        switch model.state(question.language) {
        case .ready: break
        case .unknownLanguage:
            setAside(question, .unsupportedLanguage)
            return .passed
        case let state: return stop(.without(state))
        }

        var time = Duration.zero
        do {
            // Other books and the author's own questions may be before it. Waiting is no part of how long an answer takes.
            try await model.line.turn(.reading) {
                let clock = ContinuousClock.now
                switch question {
                case .names(let passage):
                    let answer = try await memory.ask(passage)
                    file.change { $0.memory.keep(answer, about: passage) }
                    renewed.insert(passage.section)
                    isUnsettled = true
                case .kind(let phrase):
                    let answer = try await facts.ask(phrase)
                    file.change { $0.facts.keep(answer, about: phrase) }
                    isUnsettled = true
                case .ties(let part):
                    let answer = try await facts.ask(part)
                    file.change { $0.ties.keep(answer, about: part) }
                }
                time = clock.duration(to: .now)
            }
        } catch {
            return failure(of: question, ModelProblem(error))
        }
        // What was open when this was asked may be old by now, but the words are the same, so the answer holds.
        remove(question)
        took(time, question)
        (isNew, trouble, failuresInARow) = (true, nil, 0)
        if saved.duration(to: .now) >= pace.betweenSaves {
            file.save()
            saved = .now
        }
        return .answered
    }

    /// Before a wait that may be long, what was answered goes into a result.
    private func stop(_ step: Step) -> Step { isNew ? .workOut : step }

    private func restFromFailing() -> Step {
        needsRest = isNew
        return stop(.without(.notAnswering))
    }

    private func next(near place: SectionID?) -> Question? {
        let here = place.flatMap(sections.firstIndex) ?? 0
        // The chapter the author is in, then the one after it, the one before, and so on.
        let near = sections.indices.sorted { (abs($0 - here), $1) < (abs($1 - here), $0) }
        for index in near {
            let section = sections[index]
            if let passage = open[section]?.first { return .names(passage) }
            if !renewed.contains(section), let phrase = openPhrases[section]?.first { return .kind(phrase) }
        }
        // First a result with everybody in it.
        if isUnsettled { return nil }
        for index in near { if let part = openTies[sections[index]]?.first { return .ties(part) } }
        return nil
    }

    private func remove(_ question: Question) {
        for section in open.keys where open[section]?.first?.id == question.id { open[section]?.removeFirst() }
        for section in openPhrases.keys where openPhrases[section]?.first?.id == question.id { openPhrases[section]?.removeFirst() }
        for section in openTies.keys where openTies[section]?.first?.id == question.id { openTies[section]?.removeFirst() }
    }

    private func setAside(_ question: Question, _ problem: ModelProblem) {
        let id = question.id
        file.change { $0.setAside[id] = problem }
        failed[id] = nil
        remove(question)
        // So that the result says it.
        isNew = true
    }

    private func failure(of question: Question, _ problem: ModelProblem) -> Step {
        switch problem {
        case .notAsked: return .stopped
        case .noModel, .notThisMac, .switchedOff, .downloading, .unavailable:
            trouble = .busy
            return stop(.without(.busy))
        // A passage is short, so it was the answer that ran on, usually by repeating itself. Builds that people have don't know
        // the other name for it, and couldn't read the file.
        case .tooLong:
            setAside(question, .unreadable)
            return .passed
        // The same words would get the same answer.
        case .refused, .unreadable, .unsupportedLanguage:
            setAside(question, problem)
            return .passed
        case .tooSlow, .failed:
            failed[question.id, default: 0] += 1
            remove(question)
            failuresInARow += 1
            guard failuresInARow >= pace.limits.failuresBeforeStopping else { return .passed }
            failuresInARow = 0
            trouble = .notAnswering
            return restFromFailing()
        }
    }

    // MARK: Progress

    private func took(_ time: Duration, _ question: Question) {
        askedSince += time
        asked += time
        switch question {
        case .names: timePerPassage.add(time.inSeconds)
        case .kind: timePerPhrase.add(time.inSeconds)
        case .ties: timePerPart.add(time.inSeconds)
        }
    }

    /// Nil unless the reading takes long enough to be worth a sign.
    func progress(_ waiting: Waiting? = nil) -> ReadingProgress? {
        let passages = open.values.reduce(0) { $0 + $1.count }, phrases = openPhrases.values.reduce(0) { $0 + $1.count }
        let parts = openTies.values.reduce(0) { $0 + $1.count }
        let left = Double(passages) * timePerPassage.value + Double(phrases) * timePerPhrase.value + Double(parts) * timePerPart.value
        guard passages + phrases + parts > 0, model != nil else { return nil }
        if !isShowingProgress {
            isShowingProgress = asked.inSeconds + left >= pace.worthProgress.inSeconds && (asked >= pace.beforeProgress || waiting != nil)
        }
        guard isShowingProgress else { return nil }
        fraction = max(fraction, asked.inSeconds / (asked.inSeconds + left))
        return ReadingProgress(
            fraction: fraction, sectionsRead: sections.count { open[$0]?.isEmpty ?? true }, sections: sections.count,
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
