#if DEBUG || INVENTED_TEXT
import Foundation
import ProjectFile
import ProjectModel

extension InventedText {
    /// The small novel and the days it was written on: some with a lot, one only for deleting, one with a chapter that is
    /// gone now, one with words from elsewhere, and days of years ago.
    public static func novelWithHistory(today: CalendarDay = CalendarDay(.now, in: .current)) throws -> ProjectPackage {
        var package = ProjectPackage(project: try novel())
        func id(_ title: ExactString) throws -> SectionID {
            guard let id = package.project.sections.values.first(where: { $0.title == title })?.id else { throw EditError.noSuchSection }
            return id
        }
        let crossing = try id("The crossing"), letter = try id("A letter under the chair"), bells = try id("Three bells for the door")
        var ids = IdentityMaker(Dice(61))
        let gone: SectionID = ids.make()
        func wrote(_ ago: Int, _ sections: [SectionID: WordChange]) {
            package.writing.count(WrittenWords(day: today.before(ago), sections: sections))
        }
        wrote(0, [crossing: WordChange(added: 312)])
        // A day of revising, with a passage that was pasted.
        wrote(1, [letter: WordChange(added: 41, removed: 380), bells: WordChange(added: 12, removed: 95, brought: 4210)])
        wrote(3, [crossing: WordChange(added: 1204, removed: 18), letter: WordChange(added: 655), gone: WordChange(added: 230, removed: 4)])
        wrote(4, [bells: WordChange(removed: 640)])
        wrote(33, [bells: WordChange(added: 1), letter: WordChange(added: 87)])
        wrote(36, [gone: WordChange(added: 540)])
        wrote(400, [crossing: WordChange(added: 2045, removed: 210)])
        // Nothing but a chapter from another app.
        wrote(401, [crossing: WordChange(brought: 960)])
        return package
    }

    /// Writing on almost every day for years.
    public static func longHistory(years: Int = 10, in project: Project, today: CalendarDay = CalendarDay(.now, in: .current)) -> WritingHistory {
        var history = WritingHistory(), dice = Dice(62)
        let sections = project.outline.all
        for ago in 0..<(years * 365) where Int.random(in: 0..<8, using: &dice) > 0 {
            var written: [SectionID: WordChange] = [:]
            for _ in 0..<Int.random(in: 1...3, using: &dice) {
                guard let id = sections.randomElement(using: &dice) else { continue }
                written[id] = WordChange(added: .random(in: 0...1500, using: &dice), removed: .random(in: 0...200, using: &dice))
            }
            history.count(WrittenWords(day: today.before(ago), sections: written))
        }
        return history
    }
}

extension CalendarDay {
    fileprivate func before(_ days: Int) -> CalendarDay { CalendarDay(date(in: .gmt).addingTimeInterval(-86_400 * Double(days)), in: .gmt) }
}
#endif
