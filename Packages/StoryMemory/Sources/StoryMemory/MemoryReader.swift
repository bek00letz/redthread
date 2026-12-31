import Foundation
import ProjectModel
import Synchronization

public struct ReadingLimits: Hashable, Sendable {
    /// About how many words are asked about at once.
    public var wordsPerPiece = 260
    public var timePerPiece: Duration = .seconds(60)
    public var timeForSecondOpinion: Duration = .seconds(120)
    /// After this many failures in a row the rest is left for another time.
    public var failuresBeforeStopping = 3

    public init() {}
}

/// What happened during a reading, so the app can say plainly what it does not know.
public struct ReadingReport: Hashable, Sendable {
    public struct Unread: Hashable, Sendable {
        public var section: SectionID
        public var blocks: [BlockID]
        public var problem: SuggesterProblem
        /// An older answer for these paragraphs was used, checked against the words as they are now.
        public var usedOlderAnswer: Bool
        /// Plain rules looked for names here meanwhile. They see less than a model does, so this still counts as unread.
        public var wasSearched = false
    }

    public var pieces = 0
    public var asked = 0
    public var reused = 0
    public var unread: [Unread] = []
    /// Names that were suggested and are not in the passage, or are not names. None of them were used.
    public var setAside: [String] = []
    /// Words that plain rules saw used a little like a name, but not enough to suggest them.
    public var passedOver: [String] = []
    /// Answers from the author whose words could not be found any more. They are not lost; ask the author.
    public var unplacedAnswers: [AuthorAnswer] = []
    public var secondOpinionProblem: SuggesterProblem?

    public init() {}

    /// Whether every passage was read as it is now.
    public var isComplete: Bool { unread.isEmpty }
}

public struct Reading: Sendable {
    public var record: StoryRecord
    public var report: ReadingReport
    /// Hand this to the next reading.
    public var cache: ReadingCache
    /// What is still to be asked, in reading order. The same passages as in `report.unread`.
    public var open: [OpenPassage]
}

/// A few paragraphs the model has not read as they are now.
public struct OpenPassage: Hashable, Sendable, Identifiable {
    /// The same for the same words, language and model.
    public var id: String
    public var section: SectionID
    public var blocks: [BlockID]
    public var request: SuggestionRequest
    fileprivate var key: String
    fileprivate var fingerprint: String
    fileprivate var asker: String
}

/// Reads a project and says who and where is in it.
///
/// The model only suggests. Plain search finds every mention, plain rules decide what may be joined, and the
/// author's answers win. Everything after the model is worked out afresh each time from the whole text, so a
/// reading after a small change gives what a first reading would.
public struct MemoryReader: Sendable {
    private let suggester: (any NameSuggester)?
    private let secondOpinion: (any SecondOpinion)?
    private let finder: NameFinder?
    private let limits: ReadingLimits
    private let classes = KnownClasses()

    /// - Parameter finder: looks for names by plain rules where no model has read. Nil to leave those passages alone.
    public init(
        suggester: (any NameSuggester)?, secondOpinion: (any SecondOpinion)? = nil, finder: NameFinder? = NameFinder(),
        limits: ReadingLimits = ReadingLimits()
    ) {
        self.suggester = suggester
        self.secondOpinion = secondOpinion
        self.finder = finder
        self.limits = limits
    }

