import ProjectModel
import StoryMemory

/// Something the author said about time. Answers always win, and a later one replaces an earlier one about the same
/// words. They name passages, so they still hold after a new reading.
public enum TimeAnswer: Hashable, Sendable {
    /// Everything in this story world is counted from this date.
    case anchor(Passage)
    /// This distance, "that winter" or date without a year is counted from there. The second passage may be any words, such as "the fire".
    case distance(Passage, from: Passage)
    /// This really happened then. It stays when the story moves.
    case realHistory(Passage)
    case notADate(Passage)
    /// This age is somebody else's, or nobody's.
    case notTheirs(Passage, ItemID?)
    case sameTime(Passage, Passage)
    /// For a real person in an invented story, `isReal` keeps the date where it is.
    case born(ItemID, StoryDate, isReal: Bool, in: WorldID)
    /// These don't match, and that's how it should be.
    case fits([Passage])
}

/// A point in the story: some words in the text, or a birth.
public enum MomentID: Hashable, Sendable {
    case words(TimeExpression.ID)
    case birth(Who)
}

/// Where a moment is on the timeline.
public enum Placement: Hashable, Sendable, CustomStringConvertible {
    case exact(DayNumber)
    case range(ClosedRange<DayNumber>)
    /// Only the order is known.
    case after(MomentID)
    case before(MomentID)
    case unknown

    init(_ days: ClosedRange<DayNumber>) { self = days.count == 1 ? .exact(days.lowerBound) : .range(days) }

    public var days: ClosedRange<DayNumber>? {
        switch self {
        case .exact(let day): day...day
        case .range(let range): range
        case .after, .before, .unknown: nil
        }
    }

    public var description: String {
        func text(_ day: DayNumber) -> String {
            let date = Days.civil(day)
            return StoryDate(date.year, date.month, date.day).description
        }
        switch self {
        case .exact(let day): return text(day)
        case .range(let range):
            let low = Days.civil(range.lowerBound), high = Days.civil(range.upperBound)
            if low.day == 1, high.day == Days.length(high.year, high.month) {
                if low.month == 1, high.month == 12 { return low.year == high.year ? "\(low.year)" : "\(low.year)..\(high.year)" }
                if low.month == high.month, low.year == high.year { return StoryDate(low.year, low.month).description }
            }
            return text(range.lowerBound) + ".." + text(range.upperBound)
        case .after: return "after"
        case .before: return "before"
        case .unknown: return "?"
        }
    }
}

public struct Moment: Hashable, Sendable, Identifiable {
    public enum Movement: Hashable, Sendable {
        /// Part of the story, so it moves with the anchor.
        case withTheStory
        /// Real history. It never moves.
        case fixed
        /// A war or a coronation is named beside it, somebody says it, or it is in a dream or a tale.
        case undecided
    }

    public var id: MomentID
    public var world: WorldID
    /// Nil for a birth.
    public var expression: TimeExpression?
    public var placement: Placement
    /// How sure the placement is: as sure as the weakest thing it rests on.
    public var judgement: Judgement
    /// What it was worked out from. Following these never leads back here.
    public var dependsOn: [MomentID]
    public var movement: Movement
}

/// Something that doesn't seem to match. A question for the author, never an error.
public struct Mismatch: Hashable, Sendable {
    public enum Reason: Hashable, Sendable {
        /// The age and the birth, or two ages, don't belong to one person.
        case age
        /// The date isn't that weekday.
        case weekday
        /// There is no such day.
        case noSuchDay
        /// Arriving comes before leaving.
        case journey
        /// The author said these are the same time, but their dates differ.
        case notTheSameTime
    }

    public var reason: Reason
    /// Two passages, or one if both sides are in it.
    public var passages: [Passage]
    /// Whose age it is, or whose journey.
    public var who: Who?

    public init(reason: Reason, passages: [Passage], who: Who? = nil) {
        self.reason = reason
        self.passages = passages
        self.who = who
    }
}

/// A distance, or a date without its year, whose starting point the text doesn't say plainly.
public struct OpenDistance: Hashable, Sendable {
    public var passage: Passage
    /// What it may be counted from, the nearest first. Often empty.
    public var candidates: [MomentID]
}

/// Where everything in the text is in time, worked out afresh each time from the reading and the answers.
public struct Timeline: Hashable, Sendable {
    /// In reading order, with the births after them.
    public internal(set) var moments: [Moment] = []
    /// One in each story world that has a date. The first plain date, unless the author chose another.
    public internal(set) var anchors: [WorldID: MomentID] = [:]
    public internal(set) var mismatches: [Mismatch] = []
    public internal(set) var openDistances: [OpenDistance] = []
    /// Answers whose words can't be found any more, or which contradict another answer. Nothing is lost; ask the author.
    public internal(set) var unplacedAnswers: [TimeAnswer] = []

