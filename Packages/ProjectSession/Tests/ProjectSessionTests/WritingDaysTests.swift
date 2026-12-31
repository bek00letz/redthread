import Foundation
import InventedText
import ProjectFile
import ProjectModel
import Testing
@testable import ProjectSession

@Suite("The writing history as a list of days")
struct WritingDaysTests {
    private static let gregorian = Calendar(identifier: .gregorian)
    private let today: CalendarDay
    private let package: ProjectPackage

    init() throws {
        today = try #require(CalendarDay("2031-01-03"))
        package = try InventedText.novelWithHistory(today: today)
    }

    private var days: WritingDays { WritingDays(package.writing, in: package.project, calendar: Self.gregorian) }

    private func words(_ locale: String) -> DayWords { DayWords(today: today, locale: Locale(identifier: locale), calendar: Self.gregorian) }

    @Test("The newest day comes first, by month, and days without writing are not there")
    func order() {
        #expect(days.months.map { $0.days.map(\.day.description) } == [
            ["2031-01-03", "2031-01-02"], ["2030-12-31", "2030-12-30", "2030-12-01"], ["2030-11-28"], ["2029-11-29", "2029-11-28"],
        ])
        #expect(days.days.allSatisfy { $0.words == package.writing.words(on: $0.day) })
        #expect(WritingDays(WritingHistory(), in: package.project).isEmpty)
    }

    @Test("A day lists its chapters in the order of the book, and last what was deleted since")
    func parts() throws {
        let day = try #require(days.days.first { $0.day.description == "2030-12-31" })
        let titles = day.parts.map { $0.section.flatMap { package.project.sections[$0]?.title.string } }
        #expect(titles == ["The crossing", "A letter under the chair", nil])
        #expect(day.parts.last?.words == WordChange(added: 230, removed: 4))
    }

    @Test("What was written in a chapter that was joined into another counts for that one, and undo brings the names back")
    func joined() throws {
        var project = package.project, ids = IdentityMaker(InventedText.Dice(3))
        let day = try #require(CalendarDay("2030-12-31")), crossing = try #require(project.sections.values.first { $0.title == "The crossing" }).id
        let order = project.outline.all, next = order[try #require(order.firstIndex(of: crossing)) + 1]
        try project.joinSectionToPrevious(next, ids: &ids)
        let joined = WritingDays(package.writing, in: project, calendar: Self.gregorian)
        #expect(joined.days.first { $0.day == day }?.parts == [
            .init(section: crossing, words: WordChange(added: 1859, removed: 18)), .init(section: nil, words: WordChange(added: 230, removed: 4)),
        ])
        try project.deleteSection(crossing)
        #expect(WritingDays(package.writing, in: project, calendar: Self.gregorian).days.first { $0.day == day }?.parts.map(\.section) == [nil])
        #expect(days.days.first { $0.day == day }?.parts.count == 3)
    }

    @Test("Days are called the way people there call them, with the year if it is another")
    func names() throws {
        func day(_ text: String) throws -> CalendarDay { try #require(CalendarDay(text)) }
        #expect(words("en_GB").name(of: today) == "Today")
        #expect(words("en_GB").name(of: try day("2031-01-02")) == "Yesterday")
        #expect(words("en_US").name(of: try day("2031-01-01")) == "Wednesday, January 1")
        #expect(words("en_US").name(of: try day("2030-12-30")) == "Monday, December 30, 2030")
        #expect(words("en_US").month(of: try day("2030-12-30")) == "December 2030")
        #expect(words("he_IL").name(of: today) == "היום")
        #expect(try words("ar_EG").name(of: day("2031-01-01")).contains("يناير"))
        var english = Self.gregorian
        english.locale = Locale(identifier: "en_US")
        for month in english.monthSymbols {
            for weekday in english.weekdaySymbols {
                #expect(words("en_US").samples.contains { $0.contains(month) && $0.contains(weekday) })
            }
        }
        // The clock of the Mac was set back.
        #expect(words("en_US").name(of: try day("2031-01-04")) == "Saturday, January 4")
    }

    @Test("Months are those of the calendar the Mac shows")
    func calendars() {
        let persian = Calendar(identifier: .persian), months = WritingDays(package.writing, in: package.project, calendar: persian).months
        #expect(months.map(\.days.count) == [4, 2, 2])
        let words = DayWords(today: today, locale: Locale(identifier: "en_US"), calendar: persian)
        #expect(Set(months.map { words.month(of: $0.first) }).count == months.count)
        for month in months { #expect(Set(month.days.map { words.month(of: $0.day) }).count == 1) }
    }

    @Test("Only what was done is said, and deleting is never held against writing")
    func spoken() {
        #expect(WordChange(added: 1204).spoken == "1,204 words written")
        #expect(WordChange(added: 1, removed: 40).spoken == "1 word written, 40 words deleted")
        #expect(WordChange(removed: 640).spoken == "640 words deleted")
    }

    @Test("A day on which words were only brought in is there, with their chapters, and says where they came from")
    func broughtIn() throws {
        let id = try #require(package.project.outline.all.first), day = try #require(CalendarDay("2031-01-02"))
        var history = WritingHistory()
        history.count(WrittenWords(day: day, sections: [id: WordChange(brought: 4200)]))
        let found = try #require(WritingDays(history, in: package.project, calendar: Self.gregorian).days.first)
        #expect(found.day == day && found.words == WordChange(brought: 4200) && found.parts.map(\.section) == [id])
        #expect(found.words.new == 4200 && found.words.sources == "4,200 brought in" && found.words.spoken == "4,200 words brought in")
        let both = WordChange(added: 312, removed: 40, brought: 4200)
        #expect(both.new == 4512 && both.sources == "312 written, 4,200 brought in")
        #expect(both.spoken == "312 words written, 4,200 words brought in, 40 words deleted")
        // Nothing to tell apart, and nothing to say about days that never knew.
        #expect(WordChange(added: 312, removed: 40).sources == nil)
    }

    @Test("An empty list says why, also where a file brought all the words")
    func nothing() {
        #expect(WritingDays.nothing(in: package.project, words: 0) == "The days you write on are listed here.")
        #expect(WritingDays.nothing(in: package.project, words: 900).contains("came from elsewhere"))
    }

    @Test("Chapters have the names of the sidebar, a scene without a chapter that of the scene")
    func fullNames() throws {
        let project = package.project, contents = Contents(project)
        let crossing = try #require(project.sections.values.first { $0.title == "The crossing" }).id
        #expect(contents.fullName(of: crossing, in: project).hasSuffix(" · The crossing"))
        for id in project.outline.all { #expect(!contents.fullName(of: id, in: project).isEmpty) }
    }

    @Test("Ten years are there before anyone could notice")
    func tenYears() {
        let project = package.project, history = InventedText.longHistory(in: project, today: today)
        var list: WritingDays?
        let time = ContinuousClock().measure { list = WritingDays(history, in: project) }
        print("ten years: \(list?.days.count ?? 0) days in \(time)")
        #expect((list?.days.count ?? 0) > 3000)
        #expect(time < .seconds(2))
    }
}
