/// A day as a number, counted from 1 January 1970. The calendar is today's, carried back to before it existed.
public typealias DayNumber = Int

public enum Weekday: Int, Hashable, Sendable, CaseIterable {
    case monday = 1, tuesday, wednesday, thursday, friday, saturday, sunday
}

public enum Season: Int, Hashable, Sendable, CaseIterable {
    case spring = 1, summer, autumn, winter
}

public enum DayPart: Int, Hashable, Sendable, CaseIterable {
    case dawn = 1, morning, noon, afternoon, evening, night, midnight
}

/// Arithmetic with days. The conversions follow the date algorithms Howard Hinnant gave to the public domain.
enum Days {
    static func number(_ year: Int, _ month: Int, _ day: Int) -> DayNumber {
        let shifted = month <= 2 ? year - 1 : year
        let era = floorDivide(shifted, 400), ofEra = shifted - era * 400
        let ofYear = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        return era * 146_097 + ofEra * 365 + ofEra / 4 - ofEra / 100 + ofYear - 719_468
    }

    static func civil(_ number: DayNumber) -> (year: Int, month: Int, day: Int) {
        let shifted = number + 719_468
        let era = floorDivide(shifted, 146_097), ofEra = shifted - era * 146_097
        let year = (ofEra - ofEra / 1460 + ofEra / 36_524 - ofEra / 146_096) / 365
        let ofYear = ofEra - (365 * year + year / 4 - year / 100)
        let index = (5 * ofYear + 2) / 153
        let month = index < 10 ? index + 3 : index - 9
        return (year + era * 400 + (month <= 2 ? 1 : 0), month, ofYear - (153 * index + 2) / 5 + 1)
    }

    /// The same words read in the calendar used in Russia until 1918 and in Britain until 1752.
    static func oldCalendar(_ year: Int, _ month: Int, _ day: Int) -> DayNumber {
        let shift = (14 - month) / 12, y = year + 4800 - shift, m = month + 12 * shift - 3
        return day + (153 * m + 2) / 5 + 365 * y + floorDivide(y, 4) - 32_083 - 2_440_588
    }

    static func length(_ year: Int, _ month: Int) -> Int {
        month == 12 ? 31 : number(year, month + 1, 1) - number(year, month, 1)
    }

    static func weekday(_ number: DayNumber) -> Weekday { Weekday(rawValue: remainder(number + 3, 7) + 1)! }

    /// 29 February becomes 28 February in a year that has none.
    static func adding(years: Int, months: Int, to number: DayNumber) -> DayNumber {
        let from = civil(number), all = from.year * 12 + from.month - 1 + years * 12 + months
        let year = floorDivide(all, 12), month = all - year * 12 + 1
        return self.number(year, month, min(from.day, length(year, month)))
    }

    static func year(_ years: ClosedRange<Int>) -> ClosedRange<DayNumber> {
        number(years.lowerBound, 1, 1)...number(years.upperBound, 12, 31)
    }

    static func floorDivide(_ a: Int, _ b: Int) -> Int { a >= 0 ? a / b : -((-a + b - 1) / b) }
    static func remainder(_ a: Int, _ b: Int) -> Int { a - floorDivide(a, b) * b }
}

/// A date as far as words give it. What they leave open is nil, and nothing here fills it in.
public struct StoryDate: Hashable, Sendable, CustomStringConvertible {
    /// More than one for "the 1890s". Years before the common era count down from 0, which is 1 BC.
    public var years: ClosedRange<Int>?
    /// 90 for "the nineties". The words leave the century open.
    public var decade: Int?
    public var month: Int?
    public var day: Int?
    public var weekday: Weekday?
    public var season: Season?
    public var part: DayPart?
    /// Minutes since midnight.
    public var minute: Int?