    let input: Input
    private let positions: [MomentID: Int]

    /// What a timeline is worked out from. `changes` is empty unless this is a look at what would follow from one.
    struct Input: Hashable, Sendable {
        /// All in reading order, with what was not understood.
        var words: [TimeExpression]
        var answers: [TimeAnswer]
        var isFactual: Bool
        var changes = Changes()
        /// Every scene of the book that has been written, in order.
        var scenes: [TimeOrder.Written] = []
        /// Whose papers a paragraph belongs to, where a line above it says so.
        var hands: [BlockID: String] = [:]

        var expressions: [TimeExpression] { words.filter { !$0.isUnread } }

        /// Whether two paragraphs are known to be somebody else's papers.
        func isOtherHand(_ one: BlockID, _ other: BlockID) -> Bool {
            guard let one = hands[one], let other = hands[other] else { return false }
            return one != other
        }
    }

    public init(_ reading: TimeReading, answers: [TimeAnswer] = []) {
        let scenes = reading.scenes
        self.init(Input(
            words: reading.words(with: answers), answers: answers, isFactual: reading.isFactual, scenes: scenes,
            hands: scenes.reduce(into: [:]) { $0.merge($1.hands) { one, _ in one } }
        ))
    }

    init(_ input: Input) {
        self.input = input
        var builder = TimelineBuilder(input)
        let result = builder.build()
        moments = result.moments
        anchors = result.anchors
        mismatches = result.mismatches
        openDistances = result.openDistances
        unplacedAnswers = result.unplacedAnswers
        positions = Dictionary(result.moments.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    public subscript(id: MomentID) -> Moment? { positions[id].map { moments[$0] } }

    /// The moment these words are about.
    public func moment(at passage: Passage) -> Moment? {
        moments.first { $0.expression.map { $0.passage.block == passage.block && $0.passage.range.overlaps(passage.range) } ?? false }
    }
}

extension Passage {
    /// Whether an answer about the other passage is about these words.
    func isMeant(by other: Passage) -> Bool {
        let words = quote.string, said = other.quote.string
        return block == other.block && range.overlaps(other.range) && (words.contains(said) || said.contains(words))
    }
}

extension TimeReading {
    /// All words in reading order. A number that was not understood is a date once the author answers something about it.
    func words(with answers: [TimeAnswer]) -> [TimeExpression] {
        let passages = Dictionary(grouping: answers.flatMap { answer -> [Passage] in
            switch answer {
            case .anchor(let one), .realHistory(let one), .notADate(let one), .notTheirs(let one, _): [one]
            case .distance(let one, let two), .sameTime(let one, let two): [one, two]
            case .born, .fits: []
            }
        }, by: \.block)
        let words = order.flatMap { known[$0]?.found ?? [] }.map { one in
            var one = one
            if one.isUnread, passages[one.passage.block]?.contains(where: one.passage.isMeant) ?? false { one.isUnread = false }
            return one
        }
        return words + wordsPointedTo(by: answers, besides: words)
    }

    /// Words without a time that an answer points to, such as "the fire", as long as they are still there.
    private func wordsPointedTo(by answers: [TimeAnswer], besides words: [TimeExpression]) -> [TimeExpression] {
        let passages = answers.flatMap { answer -> [Passage] in
            switch answer {
            case .distance(_, let from): [from]
            case .sameTime(let one, let two): [one, two]
            default: []
            }
        }
        var result: [TimeExpression] = []
        for passage in passages {
            let taken = (words + result).contains { !$0.isUnread && $0.passage.block == passage.block && $0.passage.range.overlaps(passage.range) }
            guard !taken, let known = order.lazy.compactMap({ self.known[$0] }).first(where: { $0.section.block(passage.block) != nil }),
                  let text = known.section.block(passage.block)?.plainText.utf16, passage.range.upperBound <= text.count,
                  text.dropFirst(passage.range.lowerBound).prefix(passage.range.count).elementsEqual(passage.quote.string.utf16)
            else { continue }
            result.append(TimeExpression(
                id: .init(block: passage.block, words: passage.quote, number: -1 - passage.range.lowerBound), section: known.section.id,
                world: known.world, passage: passage, meaning: .event, telling: .narrated, judgement: .author, mayBeHistory: false,
                sentence: -1, countsFromNext: false, countsFromWords: false, countsFromNow: false
            ))
        }
        return result
    }
}
