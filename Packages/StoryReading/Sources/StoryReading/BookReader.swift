import Foundation
import ProjectModel
import ProjectSession
import StoryFacts
import StoryMemory

/// Reads one open project in the background and holds what is known about it.
///
/// It listens to the session and needs no telling. The author's writing always comes first: every change stops the model
/// at once, and the reading goes on when the hands rest.
@MainActor
public final class BookReader {
    public enum Change: Hashable, Sendable {
        /// `reading`, `questions` or where passages are.
        case reading
        case progress
    }

    /// The last finished reading, all from one state of the text. Only a new name everywhere shows in it before the next one.
    /// Nil until the first one is done.
    public private(set) var reading: BookReading?
    /// For the quiet line beside the word count. Nil when there is nothing worth showing.
    public private(set) var progress: ReadingProgress?
    /// The author pressed Pause. It holds for this project on this Mac until they go on.
    public private(set) var isPaused = false
    /// What a model that is paid or online would be asked, as soon as the author says so. Nil if nothing waits for that.
    public private(set) var waitingForAuthor: ReadingAmounts?
    /// The model for ties can't be asked just now. For the one for names, `reading.model` says so.
    public private(set) var isWithoutTies = false

    let session: ProjectSession
    private var worker: ReadingWorker
    private let makeWorker: (ReadingModel?, Gate) -> ReadingWorker
    private let file: ReadingFile
    private let pace: ReadingPace
    private var running: Task<Void, Never>?
    /// Everything that can be known now is known, and nothing is being asked. For tests and tools.
    public private(set) var isAtRest = false
    private var isClosed = false
    private var observers: [(owner: () -> AnyObject?, tell: (Change) -> Void)] = []
    private var follower: Follower?
    /// The reading as it was read, and the names that were changed everywhere.
    private var read: BookReading?, names = NameKeeper()
    /// Questions the author answered or put off after the reading, with the decisions that say so.
    private var settled: [BookQuestion.ID: [DecisionID]] = [:]

    /// - Parameters:
    ///   - session: a project that is open to be written in, not one that is only looked at.
    ///   - model: nil to go without.
    ///   - secondOpinion: another reader, such as the engine, that supports or questions what belongs together.
    ///   - source: another reader that says what the book says, also what is only concluded from it.
    public init(
        _ session: ProjectSession, model: ReadingModel?, secondOpinion: (any SecondOpinion)? = nil, source: (any FactSource)? = nil,
        conditions: any ReadingConditions = MacConditions(), pace: ReadingPace = ReadingPace()
    ) {
        self.session = session
        self.pace = pace
        let file = ReadingFile(session.folders.reading(session.project.id), project: session.project.id)
        self.file = file
        makeWorker = { ReadingWorker(model: $0, secondOpinion: secondOpinion, source: source, conditions: conditions, pace: pace, file: file, gate: $1) }
        worker = makeWorker(model, Gate())
        session.observe(self) { [weak self] in self?.projectChanged($0.previous) }
        session.nextTold = { [weak self] place, after in self?.reading?.nextTold(place) { after.stillHas(.section($0)) } }
        session.beforeClosing(self) { [weak self] in await self?.close() }
        start()
    }

    /// Calls back after every change for as long as the owner lives.
    public func observe(_ owner: AnyObject, _ tell: @escaping (Change) -> Void) {
        observers.append(({ [weak owner] in owner }, tell))
    }

    private func tell(_ change: Change) {
        observers.removeAll { $0.owner() == nil }
        for observer in observers { observer.tell(change) }
    }

    // MARK: What a screen asks for

    /// Whether the reading is about the text as it is now.
    public var isCurrent: Bool { reading.map { session.project.readsTheSame(as: $0.project) && session.project.saysTheSame(as: $0.project) } ?? false }

    /// What is left to ask, without what was just answered or put off.
    public var questions: [BookQuestion] { (reading?.questions ?? []).filter(isOpen) }

    /// The same for one card.
    public func questions(about id: ItemID) -> [BookQuestion] { (reading?.questions(about: id) ?? []).filter(isOpen) }

    private func isOpen(_ question: BookQuestion) -> Bool {
        let decisions = settled[question.id] ?? reading?.putOff[question.id].map { [$0] } ?? []
        if decisions.isEmpty { return true }
        // An undo takes the decision away, and the question is back. So it is when its day has come.
        return !session.project.decisions.contains { decisions.contains($0.id) && $0.comesBack.map { session.clock.today < $0 } ?? true }
    }

    /// Where words of the reading are in the text now. Cheap enough to ask for everything on the screen.
    public func place(of passage: Passage) -> FollowedPassage {
        guard let reading else { return FollowedPassage(passage: nil, section: nil, isBeingReadAgain: true) }
        let follower = self.follower ?? Follower(from: reading, to: session.project)
        self.follower = follower
        return follower.follow(passage)
    }

    /// Call it before somebody or somewhere gets other names everywhere, so that everything known about them has these at once.
    /// If the change isn't made after all, nothing happens.
    public func expect(_ names: NewNames) { self.names.expect(names) }

    func settled(_ question: BookQuestion, by decisions: [DecisionID]) {
        settled[question.id] = decisions
        tell(.reading)
    }

    // MARK: When to read

    /// Stops asking the model until `resume`. What plain rules can find is found all the same.
    public func pause() { setPaused(true) }
    public func resume() { setPaused(false) }

    /// Other models are asked from now on. What the ones before said stays, and is there again when they come back.
    public func use(_ model: ReadingModel?) {
        worker.gate.set(isOpen: false)
        worker = makeWorker(model, Gate(isOpen: !isPaused))
        show(waiting: nil, isWithoutTies: false)
        start()
    }

