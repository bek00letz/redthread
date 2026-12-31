import Foundation
import ProjectModel

/// The writing history as the author sees it: the days something was written on, newest first, by month. A day without
/// writing is simply not there, and nothing is added up beyond the day.
public struct WritingDays: Hashable, Sendable {
    public struct Day: Hashable, Sendable {
        public let day: CalendarDay
        public let words: WordChange
        /// In the order of the book. What was deleted since comes last.
        public let parts: [Part]
    }

    /// What was written in one place on one day.
    public struct Part: Hashable, Sendable {
        /// Nil for everything that was deleted since. The history has no name for it any more.
        public let section: SectionID?
        public let words: WordChange
    }

    public struct Month: Hashable, Sendable {
        public let days: [Day]
        public var first: CalendarDay { days[0].day }
    }

    public let months: [Month]
    public var isEmpty: Bool { months.isEmpty }
    public var days: [Day] { months.flatMap(\.days) }

    /// - Parameter calendar: whose months these are. Not every calendar has the same ones.
    public init(_ history: WritingHistory, in project: Project, calendar: Calendar = .autoupdatingCurrent) {
        let order = Dictionary(uniqueKeysWithValues: project.outline.all.enumerated().map { ($1, $0) })
        // A joined chapter counts for the one it is part of now. One whose file can't be read still has its place.
        let homes = Dictionary(uniqueKeysWithValues: history.sections.map { id in
            (id, project.home(of: id) ?? (order[id] == nil ? nil : id))
        })
        var calendar = calendar
        calendar.timeZone = .gmt
        var months: [(name: DateComponents, days: [Day])] = []
        for (day, written) in history.byDay.sorted(by: { $0.key > $1.key }) {
            var total = WordChange(), places: [SectionID?: WordChange] = [:]
            for (id, words) in written {
                total.add(words)
                places[homes[id] ?? nil, default: WordChange()].add(words)
            }
            func place(_ id: SectionID?) -> Int { id.map { order[$0] ?? order.count } ?? .max }
            let parts = places.map { Part(section: $0, words: $1) }.sorted { place($0.section) < place($1.section) }
            let name = calendar.dateComponents([.era, .year, .month], from: day.date(in: .gmt))
            if months.last?.name != name { months.append((name, [])) }
            months[months.count - 1].days.append(Day(day: day, words: total, parts: parts))
        }
        self.months = months.map { Month(days: $0.days) }
    }
}

extension WritingDays {
    /// What stands in the list instead of days. Words that came from a file or were pasted are not in the history, which
    /// has to be said where there are any, or the list looks broken.
    public static func nothing(in project: Project, words: Int) -> String {
        words == 0 ? "The days you write on are listed here."
            : "The words in this \(SectionNames.whole(project.form)) came from elsewhere, so only what you write from now on is listed here."
    }

    /// For what was written in chapters that were deleted since.
    public static func gone(from project: Project) -> String { "No longer in the \(SectionNames.whole(project.form))" }
}

extension WordChange {
    fileprivate mutating func add(_ other: WordChange) {
        added += other.added
        removed += other.removed
    }

    /// For VoiceOver. What was deleted stands beside what was written, never against it.
    public var spoken: String {
        let written = "\(WordLine.words(added).lowercased()) written", deleted = "\(WordLine.words(removed)) deleted"
        return removed == 0 ? written : added == 0 ? deleted : "\(written), \(deleted)"
    }
}

/// How a day is called: "Yesterday", "Tuesday 29 December", and with the year if it is another one.
public struct DayWords: Sendable {
    private let today: CalendarDay
    private let locale: Locale
    private let calendar: Calendar

    public init(today: CalendarDay, locale: Locale = .autoupdatingCurrent, calendar: Calendar = .autoupdatingCurrent) {
        self.today = today
        self.locale = locale
        self.calendar = calendar
    }

    private var style: Date.FormatStyle { Date.FormatStyle(locale: locale, calendar: calendar, timeZone: .gmt) }

    public func name(of day: CalendarDay) -> String {
        let ago = day.days(until: today)
        if ago == 0 || ago == 1 {
            let formatter = RelativeDateTimeFormatter()
            formatter.locale = locale
            formatter.dateTimeStyle = .named
            formatter.formattingContext = .beginningOfSentence
            return formatter.localizedString(from: DateComponents(day: -ago))
        }
        let style = style.weekday(.wide).day().month(.wide)
        return day.date(in: .gmt).formatted(day.year == today.year ? style : style.year())
    }

    /// Every weekday in every month, with the year. No date is much longer than the longest of these.
    public var samples: [String] {
        let style = style.weekday(.wide).day().month(.wide).year()
        return (0..<12).flatMap { month in
            // From the 22nd to the 28th or a little later, in a year long ago.
            (0..<7).map { Date(timeIntervalSinceReferenceDate: Double(month * 30 + 21 + $0) * 86_400).formatted(style) }
        }
    }

    /// "December 2026"
    public func month(of day: CalendarDay) -> String { day.date(in: .gmt).formatted(style.month(.wide).year()) }
}

extension Contents {
    /// What a list of chapters calls a section: "Chapter 3 · The ledger". The same names as in the sidebar.
    public func fullName(of id: SectionID, in project: Project) -> String {
        // The row of a scene without a chapter is named after the scene, and one that can't be read says so.
        guard let section = project.sections[id], section.header.role != .loose else { return item(.section(id))?.title ?? "" }
        return SectionNames.full(name(of: id), id, in: project)
    }
}
