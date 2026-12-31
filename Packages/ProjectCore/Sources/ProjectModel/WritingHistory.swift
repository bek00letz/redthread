import Foundation

/// A day on the author's own calendar, wherever they were. It has no time and no time zone, so travelling
/// never moves what was written to another day.
public struct CalendarDay: Hashable, Sendable, Comparable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    /// The day it is at this moment in a place. Always the Gregorian day, whatever calendar the Mac shows.
    public init(_ date: Date, in timeZone: TimeZone) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        year = min(max(parts.year ?? 1, 1), 9999)
        month = parts.month ?? 1
        day = parts.day ?? 1
    }

    /// "2031-04-02", which is the only way it is written.
    public init?(_ string: String) {
        let parts = string.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.map(\.utf8.count) == [4, 2, 2],
              parts.allSatisfy({ $0.utf8.allSatisfy { (0x30...0x39).contains($0) } }),
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              year > 0, (1...12).contains(month), (1...31).contains(day)
        else { return nil }
        self.year = year
        self.month = month
        self.day = day
    }

    public var description: String {
        [(year, 4), (month, 2), (day, 2)].map { value, width in
            let digits = String(value)
            return String(repeating: "0", count: max(0, width - digits.count)) + digits
        }.joined(separator: "-")
    }

    /// The middle of the day in Greenwich, which is the same day in every calendar computation done there.
    private var noon: Date {
        Self.greenwich.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? .distantPast
    }

    private static let greenwich: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    /// How many days it was before another. Negative if it came after it.
    public func days(until other: CalendarDay) -> Int {
        Self.greenwich.dateComponents([.day], from: noon, to: other.noon).day ?? 0
    }

    /// A moment on this day in a place, for writing the date the way people there do.
    public func date(in timeZone: TimeZone) -> Date {
        var calendar = Self.greenwich
        calendar.timeZone = timeZone
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? noon
    }

    /// So many days on, whatever the clocks do in between.
    public func adding(days: Int) -> CalendarDay {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        guard let start = calendar.date(from: DateComponents(year: year, month: month, day: day)),
              let end = calendar.date(byAdding: .day, value: days, to: start) else { return self }
        return CalendarDay(end, in: .gmt)
    }

    public static func < (left: CalendarDay, right: CalendarDay) -> Bool {
        (left.year, left.month, left.day) < (right.year, right.month, right.day)
    }
}

/// The words one step of writing brought and took, by section.
public struct WrittenWords: Hashable, Sendable {
    public let day: CalendarDay
    public let sections: [SectionID: WordChange]

    public init(day: CalendarDay, sections: [SectionID: WordChange]) {
        self.day = day
        self.sections = sections
    }

    /// - Parameter broughtIn: the words that are new came from outside the book. What they replaced isn't counted.
    public init(from old: Project, to new: Project, on day: CalendarDay, broughtIn: Bool = false) {
        self.day = day
        var changes: [SectionID: WordChange] = [:]
        for id in Set(old.sections.keys).union(new.sections.keys) where old.sections[id] != new.sections[id] {
            var change = WordChange(from: old.sections[id]?.blocks ?? [], to: new.sections[id]?.blocks ?? [])
            if broughtIn { change = WordChange(brought: change.added) }
            if change != WordChange() { changes[id] = change }
        }
        sections = changes
    }

    /// Two changes that are one step for the author, on the day of the first.
    public func and(_ other: WrittenWords) -> WrittenWords {
        WrittenWords(day: day, sections: sections.merging(other.sections) { $0 + $1 })
    }
}

/// How much was written on which day, and in which section. For the author only.
///
/// It is not part of `Project`: undo, versions and going back to one must not erase it, and it is no reason to
/// save. It only ever adds what was written here to what the file already says, and never compares totals, so
/// words that arrive from another Mac are not counted a second time. docs/FORMAT.md says what counts.
public struct WritingHistory: Hashable, Sendable {
    package struct Entry: Hashable, Sendable {
        package var words = WordChange()
        package var extras = JSONObject()
    }

    package struct Section: Hashable, Sendable {
        package var days: [CalendarDay: Entry] = [:]
        package var extras = JSONObject()
        fileprivate var writtenDays: [CalendarDay] { days.filter { $0.value.words.isWriting }.map(\.key) }
    }

    /// One file. Only the current one changes, so the crash journal stays small after years of use.
    package struct Year: Hashable, Sendable {
        package var sections: [SectionID: Section] = [:]
        package var extras = JSONObject()
    }

    package var years: [Int: Year] = [:]

    public init() {}

    public var isEmpty: Bool { years.isEmpty }

    /// Every day something was written, in order. A day on which words were only brought in is not one.
    public var days: [CalendarDay] {
        Set(years.values.flatMap { $0.sections.values.flatMap(\.writtenDays) }).sorted()
    }

    /// The day something was last written in each section, also in those that are gone.
    public var lastDays: [SectionID: CalendarDay] {
        years.values.reduce(into: [:]) { result, year in
            for (id, section) in year.sections {
                if let day = section.writtenDays.max(), result[id].map({ $0 < day }) ?? true { result[id] = day }
            }
        }
    }

    /// Every section something was written in, also those that are gone. `Project.home(of:)` tells where a
    /// joined one is now.
    public var sections: Set<SectionID> { Set(years.values.flatMap(\.sections.keys)) }

