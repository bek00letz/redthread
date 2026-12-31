import Foundation
import LanguageModels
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
        public var problem: ModelProblem
        /// An older answer for these paragraphs was used, checked against the words as they are now.
        public var usedOlderAnswer: Bool
    }

    public var pieces = 0
    public var asked = 0
    public var reused = 0
    /// What no model has read as it is now. Plain rules look for names everywhere, but they see less, so it counts as unread.
    public var unread: [Unread] = []
    /// Names that were suggested and are not in the passage, or are not names. None of them were used.
    public var setAside: [String] = []
    /// Words that plain rules saw used a little like a name, but not enough to suggest them.
    public var passedOver: [String] = []
    /// Answers from the author whose words could not be found any more. They are not lost; ask the author.
    public var unplacedAnswers: [AuthorAnswer] = []
    public var secondOpinionProblem: ModelProblem?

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
/// Plain rules go through all of it first, and a model adds what they missed. Both only suggest. Plain search finds every
/// mention, plain rules decide what may be joined, and the author's answers win. Everything after the suggestions is worked
/// out afresh each time from the whole text, so a reading after a small change gives what a first reading would.
public struct MemoryReader: Sendable {
    private let suggester: (any NameSuggester)?
    private let secondOpinion: (any SecondOpinion)?
    private let finder: NameFinder?
    private let limits: ReadingLimits
    private let classes = KnownClasses()

    /// - Parameter finder: looks for names by plain rules. Nil to go by the model alone.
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
    /// - Parameters:
    ///   - isAsking: false to work with what is known and leave the rest in `open`, for whoever asks at their own pace
    ///     with `ask`.
    public func read(
        _ project: Project, answers: [AuthorAnswer] = [], cache: ReadingCache = ReadingCache(), isAsking: Bool = true
    ) async -> Reading {
        let blocks = Pieces.blocks(of: project)
        let pieces = Pieces.cut(blocks, wordLimit: limits.wordsPerPiece)
        var report = ReadingReport()
        var next = ReadingCache()
        report.pieces = pieces.count

        var claims: [WorldID: [Claim]] = [:], open: [OpenPassage] = []
        look(blocks, pieces, cache.seen, &next)
        choose(blocks, pieces, next.seen, &report) { claims[$0, default: []].append($1) }
        var failures = 0, isUnavailable = suggester == nil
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
                        throw isUnavailable ? ModelProblem.unavailable : .notAsked
                    }
                    if suggester != nil { report.asked += 1 }
                    answer = ReadingCache.Answer(passage: passage, asker: asker, suggestion: try await ask(left))
                    failures = 0
                } catch {
                    let problem = ModelProblem(error)
                    open.append(left)
                    switch problem {
                    case _ where problem.isWithoutModel: (failures, isUnavailable) = (limits.failuresBeforeStopping, true)
                    case .tooSlow, .failed: failures += 1
                    default: break
                    }
                    report.unread.append(ReadingReport.Unread(
                        section: left.section, blocks: left.blocks, problem: problem, usedOlderAnswer: known != nil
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
                report.secondOpinionProblem = ModelProblem(error)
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

    /// Notes how the words with a capital are used in each passage, or takes it from what was kept.
    private func look(_ blocks: [ReadBlock], _ pieces: [Piece], _ known: [String: ReadingCache.Seen], _ cache: inout ReadingCache) {
        guard let eyes = finder?.eyes() else { return }
        for piece in pieces {
            if Task.isCancelled { return }
            let language = piece.request.language.description, here = blocks[piece.blocks]
            let roles = Set(here.map(\.role)) == [.text] ? "" : here.map(\.role.rawValue).joined(separator: " ")
            let passage = ReadingCache.fingerprint(language, piece.request.passage), by = eyes.fingerprint(language) + roles
            cache.seen[piece.key] = known[piece.key].flatMap { $0.passage == passage && $0.by == by ? $0 : nil }
                ?? ReadingCache.Seen(passage: passage, by: by, names: eyes.look(at: here))
        }
    }

    /// Finds names by plain rules in all of it, whether a model has read it or not. What they find depends on the text alone,
    /// so a model that reads further never makes a name go.
    private func choose(
        _ blocks: [ReadBlock], _ pieces: [Piece], _ seen: [String: ReadingCache.Seen], _ report: inout ReadingReport, _ add: (WorldID, Claim) -> Void
    ) {
        struct Text: Hashable { var world: WorldID, language: LanguageTag }
        var passedOver: Set<String> = [], texts: [Text] = []
        func text(_ piece: Piece) -> Text { Text(world: piece.world, language: piece.request.language) }
        for piece in pieces where !texts.contains(text(piece)) { texts.append(text(piece)) }
        for one in texts {
            let pieces = pieces.filter { text($0) == one }
            var ordinary: Set<String> = []
            for piece in pieces { for block in blocks[piece.blocks] { for word in block.words where word.isLowercase { ordinary.insert(word.key) } } }
            let signs = pieces.map { seen[$0.key]?.names ?? [:] }
            let choice = NameChoice(signs, language: one.language.description, ordinary: ordinary)
            for (piece, signs) in zip(pieces, signs) where !signs.isEmpty {
                add(one.world, Claim(blocks: piece.blocks, suggestion: Suggestion(names: choice.names(in: signs)), isFromRules: true))
            }
            passedOver.formUnion(choice.passedOver)
        }
        report.passedOver = passedOver.sorted()
    }

    /// Asks about one passage. Keep the answer with `ReadingCache.keep`, and the next reading uses it.
    public func ask(_ passage: OpenPassage) async throws(ModelProblem) -> Suggestion {
        guard let suggester else { throw .unavailable }
        do {
            return try await withDeadline(limits.timePerPiece) { try await suggester.suggest(passage.request) }
        } catch {
            throw ModelProblem(error)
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
    /// What one model said, to be put away while another one is asked. Identities are not part of it, because they stay.
    public struct Answers: Codable, Hashable, Sendable {
        var all: [String: Answer]
        /// Which model it was. Nil if it said nothing.
        public var asker: String? { all.values.first { !$0.asker.isEmpty }?.asker }
    }

    public var said: Answers { Answers(all: answers) }

    /// Takes earlier answers for these passages. Where there are none, what is here stays until something newer comes.
    public mutating func bringBack(_ earlier: Answers) { answers.merge(earlier.all) { $1 } }

    /// Keeps what the model said about a passage.
    public mutating func keep(_ suggestion: Suggestion, about passage: OpenPassage) {
        answers[passage.key] = Answer(passage: passage.fingerprint, asker: passage.asker, suggestion: suggestion)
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
        race.finish(.failure(ModelProblem.tooSlow))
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