    public init(
        years: ClosedRange<Int>? = nil, month: Int? = nil, day: Int? = nil, weekday: Weekday? = nil,
        season: Season? = nil, part: DayPart? = nil, minute: Int? = nil
    ) {
        self.years = years
        self.month = month
        self.day = day
        self.weekday = weekday
        self.season = season
        self.part = part
        self.minute = minute
    }

    public init(_ year: Int, _ month: Int? = nil, _ day: Int? = nil) {
        self.init(years: year...year, month: month, day: day)
    }

    /// "1902", "1902-05" or "1902-05-01", as a birth is kept in the project. A year before the common era has a minus.
    public init?(text: String) {
        guard let match = text.wholeMatch(of: /(-?[0-9]{1,6})(?:-([0-9]{2})(?:-([0-9]{2}))?)?/), let year = Int(match.1) else { return nil }
        self.init(year, match.2.flatMap { Int($0) }, match.3.flatMap { Int($0) })
        guard exists else { return nil }
    }

    /// The date in the form `init(text:)` reads. Nil if it is more or less than a year with perhaps a month and a day.
    public var text: String? {
        guard let year, exists, month != nil || day == nil, self == StoryDate(year, month, day) else { return nil }
        return description
    }

    /// The one year these words name.
    public var year: Int? { years.flatMap { $0.count == 1 ? $0.lowerBound : nil } }

    /// False only for a day that no calendar had, such as 29 February 1925 or 31 April.
    public var exists: Bool {
        guard let month else { return true }
        guard (1...12).contains(month) else { return false }
        guard let day else { return true }
        guard day >= 1 else { return false }
        guard let year else { return day <= Days.length(2000, month) }
        return day <= Days.length(year, month) || (year < StoryDate.newCalendarEverywhere && month == 2 && day == 29 && year % 4 == 0)
    }

    /// The last countries changed calendars in 1923.
    static let newCalendarEverywhere = 1924

    /// Every day these words can mean. Nil without a year.
    ///
    /// A season covers the whole year, and winter and summer reach into the next, because seasons are the other way
    /// round in the south, and "the winter of 1911" may begin or end in 1911.
    public var days: ClosedRange<DayNumber>? {
        guard let years, exists else { return nil }
        if let year, let month {
            guard let day else { return Days.number(year, month, 1)...Days.number(year, month, Days.length(year, month)) }
            // 29 February in the old calendar, in a year where the new one has none.
            if day > Days.length(year, month) { return Days.number(year, 2, 28)...Days.number(year, 3, 1) }
            return Days.number(year, month, day)...Days.number(year, month, day)
        }
        if season == .winter || season == .summer {
            return Days.number(years.lowerBound - 1, 12, 1)...(Days.number(years.upperBound + 1, 3, 1) - 1)
        }
        return Days.year(years)
    }

    /// Whether the words still say where something is, once it has moved to these days.
    func fits(_ moved: ClosedRange<DayNumber>) -> Bool {
        var plain = self
        plain.season = nil
        guard let words = plain.days else { return true }
        return words.contains(moved.lowerBound + (moved.upperBound - moved.lowerBound) / 2)
    }

    /// Whether the weekday is wrong for this day in every calendar the words may be written in. The new calendar
    /// came at different times in different countries, so older dates may follow either, and before 1753 even
    /// the day a year began on was not agreed.
    var weekdayIsWrong: Bool {
        guard let weekday, let year, let month, let day, exists, year > 1752 else { return false }
        if day <= Days.length(year, month), Days.weekday(Days.number(year, month, day)) == weekday { return false }
        return year >= Self.newCalendarEverywhere || Days.weekday(Days.oldCalendar(year, month, day)) != weekday
    }

    /// Fills what this date leaves open from another.
    func completed(from other: StoryDate) -> StoryDate {
        var result = self
        result.years = years ?? other.years
        result.month = month ?? other.month
        if month == nil || month == other.month { result.day = day ?? other.day }
        if let year = result.year, let month = result.month, let day = result.day {
            result.day = min(day, Days.length(year, month))
        }
        return result
    }

