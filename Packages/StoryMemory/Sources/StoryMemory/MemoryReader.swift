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
    }

    public var pieces = 0
    public var asked = 0
    public var reused = 0
    public var unread: [Unread] = []
    /// Names the model gave that are not in the passage, or are not names. None of them were used.
    public var setAside: [String] = []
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
}

/// Reads a project and says who and where is in it.
///
/// The model only suggests. Plain search finds every mention, plain rules decide what may be joined, and the
/// author's answers win. Everything after the model is worked out afresh each time from the whole text, so a
/// reading after a small change gives what a first reading would.
public struct MemoryReader: Sendable {
    private let suggester: (any NameSuggester)?
    private let secondOpinion: (any SecondOpinion)?
    private let limits: ReadingLimits

    public init(
        suggester: (any NameSuggester)?, secondOpinion: (any SecondOpinion)? = nil,
        limits: ReadingLimits = ReadingLimits()
    ) {
        self.suggester = suggester
        self.secondOpinion = secondOpinion
        self.limits = limits
    }

    /// Never fails. Without a model it works with the project's own items, the author's answers and older
    /// suggestions, and the report says what was not read. Cancelling returns what is known so far.
    public func read(
        _ project: Project, answers: [AuthorAnswer] = [], cache: ReadingCache = ReadingCache()
    ) async -> Reading {
        let blocks = Pieces.blocks(of: project)
        let pieces = Pieces.cut(blocks, wordLimit: limits.wordsPerPiece)
        var report = ReadingReport()
        var next = ReadingCache()
        report.pieces = pieces.count

        var claims: [WorldID: [Claim]] = [:]
        var failures = 0
        for piece in pieces {
            let known = cache.answers[piece.key]
            let passage = ReadingCache.fingerprint(piece.request.language.description, piece.request.passage)
            var answer = known
            // Without a model, an answer any model gave for these same words is still an answer.
            if let known, known.passage == passage, suggester == nil || known.asker == suggester?.fingerprint {
                report.reused += 1
            } else {
                do {
                    guard let suggester else { throw SuggesterProblem.unavailable }
                    guard failures < limits.failuresBeforeStopping, !Task.isCancelled else { throw SuggesterProblem.notAsked }
                    report.asked += 1
                    let suggestion = try await withDeadline(limits.timePerPiece) { try await suggester.suggest(piece.request) }
                    answer = ReadingCache.Answer(passage: passage, asker: suggester.fingerprint, suggestion: suggestion)
                    failures = 0
                } catch {
                    let problem = Self.problem(error)
                    switch problem {
                    case .unavailable: failures = limits.failuresBeforeStopping
                    case .tooSlow, .failed: failures += 1
                    case .refused, .unreadable, .unsupportedLanguage, .notAsked: break
                    }
                    report.unread.append(ReadingReport.Unread(
                        section: blocks[piece.blocks.lowerBound].section, blocks: blocks[piece.blocks].map(\.id),
                        problem: problem, usedOlderAnswer: known != nil
                    ))
                }
            }
            guard let answer else { continue }
            next.answers[piece.key] = answer
            claims[piece.world, default: []].append(Claim(blocks: piece.blocks, suggestion: answer.suggestion))
        }

        var opinions: [NameOpinion] = []
        if let secondOpinion {
            let texts = Self.texts(of: blocks)
            do {
                opinions = try await withDeadline(limits.timeForSecondOpinion) { try await secondOpinion.opinions(on: texts) }
            } catch {
                report.secondOpinionProblem = Self.problem(error)
            }
        }

        var resolver = Resolver(project: project, blocks: blocks, answers: answers, identities: cache.identities)
        for world in project.worlds.map(\.id) {
            resolver.resolve(world, claims: claims[world] ?? [], opinions: opinions.filter { $0.world == world })
        }
        let result = resolver.finish()
        next.identities = result.identities
        report.setAside = result.setAside
        report.unplacedAnswers = result.unplaced
        return Reading(record: result.record, report: report, cache: next)
    }

    private static func problem(_ error: any Error) -> SuggesterProblem {
        if let problem = error as? SuggesterProblem { return problem }
        return error is CancellationError ? .notAsked : .failed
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