    /// The words of a day, of a section, of both or of everything.
    public func words(on day: CalendarDay? = nil, in section: SectionID? = nil) -> WordChange {
        var total = WordChange()
        for (number, year) in years where day == nil || day?.year == number {
            for (id, record) in year.sections where section == nil || section == id {
                for (date, entry) in record.days where day == nil || day == date {
                    total = total + entry.words
                }
            }
        }
        return total
    }

    /// Everything at once: for each day, what was written in which section. Asking for one day after the other would
    /// go through all the years each time.
    public var byDay: [CalendarDay: [SectionID: WordChange]] {
        var found: [CalendarDay: [SectionID: WordChange]] = [:]
        for year in years.values {
            for (id, section) in year.sections {
                for (day, entry) in section.days where entry.words != WordChange() { found[day, default: [:]][id] = entry.words }
            }
        }
        return found
    }

    public mutating func count(_ written: WrittenWords) { apply(written, 1) }

    /// Undoes `count`, on the day it was counted.
    public mutating func takeBack(_ written: WrittenWords) { apply(written, -1) }

    /// Adds a year from another state of the same project. Where both counted the same day in the same section, one
    /// went on from the other, so the larger count has both.
    package mutating func takeIn(_ other: Year, of number: Int) {
        guard var year = years[number] else { return years[number] = other }
        for (id, section) in other.sections {
            guard var here = year.sections[id] else {
                year.sections[id] = section
                continue
            }
            for (day, entry) in section.days {
                guard var words = here.days[day] else {
                    here.days[day] = entry
                    continue
                }
                words.words.added = max(words.words.added, entry.words.added)
                words.words.removed = max(words.words.removed, entry.words.removed)
                words.words.brought = max(words.words.brought, entry.words.brought)
                here.days[day] = words
            }
            year.sections[id] = here
        }
        years[number] = year
    }

    /// Far more than anyone writes in a day. It keeps a damaged number from doing harm.
    package static let most = 1_000_000_000

    private mutating func apply(_ written: WrittenWords, _ sign: Int) {
        func sum(_ old: Int, _ change: Int) -> Int { min(max(old + sign * change, 0), Self.most) }
        for (id, change) in written.sections {
            var year = years[written.day.year] ?? Year()
            var section = year.sections[id] ?? Section()
            var entry = section.days[written.day] ?? Entry()
            entry.words.added = sum(entry.words.added, change.added)
            entry.words.removed = sum(entry.words.removed, change.removed)
            entry.words.brought = sum(entry.words.brought, change.brought)
            // Whatever holds nothing any more goes, so that taking back leaves no trace.
            section.days[written.day] = entry == Entry() ? nil : entry
            year.sections[id] = section == Section() ? nil : section
            years[written.day.year] = year == Year() ? nil : year
        }
    }
}

// MARK: - Storage

extension WritingHistory.Year {
    package init(json: JSON, year: Int, place: String) throws {
        var fields = try FieldReader(json, place: place)
        for (index, value) in try fields.values("sections").enumerated() {
            var part = try FieldReader(value, place: "\(place).sections[\(index)]")
            let id: SectionID = try part.requiredIdentity("section")
            var section = sections[id] ?? WritingHistory.Section()
            for (number, value) in try part.values("days").enumerated() {
                let dayPlace = "\(part.place).days[\(number)]"
                var row = try FieldReader(value, place: dayPlace)
                guard let day = CalendarDay(try row.requiredText("day").string), day.year == year else {
                    throw FormatError(place: "\(dayPlace).day", reason: "is not a day of this year")
                }
                let added = try row.integer("added") ?? 0, removed = try row.integer("removed") ?? 0
                // Days from before this was counted don't have it.
                let brought = try row.integer("brought") ?? 0
                guard [added, removed, brought].allSatisfy((0...WritingHistory.most).contains) else {
                    throw FormatError(place: dayPlace, reason: "has an impossible number of words")
                }
                var entry = section.days[day] ?? WritingHistory.Entry()
                entry.words.added = min(entry.words.added + added, WritingHistory.most)
                entry.words.removed = min(entry.words.removed + removed, WritingHistory.most)
                entry.words.brought = min(entry.words.brought + brought, WritingHistory.most)
                entry.extras.append(row.rest)
                section.days[day] = entry
            }
            section.extras.append(part.rest)
            sections[id] = section
        }
        extras = fields.rest
    }

    package var json: JSON {
        var fields = FieldWriter()
        fields.set("sections", .array(sections.sorted { $0.key.description < $1.key.description }.map { id, section in
            var part = FieldWriter()
            part.set("section", id)
            part.set("days", .array(section.days.sorted { $0.key < $1.key }.map { day, entry in
                var row = FieldWriter()
                row.set("day", .string(ExactString(day.description)))
                if entry.words.added > 0 { row.set("added", .integer(entry.words.added)) }
                if entry.words.removed > 0 { row.set("removed", .integer(entry.words.removed)) }
                if entry.words.brought > 0 { row.set("brought", .integer(entry.words.brought)) }
                return row.finish(entry.extras)
            }))
            return part.finish(section.extras)
        }))
        return fields.finish(extras)
    }
}