    /// Never fails. Without a model it works with the project's own items, the author's answers, older suggestions and
    /// what plain rules find, and the report says what was not read. Cancelling returns what is known so far.
    /// - Parameter isAsking: false to work with what is known and leave the rest in `open`, for whoever asks at
    ///   their own pace with `ask`.
    public func read(
        _ project: Project, answers: [AuthorAnswer] = [], cache: ReadingCache = ReadingCache(), isAsking: Bool = true
    ) async -> Reading {
        let blocks = Pieces.blocks(of: project)
        let pieces = Pieces.cut(blocks, wordLimit: limits.wordsPerPiece)
        var report = ReadingReport()
        var next = ReadingCache()
        report.pieces = pieces.count

        var claims: [WorldID: [Claim]] = [:], open: [OpenPassage] = []
        var failures = 0
        for piece in pieces {
            let known = cache.answers[piece.key]
            let passage = ReadingCache.fingerprint(piece.request.language.description, piece.request.passage)
            var answer = known
            // Without a model, an answer any model gave for these same words is still an answer.
            if let known, known.passage == passage, suggester == nil || known.asker == suggester?.fingerprint {
                report.reused += 1
            } else {
                let asker = suggester?.fingerprint ?? ""
                let left = OpenPassage(
                    id: ReadingCache.fingerprint(passage, asker), section: blocks[piece.blocks.lowerBound].section,
                    blocks: blocks[piece.blocks].map(\.id), request: piece.request, key: piece.key, fingerprint: passage, asker: asker
                )
                do {
                    guard isAsking, failures < limits.failuresBeforeStopping, !Task.isCancelled else {
                        throw suggester == nil ? SuggesterProblem.unavailable : .notAsked
                    }
                    if suggester != nil { report.asked += 1 }
                    answer = ReadingCache.Answer(passage: passage, asker: asker, suggestion: try await ask(left))
                    failures = 0
                } catch {
                    let problem = SuggesterProblem(error)
                    open.append(left)
                    switch problem {
                    case .unavailable: failures = limits.failuresBeforeStopping
                    case .tooSlow, .failed: failures += 1
                    case .refused, .unreadable, .unsupportedLanguage, .notAsked: break
                    }
                    report.unread.append(ReadingReport.Unread(
                        section: left.section, blocks: left.blocks, problem: problem, usedOlderAnswer: known != nil
                    ))
                }
            }
            next.seen[piece.key] = cache.seen[piece.key]
            guard let answer else { continue }
            next.answers[piece.key] = answer
            if answer.leftOut == nil { next.noteLeftOut(piece.key) }
            claims[piece.world, default: []].append(Claim(blocks: piece.blocks, suggestion: answer.suggestion))
        }
        search(blocks, pieces, without: Set(open.map(\.key)), &next, &report) { claims[$0, default: []].append($1) }

        var opinions: [NameOpinion] = []
        if let secondOpinion {
            let texts = Self.texts(of: blocks)
            do {
                opinions = try await withDeadline(limits.timeForSecondOpinion) { try await secondOpinion.opinions(on: texts) }
            } catch {
                report.secondOpinionProblem = SuggesterProblem(error)
            }
        }

        var resolver = Resolver(project: project, blocks: blocks, answers: answers, cache: cache, classes: classes)
        for world in project.worlds.map(\.id) {
            resolver.resolve(world, claims: claims[world] ?? [], opinions: opinions.filter { $0.world == world })
        }
        let result = resolver.finish()
        next.identities = result.identities
        next.firstIdentities = result.firstIdentities
        report.setAside = result.setAside
        report.unplacedAnswers = result.unplaced
        return Reading(record: result.record, report: report, cache: next, open: open)
    }

    /// Looks for names by plain rules in the passages no model has read as they are now. The rest of the book helps to tell
    /// what is a name, but there the model has spoken. What it left out wherever it read it stays out here too.
    private func search(
        _ blocks: [ReadBlock], _ pieces: [Piece], without open: Set<String>, _ cache: inout ReadingCache, _ report: inout ReadingReport,
        _ add: (WorldID, Claim) -> Void
    ) {
        struct Text: Hashable { var world: WorldID, language: LanguageTag }
        guard let finder, !open.isEmpty else { return }
        let eyes = finder.eyes()
        func text(_ piece: Piece) -> Text { Text(world: piece.world, language: piece.request.language) }
        var texts: [Text] = []
        for piece in pieces where open.contains(piece.key) && !texts.contains(text(piece)) { texts.append(text(piece)) }
        for one in texts {
            let pieces = pieces.filter { text($0) == one }, text = one
            let asker = eyes.fingerprint(text.language.description)
            var ordinary: Set<String> = []
            for piece in pieces {
                if Task.isCancelled { return }
                let here = blocks[piece.blocks], roles = Set(here.map(\.role)) == [.text] ? "" : here.map(\.role.rawValue).joined(separator: " ")
                let passage = ReadingCache.fingerprint(piece.request.language.description, piece.request.passage), by = asker + roles
                if cache.seen[piece.key].map({ $0.passage != passage || $0.by != by }) ?? true {
                    cache.seen[piece.key] = ReadingCache.Seen(passage: passage, by: by, names: eyes.look(at: here))
                    cache.noteLeftOut(piece.key)
                }
                for block in here { for word in block.words where word.isLowercase { ordinary.insert(word.key) } }
            }
            let choice = NameChoice(pieces.map { cache.seen[$0.key]!.names }, language: text.language.description, ordinary: ordinary)
            let answers = pieces.compactMap { cache.answers[$0.key] }
            let leftOut = Set(answers.flatMap { $0.leftOut ?? [] }).filter { name in !answers.contains { $0.suggestion.names(name) } }
            for piece in pieces where open.contains(piece.key) {
                let names = choice.names(in: cache.seen[piece.key]!.names).filter { !leftOut.contains($0.written) }
                add(piece.world, Claim(blocks: piece.blocks, suggestion: Suggestion(names: names), isFromRules: true))
            }
            report.passedOver += choice.passedOver
            let searched = Set(pieces.lazy.filter { open.contains($0.key) }.flatMap { blocks[$0.blocks].map(\.id) })
            for index in report.unread.indices where report.unread[index].blocks.first.map(searched.contains) == true { report.unread[index].wasSearched = true }
        }
        report.passedOver = Set(report.passedOver).sorted()
    }