    /// The author wants everything read that waits for them.
    public func readNow() {
        isPaused = false
        worker.gate.set(isOpen: true)
        start(isPaused: false, isAskedFor: true)
    }

    /// Whatever stood in the way may be gone, because the author did something about it.
    public func tryAgain() { start() }

    /// Lets another model look at what would be asked next, so that the author can see it before. It isn't sent anywhere.
    /// - Parameter aboutTies: names and ties may go to different services.
    public func showNextQuestion(to other: ReadingModel, aboutTies: Bool) async { await worker.show(to: other, aboutTies: aboutTies) }

    /// What is left of what the author has to let go on, also when they did already and something stopped it.
    public func leftForAuthor() async -> ReadingAmounts? { await worker.leftForAuthor }

    private func setPaused(_ isPaused: Bool) {
        guard self.isPaused != isPaused else { return }
        self.isPaused = isPaused
        // At once, and not when the reading next looks.
        worker.gate.set(isOpen: !isPaused)
        start(isPaused: isPaused)
    }

    private func projectChanged(_ previous: Project) {
        follower = nil
        let project = session.project
        if names.follow(project) { reading = read.map { names.naming($0) } }
        if !project.readsTheSame(as: previous) {
            start(after: pace.pause)
        } else if !project.saysTheSame(as: previous) {
            // An answer. The author is looking at the card, so there is nothing to wait for.
            start(isWaitedFor: true)
        }
        if reading != nil { tell(.reading) }
    }

    private func start(after pause: Duration = .zero, isWaitedFor: Bool = false, isPaused: Bool? = nil, isAskedFor: Bool = false) {
        if isClosed { return }
        isAtRest = false
        running?.cancel()
        let earlier = running, file = self.file
        running = Task(priority: isWaitedFor ? .userInitiated : .utility) {
            // Never two at once.
            await earlier?.value
            if let isPaused { await Task.detached { file.change { $0.isPaused = isPaused } }.value }
            if isAskedFor { await worker.begin() }
            if pause > .zero {
                try? await Task.sleep(for: pause)
                if !Task.isCancelled { try? await Task.sleep(for: worker.rest) }
            }
            if !Task.isCancelled { await read() }
        }
    }

    private func read() async {
        while !Task.isCancelled {
            guard let new = await worker.workOut(session.project), !Task.isCancelled else { break }
            show(new)
            show(waiting: await worker.waitingForAuthor, isWithoutTies: isWithoutTies)
            guard await ask() else { break }
        }
        // Stopped or done: what was answered is safe either way.
        let file = self.file
        await Task.detached(priority: .utility) { file.save() }.value
        if !Task.isCancelled { isAtRest = true }
    }

    /// Asks the model until there is enough for another result.
    /// - Returns: false when there is nothing more to do.
    private func ask() async -> Bool {
        while !Task.isCancelled {
            let step = await worker.ask(near: session.memory.place.flatMap { SectionID($0.section) })
            var waiting: Waiting?
            if case .wait(let reason) = step { waiting = reason }
            let progress = await worker.progress(waiting)
            if Task.isCancelled { return false }
            show(progress)
            switch step {
            case .answered(let isAboutTies), .passed(let isAboutTies):
                if !isAboutTies { show(.ready) }
                show(waiting: waitingForAuthor, isWithoutTies: false)
            case .workOut: return true
            case .done:
                show(waiting: await worker.waitingForAuthor, isWithoutTies: false)
                return false
            case .stopped: return false
            case .wait(.paused):
                isPaused = true
                return false
            case .wait: try? await Task.sleep(for: pace.retry, tolerance: pace.retry / 4)
            case .without(let state, let isAboutTies):
                if isAboutTies { show(waiting: waitingForAuthor, isWithoutTies: true) } else { show(state) }
                // These don't change while the app is open.
                if state == .none || state == .notOnThisMac { return false }
                try? await Task.sleep(for: pace.retry, tolerance: pace.retry / 4)
            }
        }
        return false
    }

    private func show(_ new: BookReading) {
        let new = names.read(new)
        (read, reading) = (new, new)
        follower = nil
        // The new reading knows the answers by itself. One that is still asked was not enough.
        settled = [:]
        session.names.words = new.spellings
        tell(.reading)
    }

    private func show(_ new: ReadingProgress?) {
        guard progress != new else { return }
        progress = new
        tell(.progress)
    }

    private func show(waiting: ReadingAmounts?, isWithoutTies: Bool) {
        guard (waitingForAuthor, self.isWithoutTies) != (waiting, isWithoutTies) else { return }
        (waitingForAuthor, self.isWithoutTies) = (waiting, isWithoutTies)
        tell(.progress)
    }

    private func show(_ state: ModelState) {
        guard let model = reading?.model, model != state else { return }
        // It answers about a passage in another language, which says nothing about the book's own.
        if state == .ready, case .unknownLanguage = model { return }
        read?.model = state
        reading?.model = state
        tell(.reading)
    }

    /// Stops for good without a last save, as when the power fails. For tests.
    func stop() async {
        isClosed = true
        worker.gate.set(isOpen: false)
        file.abandon()
        running?.cancel()
        await running?.value
    }

    /// The project closes. The session calls this by itself. It doesn't wait for a reading under way, only for what is
    /// known to be written.
    public func close() async {
        if isClosed { return }
        isClosed = true
        worker.gate.set(isOpen: false)
        running?.cancel()
        let file = self.file
        await Task.detached { file.save(isLast: true) }.value
    }
}
