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
    /// - Parameters:
    ///   - isAsking: false to work with what is known and leave the rest in `open`, for whoever asks at their own pace
    ///     with `ask`.
    ///   - obstacle: only without asking. Why no model will read a passage, as far as the caller knows, or nil if one will.
    ///     It decides where the plain rules speak. `tooSlow` and `failed` mean here that the caller has given up on it for now.
    public func read(
        _ project: Project, answers: [AuthorAnswer] = [], cache: ReadingCache = ReadingCache(), isAsking: Bool = true,
        obstacle: @Sendable (OpenPassage) -> SuggesterProblem? = { _ in nil }
    ) async -> Reading {
        let blocks = Pieces.blocks(of: project)
        let pieces = Pieces.cut(blocks, wordLimit: limits.wordsPerPiece)
        var report = ReadingReport()
        var next = ReadingCache()
        report.pieces = pieces.count

        var claims: [WorldID: [Claim]] = [:], open: [OpenPassage] = [], prospects: [String: Prospect] = [:]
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
                        throw isUnavailable ? SuggesterProblem.unavailable : isAsking ? .notAsked : obstacle(left) ?? .notAsked
                    }
                    if suggester != nil { report.asked += 1 }
                    answer = ReadingCache.Answer(passage: passage, asker: asker, suggestion: try await ask(left))
                    failures = 0
                } catch {
                    let problem = SuggesterProblem(error)
                    open.append(left)
                    prospects[piece.key] = problem.prospect(isAsking: isAsking)
                    switch problem {
                    case .unavailable: (failures, isUnavailable) = (limits.failuresBeforeStopping, true)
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
        next.shown = cache.shown
        search(blocks, pieces, unread: prospects, &next, &report) { claims[$0, default: []].append($1) }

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

    /// Looks for names by plain rules in what no model will read. Where one still will, they are silent, so that no name
    /// appears only to go again.
    ///
    /// | A name found by the rules | |
    /// |---|---|
    /// | stands in a passage a model will still read | Not shown, unless it was shown before |
    /// | was shown before, and an unread passage has it that a model could read | Stays |
    /// | was left out by a model wherever it read it | Not shown |
    /// | anything else | Shown |
    private func search(
        _ blocks: [ReadBlock], _ pieces: [Piece], unread: [String: Prospect], _ cache: inout ReadingCache, _ report: inout ReadingReport,
        _ add: (WorldID, Claim) -> Void
    ) {
        struct Text: Hashable { var world: WorldID, language: LanguageTag }
        let before = Set(cache.shown)
        guard let finder, !unread.isEmpty, !before.isEmpty || unread.values.contains(where: { $0 != .soon }) else {
            // Everything was read, or everything will be and nothing was shown yet.
            cache.shown = []
            return
        }
        let eyes = finder.eyes()
        func text(_ piece: Piece) -> Text { Text(world: piece.world, language: piece.request.language) }
        var texts: [Text] = [], shown: Set<String> = [], passedOver: Set<String> = []
        for piece in pieces where unread[piece.key] != nil && !texts.contains(text(piece)) { texts.append(text(piece)) }
        for one in texts {
            let pieces = pieces.filter { text($0) == one }, language = one.language.description
            let asker = eyes.fingerprint(language)
            var ordinary: Set<String> = []
            for piece in pieces {
                if Task.isCancelled { return }
                let here = blocks[piece.blocks], roles = Set(here.map(\.role)) == [.text] ? "" : here.map(\.role.rawValue).joined(separator: " ")
                let passage = ReadingCache.fingerprint(language, piece.request.passage), by = asker + roles
                if cache.seen[piece.key].map({ $0.passage != passage || $0.by != by }) ?? true {
                    cache.seen[piece.key] = ReadingCache.Seen(passage: passage, by: by, names: eyes.look(at: here))
                    cache.noteLeftOut(piece.key)
                }
                for block in here { for word in block.words where word.isLowercase { ordinary.insert(word.key) } }
            }
            let choice = NameChoice(pieces.map { cache.seen[$0.key]!.names }, language: language, ordinary: ordinary)
            let answers = pieces.compactMap { cache.answers[$0.key] }
            let leftOut = Set(answers.flatMap { $0.leftOut ?? [] }).filter { name in !answers.contains { $0.suggestion.names(name) } }

            // Which words the unread passages have. More than the signs, because "Mara slept." alone is no sign of a name.
            let left: [(Piece, Prospect, Set<String>)] = pieces.compactMap { piece in
                unread[piece.key].map { (piece, $0, Set(blocks[piece.blocks].flatMap { $0.words.lazy.map(\.key) })) }
            }
            func id(_ name: String) -> String { "\(one.world)\n\(language)\n\(name)" }
            typealias Written = [(word: String, inCapitals: String)]
            func has(_ words: Set<String>, _ name: Written) -> Bool { name.allSatisfy { words.contains($0.word) || words.contains($0.inCapitals) } }
            var stays: [(name: Suggestion.Name, words: Written)] = [], silent = leftOut
            for name in choice.names {
                let written = Words.read(name.written).map { (word: $0.key, inCapitals: $0.key.uppercased()) }
                if before.contains(id(name.written)), left.contains(where: { $0.1 != .never && has($0.2, written) }) {
                    stays.append((name, written))
                    silent.remove(name.written)
                } else if left.contains(where: { $0.1 == .soon && has($0.2, written) }) { silent.insert(name.written) }
            }
            for (piece, _, words) in left {
                var names = choice.names(in: cache.seen[piece.key]!.names).filter { !silent.contains($0.written) }
                // One that stays counts wherever it is written, also without a sign.
                for (name, written) in stays where has(words, written) && !names.contains(name) {
                    guard let form = Form(written: name.written), piece.blocks.contains(where: { index in
                        blocks[index].words.indices.contains { form.match(in: blocks[index], at: $0) != nil }
                    }) else { continue }
                    names.append(name)
                }
                add(piece.world, Claim(blocks: piece.blocks, suggestion: Suggestion(names: names), isFromRules: true))
                shown.formUnion(names.map { id($0.written) })
            }
            passedOver.formUnion(choice.passedOver)
            let searched = Set(left.lazy.filter { $0.1 != .soon }.flatMap { blocks[$0.0.blocks].map(\.id) })
            for index in report.unread.indices where report.unread[index].blocks.first.map(searched.contains) == true { report.unread[index].wasSearched = true }
        }
        cache.shown = shown.sorted()
        report.passedOver = passedOver.sorted()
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

/// Whether a model will read a passage it hasn't read.
private enum Prospect {
    /// It is there and hasn't come to it, or will try again.
    case soon
    /// Not now, but one day it may: once there is a model, or after a new start.
    case perhapsLater
    /// Not these words.
    case never
}

extension SuggesterProblem {
    /// - Parameter isAsking: whether this came from asking just now. Otherwise the caller says so, who won't ask again for now.
    fileprivate func prospect(isAsking: Bool) -> Prospect {
        switch self {
        case .notAsked: .soon
        case .tooSlow, .failed: isAsking ? .soon : .perhapsLater
        case .unavailable: .perhapsLater
        case .refused, .unreadable, .unsupportedLanguage: .never
        }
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
