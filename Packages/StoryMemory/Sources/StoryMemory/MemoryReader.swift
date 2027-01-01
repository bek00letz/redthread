import Foundation
import LanguageModels
import ProjectModel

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
    /// What is still to be asked, in reading order. The same passages as in `report.unread`, those together
    /// that are asked about together.
    public var open: [OpenPassage]
}

/// A few paragraphs the model has not read as they are now, or several such passages that follow each other and are asked
/// about together. Each keeps an answer of its own, so what changes later is asked about by itself.
public struct OpenPassage: Hashable, Sendable, Identifiable {
    /// The same for the same words, language and model.
    public var id: String
    public var section: SectionID
    public var blocks: [BlockID]
    public var request: SuggestionRequest
    fileprivate var key: String
    fileprivate var fingerprint: String
    fileprivate var asker: String
    /// Each passage by itself. Empty if it is one.
    fileprivate var parts: [OpenPassage] = []

    /// Every passage in it by itself.
    public var each: [OpenPassage] { parts.isEmpty ? [self] : parts }

    /// What to ask instead after this problem, so that a passage a model won't read doesn't take its neighbours along. Empty if
    /// there is nothing to take apart, or the problem isn't the text.
    public func apart(after problem: ModelProblem) -> [OpenPassage] {
        switch problem {
        case .refused, .unreadable, .tooLong: parts
        case .noModel, .notThisMac, .switchedOff, .downloading, .unavailable, .unsupportedLanguage, .tooSlow, .failed, .notAsked: []
        }
    }

    fileprivate init(id: String, section: SectionID, blocks: [BlockID], request: SuggestionRequest, key: String, fingerprint: String, asker: String) {
        (self.id, self.section, self.blocks, self.request, self.key, self.fingerprint, self.asker) = (id, section, blocks, request, key, fingerprint, asker)
    }