    public var description: String {
        func two(_ number: Int) -> String { number < 10 ? "0\(number)" : "\(number)" }
        var parts: [String] = []
        if years != nil || month != nil {
            var text = years.map { $0.count == 1 ? "\($0.lowerBound)" : "\($0.lowerBound)..\($0.upperBound)" } ?? "*"
            if let month { text += "-" + two(month) }
            if let day { text += "-" + two(day) }
            parts.append(text)
        }
        if let decade { parts.append("*\(decade)s") }
        if let weekday { parts.append("\(weekday)") }
        if let season { parts.append("\(season)") }
        if let minute { parts.append(two(minute / 60) + ":" + two(minute % 60)) }
        if let part { parts.append("\(part)") }
        return parts.joined(separator: " ")
    }
}

extension StoryDate {
    /// As long as this, a third of a year, a gap between two entries is believed without a year to prove it.
    private static let nearDays = 120

    /// The days of a date without a year, at the head of an entry, after another entry. Nil when more than one year is as likely.
    ///
    /// Within the calendar year it goes on. "3 January" after "28 December" is the next year. Back in the calendar by a
    /// little it is the same year, but only among the papers of somebody else, because a diary doesn't go back.
    func days(after last: ClosedRange<DayNumber>, isOtherHand: Bool) -> ClosedRange<DayNumber>? {
        guard years == nil, month != nil else { return nil }
        let first = Days.civil(last.lowerBound).year, final = Days.civil(last.upperBound).year
        let all = (first - 1...final + 1).compactMap { StoryDate(years: $0...$0, month: month, day: day).days }
        let same = all.filter { $0.overlaps(last) }
        guard same.isEmpty else { return same.count == 1 ? same[0] : nil }
        let next = all.first { $0.lowerBound > last.upperBound }, before = all.last { $0.upperBound < last.lowerBound }
        let ahead = next.map { $0.lowerBound - last.upperBound } ?? .max, back = before.map { last.lowerBound - $0.upperBound } ?? .max
        if let next, ahead <= Self.nearDays || back > Self.nearDays && Days.civil(next.lowerBound).year == final { return next }
        if isOtherHand, let before, back <= Self.nearDays { return before }
        guard let next, !isOtherHand, Days.civil(next.lowerBound).year == final else { return nil }
        return next
    }

    /// Whether these words can stop being true when the story moves, wherever they are on the timeline. "On Monday"
    /// can't, and "in May" only when the move isn't whole years.
    func mayBreak(with shift: Shift) -> Bool {
        if years != nil || decade != nil || weekday != nil && day != nil { return true }
        guard let month else { return false }
        return !shift.isWholeYears || month == 2 && day == 29
    }
}

/// How far the anchor moved. Always worked out from the words in the text, never added up from earlier moves.
struct Shift: Hashable, Sendable {
    var years = 0
    var months = 0
    var days = 0

    /// Only the parts both dates give are compared, so "1911" to "1924" moves whole years.
    init(from old: StoryDate, to new: StoryDate) {
        guard let from = old.year, let to = new.year else { return }
        years = to - from
        guard let oldMonth = old.month, let newMonth = new.month else { return }
        guard let oldDay = old.days?.lowerBound, old.day != nil, let newDay = new.days?.lowerBound, new.day != nil else {
            months = newMonth - oldMonth
            return
        }
        days = newDay - Days.adding(years: years, months: 0, to: oldDay)
    }

    var isNothing: Bool { years == 0 && months == 0 && days == 0 }
    var isWholeYears: Bool { months == 0 && days == 0 }

    func callAsFunction(_ range: ClosedRange<DayNumber>) -> ClosedRange<DayNumber> {
        func move(_ day: DayNumber) -> DayNumber { Days.adding(years: years, months: months, to: day) + days }
        let low = move(range.lowerBound)
        // The day after the last one is moved, so a whole February stays a whole February.
        return range.count == 1 ? low...low : low...max(low, move(range.upperBound + 1) - 1)
    }
}
