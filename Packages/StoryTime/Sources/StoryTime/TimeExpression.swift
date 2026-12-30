import ProjectModel
import StoryMemory

/// "Three years later" is 3 years. The amount is nil when the words leave it open, as in "some weeks later".
public struct Distance: Hashable, Sendable, CustomStringConvertible {
    public enum Unit: Int, Hashable, Sendable { case day, week, month, year }

    public var amount: Int?
    public var unit: Unit
    public var isLater: Bool
    /// "Almost three years later". Counts only as an order.
    public var isRough: Bool

    public init(_ amount: Int?, _ unit: Unit, isLater: Bool = true, isRough: Bool = false) {
        self.amount = amount
        self.unit = unit
        self.isLater = isLater
        self.isRough = isRough
    }

    public var description: String {
        "\(isLater ? "+" : "-")\(amount.map(String.init) ?? "?") \(unit)\(amount == 1 ? "" : "s")"
    }

    /// The days this leads to. A distance is no more exact than its unit: years lead to a calendar year, months to
    /// a month, weeks to the seven days around, and only days to a day.
    func days(from base: ClosedRange<DayNumber>) -> ClosedRange<DayNumber>? {
        guard let amount, !isRough else { return nil }
        let steps = isLater ? amount : -amount
        switch unit {
        case .day: return base.lowerBound + steps...base.upperBound + steps
        case .week: return base.lowerBound + steps * 7 - 3...base.upperBound + steps * 7 + 3
        case .month:
            let low = Days.civil(Days.adding(years: 0, months: steps, to: base.lowerBound))
            let high = Days.civil(Days.adding(years: 0, months: steps, to: base.upperBound))
            return Days.number(low.year, low.month, 1)...Days.number(high.year, high.month, Days.length(high.year, high.month))
        case .year:
            return Days.year(Days.civil(base.lowerBound).year + steps...Days.civil(base.upperBound).year + steps)
        }
    }
}

public enum TimeMeaning: Hashable, Sendable, CustomStringConvertible {
    case date(StoryDate)
    case distance(Distance)
    /// "That winter", "the same day": the time already spoken of. The unit is nil for a season or a part of the day.
    case same(Distance.Unit?, StoryDate)
    /// "She was nine." More than one for "in his forties".
    case age(ClosedRange<Int>)
    /// "When she was nine": the age says when something was.
    case atAge(ClosedRange<Int>)
    /// Words that say nothing about time, which the author pointed to in an answer.
    case event

    public var description: String {
        func ages(_ range: ClosedRange<Int>) -> String {
            range.count == 1 ? "\(range.lowerBound)" : "\(range.lowerBound)..\(range.upperBound)"
        }
        switch self {
        case .date(let date): return date.description
        case .distance(let distance): return distance.description
        case .same(let unit, let date): return "same " + (unit.map { "\($0)" } ?? date.description)
        case .age(let range): return "age " + ages(range)
        case .atAge(let range): return "at age " + ages(range)
        case .event: return "event"
        }
    }
}

/// Whose age or birth it is.
public enum Who: Hashable, Sendable {
    case item(ItemID)
    /// "I" outside speech. Known only within one section, because the next may have another narrator.
    case narrator(SectionID)
}

/// Who says it, and how. Only what is told as having happened counts when looking for what doesn't fit.
public enum Telling: Hashable, Sendable {
    case narrated
    /// Told as already past: "in 1899 he had dug the basin".
    case remembered
    case letter
    /// Inside quotation marks, or reported. People get dates wrong, and they lie.
    case spoken
    /// A dream, a tale, a memory, a plan or a condition.
    case imagined

    var isTold: Bool { self != .spoken && self != .imagined }
}

/// Words in the text that say something about time.
public struct TimeExpression: Hashable, Sendable, Identifiable {
    /// The paragraph, the words, and which time they appear there. The same in the next reading unless they change.
    public struct ID: Hashable, Sendable {
        public var block: BlockID
        public var words: ExactString
        public var number: Int
    }

    public enum Event: Hashable, Sendable { case born, left, arrived }

    public var id: ID
    public var section: SectionID
    public var world: WorldID
    public var passage: Passage
    public var meaning: TimeMeaning
    /// Nil when the text doesn't say it plainly.
    public var who: Who?
    /// What happened then, when the words say it plainly.
    public var event: Event?
    public var telling: Telling
    /// Whether the words mean this at all. Never certain: only an answer from the author is.
    public var judgement: Judgement
    /// The sentence names a war, a coronation or the like, so this may be real history.
    public var mayBeHistory: Bool
    /// Order within the section.
    var sentence: Int
    /// "Three years after 1911": counted from the date that follows.
    var countsFromNext: Bool
    /// "Three years after the fire": counted from something these rules can't place.
    var countsFromWords: Bool
    /// "Three years ago": counted from where the story is, not from a date just spoken of.
    var countsFromNow: Bool

    var date: StoryDate? { if case .date(let date) = meaning { date } else { nil } }
}