    fileprivate init(_ parts: [OpenPassage]) {
        self = parts[0]
        if parts.count == 1 { return }
        self.parts = parts
        blocks = parts.flatMap(\.blocks)
        request = SuggestionRequest(passages: parts.flatMap(\.request.passages), language: request.language)
        id = ReadingCache.fingerprint(parts.map(\.id).joined(separator: " "))
    }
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
    ///   - apart: passages that are asked about by themselves, by `OpenPassage.id`, also if the model takes more at once.
    public func read(
        _ project: Project, answers: [AuthorAnswer] = [], cache: ReadingCache = ReadingCache(), isAsking: Bool = true, apart: Set<OpenPassage.ID> = []
    ) async -> Reading {
        let blocks = Pieces.blocks(of: project)
        let pieces = Pieces.cut(blocks, wordLimit: limits.wordsPerPiece)
        var report = ReadingReport()
        var next = ReadingCache()
        report.pieces = pieces.count

        var claims: [WorldID: [Claim]] = [:]
        look(blocks, pieces, cache.seen, &next)
        choose(blocks, pieces, next.seen, &report) { claims[$0, default: []].append($1) }
        // Without a model, an answer any model gave for these same words is still an answer.
        let asker = suggester?.fingerprint, left = pieces.map { piece -> OpenPassage? in
            let passage = ReadingCache.fingerprint(piece.request.language.description, piece.request.passage), by = asker ?? ""
            if let known = cache.answers[piece.key], known.passage == passage, asker == nil || known.asker == asker { return nil }
            return OpenPassage(
                id: ReadingCache.fingerprint(passage, by), section: blocks[piece.blocks.lowerBound].section,
                blocks: blocks[piece.blocks].map(\.id), request: piece.request, key: piece.key, fingerprint: passage, asker: by
            )
        }
        report.reused = left.count { $0 == nil }
        var problems: [String: ModelProblem] = [:], fresh = ReadingCache()
        if isAsking { await ask(together(left, pieces, blocks, apart), &report, &problems, &fresh) }
        for (piece, left) in zip(pieces, left) {
            let known = cache.answers[piece.key]
            if let left, fresh.answers[piece.key] == nil {
                report.unread.append(ReadingReport.Unread(
                    section: left.section, blocks: left.blocks, problem: problems[left.key] ?? (suggester == nil ? .unavailable : .notAsked), usedOlderAnswer: known != nil
                ))
            }
            guard let answer = fresh.answers[piece.key] ?? known else { continue }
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
        let open = zip(pieces, left).map { fresh.answers[$0.key] == nil ? $1 : nil }
        return Reading(record: result.record, report: report, cache: next, open: together(open, pieces, blocks, apart))
    }

    /// Puts passages that follow each other in one chapter into one question, as far as the model takes them.
    private func together(_ open: [OpenPassage?], _ pieces: [Piece], _ blocks: [ReadBlock], _ apart: Set<OpenPassage.ID>) -> [OpenPassage] {
        let most = suggester?.wordsAtOnce ?? 0
        var result: [[OpenPassage]] = [], words = 0, last: Int?
        for (index, passage) in open.enumerated() {
            guard let passage else { continue }
            let here = blocks[pieces[index].blocks].reduce(0) { $0 + $1.words.count }, isAlone = apart.contains(passage.id)
            if !isAlone, let last, last == index - 1, words + here <= most, let before = result.last?.last, before.section == passage.section,
               before.request.language == passage.request.language, pieces[last].world == pieces[index].world {
                result[result.count - 1].append(passage)
                words += here
            } else {
                result.append([passage])
                words = here
            }
            last = isAlone ? nil : index
        }
        return result.map(OpenPassage.init)
    }

    /// Asks one after the other, until too many failed.
    private func ask(_ passages: [OpenPassage], _ report: inout ReadingReport, _ problems: inout [String: ModelProblem], _ fresh: inout ReadingCache) async {
        guard suggester != nil else { return }
        var left = passages[...], failures = 0
        while let passage = left.popFirst(), !Task.isCancelled {
            report.asked += 1
            do {
                fresh.keep(try await withDeadline(limits.timePerPiece) { try await ask(passage) }, about: passage)
                failures = 0
            } catch {
                let problem = ModelProblem(error), apart = passage.apart(after: problem)
                left = apart + left
                if apart.isEmpty { for one in passage.each { problems[one.key] = problem } }
                if problem.isWithoutModel {
                    for one in left.flatMap(\.each) { problems[one.key] = .unavailable }
                    return
                }
                if [.tooSlow, .failed].contains(problem) { failures += 1 }
                if failures >= limits.failuresBeforeStopping { return }
            }
        }
    }

    /// Notes how the words with a capital are used in each passage, or takes it from what was kept.
    private func look(_ blocks: [ReadBlock], _ pieces: [Piece], _ known: [String: ReadingCache.Seen], _ cache: inout ReadingCache) {
        guard let eyes = finder?.eyes() else { return }
        for piece in pieces {
            if Task.isCancelled { return }
            let language = piece.request.language.description, here = blocks[piece.blocks]
            let roles = Set(here.map(\.role)) == [.text] ? "" : here.map(\.role.rawValue).joined(separator: " ")
            // Italics may show a name, and the words alone don't say where they are.
            let italics = here.contains { !$0.emphasised.isEmpty } ? here.map { $0.emphasised.map { "\($0.lowerBound)-\($0.upperBound)" }.joined(separator: ",") }.joined(separator: " ") : ""
            let passage = ReadingCache.fingerprint(language, piece.request.passage), by = eyes.fingerprint(language) + roles + italics
            cache.seen[piece.key] = known[piece.key].flatMap { $0.passage == passage && $0.by == by ? $0 : nil }
                ?? ReadingCache.Seen(passage: passage, by: by, eyes.look(at: here))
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
            let looks = pieces.map { seen[$0.key]?.look ?? NameFinder.Look() }
            let choice = NameChoice(looks, language: one.language.description, ordinary: ordinary)
            for (piece, look) in zip(pieces, looks) where !look.isEmpty {
                add(one.world, Claim(blocks: piece.blocks, suggestion: Suggestion(names: choice.names(in: look)), isFromRules: true))
            }
            passedOver.formUnion(choice.passedOver)
        }
        report.passedOver = passedOver.sorted()
    }

    /// Asks about one passage. Keep the answer with `ReadingCache.keep`, and the next reading uses it. Whoever calls this decides
    /// how long it may take.
    public func ask(_ passage: OpenPassage) async throws(ModelProblem) -> Suggestion {
        guard let suggester else { throw .unavailable }
        do {
            return try await suggester.suggest(passage.request)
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

    /// Keeps what the model said. Each passage gets all of it, because the reading uses only names that stand in the passage, and
    /// sees in the whole answer whether the model filed everybody under one person.
    public mutating func keep(_ suggestion: Suggestion, about passage: OpenPassage) {
        for one in passage.each { answers[one.key] = Answer(passage: one.fingerprint, asker: one.asker, suggestion: suggestion) }
    }
}
