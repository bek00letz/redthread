import ProjectModel
import StoryMemory

/// "Three years later" is 3 years. The amount is nil when the words leave it open, as in "some weeks later".
public struct Distance: Hashable, Sendable, CustomStringConvertible {
    public enum Unit: Int, Hashable, Sendable { case day, week, month, year }

    public var amount: Int?
    /// The most it can be, for "two or three days". Nil when the amount is all there is.
    public var upTo: Int?
    public var unit: Unit
    public var isLater: Bool
    /// "Almost three years later". Counts only as an order.
    public var isRough: Bool

    public init(_ amount: Int?, upTo: Int? = nil, _ unit: Unit, isLater: Bool = true, isRough: Bool = false) {
        self.amount = amount
        self.upTo = upTo
        self.unit = unit
        self.isLater = isLater
        self.isRough = isRough
    }

    public var description: String {
        "\(isLater ? "+" : "-")\(amount.map(String.init) ?? "?")\(upTo.map { "..\($0)" } ?? "") \(unit)\(amount == 1 && upTo == nil ? "" : "s")"
    }

    /// The days this leads to. A distance is no more exact than its unit: years lead to a calendar year, months to
    /// a month, weeks to the seven days around, and only days to a day.
    func days(from base: ClosedRange<DayNumber>) -> ClosedRange<DayNumber>? {
        guard let amount, !isRough else { return nil }
        let most = max(amount, upTo ?? amount), first = isLater ? amount : -most, last = isLater ? most : -amount
        switch unit {
        case .day: return base.lowerBound + first...base.upperBound + last
        case .week: return base.lowerBound + first * 7 - 3...base.upperBound + last * 7 + 3
        case .month:
            let low = Days.civil(Days.adding(years: 0, months: first, to: base.lowerBound))
            let high = Days.civil(Days.adding(years: 0, months: last, to: base.upperBound))
            return Days.number(low.year, low.month, 1)...Days.number(high.year, high.month, Days.length(high.year, high.month))
        case .year:
            return Days.year(Days.civil(base.lowerBound).year + first...Days.civil(base.upperBound).year + last)
        }
    }
}

extension Distance {
    /// "A year and a half", for a unit that stands for so many of its kind. The half is taken loosely, so it is a stretch.
    func andAHalf(of times: Int) -> Distance? {
        guard let amount else { return nil }
        var result = self
        if times > 1 {
            let middle = amount + times / 2, slack = max(1, times / 10)
            (result.amount, result.upTo) = (middle - slack, middle + slack)
        } else {
            switch unit {
            case .day: result.upTo = amount + 1
            case .week: (result.amount, result.upTo, result.unit) = (amount * 7 + 2, amount * 7 + 5, .day)
            case .month: (result.amount, result.upTo, result.unit) = (amount * 30 + 10, amount * 30 + 20, .day)
            case .year: (result.amount, result.upTo, result.unit) = (amount * 12 + 3, amount * 12 + 9, .month)
            }
        }
        return result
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

/// What a number that looks like a year clearly is instead.
public enum OtherUse: Hashable, Sendable {
    /// "1911 Mill Lane"
    case house
    /// "1900 people", "1850 metres", "1911%"
    case amount
    case money
    /// "Room 1812", "Flight 2035"
    case label
    /// Part of a name the memory knows.
    case name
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
    /// Only for what is in `TimeReading.unread`: why it is no date. Nil when it may be one.
    public var otherUse: OtherUse?
    /// It could be a date, but no rule understood it. The meaning is then only what it would be.
    var isUnread = false
    /// It stands at the head of an entry, a letter or a scene and says when that was written or happens: "3 May. Ulm."
    var isHead = false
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