    /// Asks about one passage. Keep the answer with `ReadingCache.keep`, and the next reading uses it.
    public func ask(_ passage: OpenPassage) async throws(SuggesterProblem) -> Suggestion {
        guard let suggester else { throw .unavailable }
        do {
            return try await withDeadline(limits.timePerPiece) { try await suggester.suggest(passage.request) }
        } catch {
            throw SuggesterProblem(error)
        }
    }

    private static func texts(of blocks: [ReadBlock]) -> [WorldText] {
        var texts: [WorldText] = []
        for block in blocks {
            if let index = texts.firstIndex(where: { $0.world == block.world && $0.language == block.language }) {
                texts[index].paragraphs.append(block.text)
            } else {
                texts.append(WorldText(world: block.world, language: block.language, paragraphs: [block.text]))
            }
        }
        return texts
    }
}

extension ReadingCache {
    /// Keeps what the model said about a passage.
    public mutating func keep(_ suggestion: Suggestion, about passage: OpenPassage) {
        answers[passage.key] = Answer(passage: passage.fingerprint, asker: passage.asker, suggestion: suggestion)
    }
}

extension SuggesterProblem {
    /// What an error means to a reading.
    public init(_ error: any Error) {
        self = error as? SuggesterProblem ?? (error is CancellationError ? .notAsked : .failed)
    }
}

// MARK: - Deadline

/// Waits for the work, but not longer than the limit, even if the work never looks at being cancelled.
public func withDeadline<Value: Sendable>(
    _ limit: Duration, _ work: @escaping @Sendable () async throws -> Value
) async throws -> Value {
    let race = Race<Value>()
    let worker = Task {
        do { race.finish(.success(try await work())) } catch { race.finish(.failure(error)) }
    }
    let clock = Task {
        try await Task.sleep(for: limit)
        race.finish(.failure(SuggesterProblem.tooSlow))
    }
    defer {
        worker.cancel()
        clock.cancel()
    }
    return try await withTaskCancellationHandler {
        try await race.value()
    } onCancel: {
        race.finish(.failure(CancellationError()))
    }
}

/// A result that several parties race to set. The first one wins.
private final class Race<Value: Sendable>: Sendable {
    private enum State {
        case waiting(CheckedContinuation<Value, any Error>?)
        case finished(Result<Value, any Error>)
    }

    private let state = Mutex<State>(.waiting(nil))

    func finish(_ result: Result<Value, any Error>) {
        let waiter = state.withLock { state -> CheckedContinuation<Value, any Error>? in
            guard case .waiting(let waiter) = state else { return nil }
            state = .finished(result)
            return waiter
        }
        waiter?.resume(with: result)
    }

    /// Call once.
    func value() async throws -> Value {
        try await withCheckedThrowingContinuation { continuation in
            let result = state.withLock { state -> Result<Value, any Error>? in
                if case .finished(let result) = state { return result }
                state = .waiting(continuation)
                return nil
            }
            if let result { continuation.resume(with: result) }
        }
    }
}
