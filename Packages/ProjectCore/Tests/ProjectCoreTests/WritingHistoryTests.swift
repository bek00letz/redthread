import Foundation
import ProjectFile
import ProjectModel
import Testing

@Suite("The writing history")
struct WritingHistoryTests {
    var ids = IdentityMaker.repeatable(71)
    var project: Project
    let chapter: SectionID
    var history = ProjectHistory()
    var writing = WritingHistory()

    init() throws {
        project = Project(id: ids.make())
        chapter = try project.addSection(role: .chapter, ids: &ids)
    }

    private var end: Int { (project.sections[chapter]?.length ?? 1) - 1 }

    /// One edit as the app makes it. `joins` continues the last step, like the next letter of a word.
    private mutating func write(
        _ text: String, over range: Range<Int>? = nil, on day: CalendarDay = "2031-04-02", joins: Bool = false
    ) throws {
        let before = project
        try project.type(text, replacing: range ?? end..<end, in: chapter, ids: &ids)
        if joins { history.extendLatest(after: nil) } else { history.record("Typing", before: before) }
        history.countLatest(in: &writing, now: project, on: day)
    }

    private func change(_ old: String, _ new: String) -> WordChange {
        func blocks(_ text: String) -> [TextBlock] {
            text.split(separator: "\n", omittingEmptySubsequences: false).enumerated().map { index, line in
                TextBlock(id: BlockID(UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, UInt8(index)))), text: ExactString(String(line)))
            }
        }
        return WordChange(from: blocks(old), to: blocks(new))
    }

    @Test("A word counts where it begins; finishing or mending one is not a new word", arguments: [
        ("", "The ferry was late.", 4, 0),
        ("The ferry was late.", "", 0, 4),
        ("The fer", "The ferry", 0, 0),
        ("teh ferry", "the ferry", 0, 0),
        ("The ferry was late.", "The old ferry was late.", 1, 0),
        ("The five old men came.", "Nobody came.", 1, 4),
        ("together", "to gether", 1, 0),
        ("to gether", "together", 0, 1),
        ("One.\nTwo.\nThree.", "One.\nTwo and a half.\nThree.", 3, 0),
        ("A flat-bottomed boat", "A flat-bottomed, tarred boat", 1, 0),
        ("don’t", "don’t — ever", 1, 0),
    ])
    func counting(_ old: String, _ new: String, _ added: Int, _ removed: Int) {
        #expect(change(old, new) == WordChange(added: added, removed: removed))
    }

    @Test("Words are counted in every script, with footnotes and captions")
    func totals() throws {
        #expect(change("", "Ильза считала чаек").added == 3)
        #expect(change("", "東京の夜").added > 1)
        let sample = try Samples.novel()
        let first = try #require(sample.sections.values.first { $0.title == "The crossing" })
        // The epigraph 4, the first paragraph 8 and its footnote 9, then 7, 2, 7, 5 and 5.
        #expect(first.wordCount == 47)
        #expect(sample.sections.values.first { $0.title == "Ильза" }?.wordCount == 5)
    }

    @Test("Typing letter by letter counts words, and a slip put right at once never shows")
    mutating func typing() throws {
        try write("T")
        for letter in "he ferz" { try write(String(letter), joins: true) }
        try write("", over: (end - 1)..<end, joins: true)
        for letter in "ry was late." { try write(String(letter), joins: true) }
        #expect(writing.words() == WordChange(added: 4))
        try write("", over: 0..<4)
        #expect(writing.words(on: "2031-04-02", in: chapter) == WordChange(added: 4, removed: 1))
    }

    @Test("Undo takes writing off the day it was counted on, redo puts it back, and nothing else is touched")
    mutating func undo() throws {
        try write("One two three.", on: "2031-04-01")
        try write(" Four five.", on: "2031-04-02")
        let full = writing
        // Moving or pasting is a step too, and not writing.
        history.record("Paste", before: project)
        try project.paste(Fragment(plain: "Pasted words."), replacing: 0..<0, in: chapter, ids: &ids)
        _ = history.undo(&project, writing: &writing)
        #expect(writing == full)
        _ = history.undo(&project, writing: &writing)
        #expect(writing.days == ["2031-04-01"])
        #expect(writing.words() == WordChange(added: 3))
        _ = history.redo(&project, writing: &writing)
        #expect(writing == full)
        // Undoing a deletion is not writing either.
        try write("", over: 0..<14, on: "2031-04-03")
        #expect(writing.words(on: "2031-04-03") == WordChange(removed: 3))
        _ = history.undo(&project, writing: &writing)
        #expect(writing == full)
    }

    @Test("A day is the author's own day, and travelling moves nothing")
    func days() throws {
        let moment = try Date("2031-04-02T12:00:00Z", strategy: .iso8601)
        #expect(CalendarDay(moment, in: try #require(TimeZone(identifier: "Pacific/Kiritimati"))) == "2031-04-03")
        #expect(CalendarDay(moment, in: try #require(TimeZone(identifier: "Pacific/Pago_Pago"))) == "2031-04-02")
        let wrong = ["2031-4-2", "2031-13-01", "+031-01-01", "2031-04-02T12:00", ""]
        #expect(wrong.allSatisfy { CalendarDay($0) == nil })
        let last: CalendarDay = "2030-12-31", first: CalendarDay = "2031-01-01", early: CalendarDay = "0031-01-02"
        #expect(last < first)
        #expect(early.description == "0031-01-02")
    }

    @Test("Two Macs in turn add to the same day, and neither counts what the other wrote")
    mutating func twoMacs() throws {
        let folder = try TemporaryFolder(), file = folder.file("Novel")
        try write("One two three.")
        var first = ProjectPackage(project: project)
        first.writing = writing
        try first.save(to: file)

        var second = try ProjectPackage.open(file)
        (project, writing, history) = (second.project, second.writing, ProjectHistory())
        try write(" Four five.")
        (second.project, second.writing) = (project, writing)
        try second.save()
        #expect(try ProjectPackage.open(file).writing.words(on: "2031-04-02", in: chapter) == WordChange(added: 5))
    }

    @Test("It comes back after a crash, and versions neither hold it nor take it back")
    mutating func besideTheProject() throws {
        let folder = try TemporaryFolder(), file = folder.file("Novel"), journalFolder = folder.file("Journal")
        var package = ProjectPackage(project: project)
        try package.save(to: file)
        var journal = try RecoveryJournal(folder: journalFolder)
        try journal.reset(to: package)

        // By itself it is no reason to write anything.
        package.writing.count(WrittenWords(day: "2031-04-02", sections: [chapter: .init(added: 1)]))
        let before = try Data(contentsOf: journalFolder.appending(path: "journal"))
        try journal.record(package)
        #expect(try Data(contentsOf: journalFolder.appending(path: "journal")) == before)

        try write("One two.")
        (package.project, package.writing) = (project, writing)
        try journal.record(package)
        guard case .unsavedChanges(var recovered) = try RecoveryJournal(folder: journalFolder).recover(for: ProjectPackage.open(file)) else {
            Issue.record("Nothing was recovered")
            return
        }
        #expect(recovered.writing == writing && recovered.project == project)

        let date = Date(timeIntervalSince1970: 1_900_000_000)
        let version = recovered.keepVersion(named: "Early", at: date, ids: &ids)
        #expect(version.json.data.range(of: Data("history/".utf8)) == nil)
        try recovered.save()
        recovered.writing.count(WrittenWords(day: "2031-04-03", sections: [chapter: .init(added: 9)]))
        let later = recovered.writing
        try recovered.restore(version, named: "Before going back", at: date, ids: &ids)
        try recovered.save()
        #expect(try ProjectPackage.open(file).writing == later)
    }

    @Test("A journal that says nothing about the history leaves the file's own alone")
    mutating func olderJournal() throws {
        let folder = try TemporaryFolder(), file = folder.file("Novel"), journalFolder = folder.file("Journal")
        try write("One two.")
        var package = ProjectPackage(project: project)
        package.writing = writing
        try package.save(to: file)
        // What a program from before the history would leave behind.
        var older = package
        older.writing = WritingHistory()
        var journal = try RecoveryJournal(folder: journalFolder)
        try journal.reset(to: older)
        older.project.title = "Changed"
        try journal.record(older)
        guard case .unsavedChanges(let recovered) = try RecoveryJournal(folder: journalFolder).recover(for: ProjectPackage.open(file)) else {
            Issue.record("Nothing was recovered")
            return
        }
        #expect(recovered.project.title == "Changed" && recovered.writing == writing)
    }

    @Test("Ten years of writing every day stay small, and a day's writing touches one small file")
    func size() throws {
        var maker = ids, writing = WritingHistory()
        let zone = try #require(TimeZone(identifier: "UTC")), start = try Date("2031-01-01T12:00:00Z", strategy: .iso8601)
        for week in 0..<521 {
            let sections: [SectionID] = [maker.make(), maker.make()]
            for day in 0..<7 {
                let date = CalendarDay(start.addingTimeInterval(Double(week * 7 + day) * 86_400), in: zone)
                writing.count(WrittenWords(day: date, sections: [
                    sections[0]: .init(added: 1234, removed: 567), sections[1]: .init(added: 89, removed: 10),
                ]))
            }
        }
        let files = ProjectParts.encode(writing)
        #expect(files.count == 10)
        #expect(files.values.allSatisfy { $0.data.count < 64_000 })
        let (read, notices) = ProjectParts.decodeWriting(files.mapValues { .success($0) })
        #expect(read == writing && notices == [])
    }

    @Test("Newer data stays, a damaged year is set aside, and the file holds days and numbers only")
    func file() throws {
        let folder = try TemporaryFolder(), file = folder.file("Novel")
        var package = ProjectPackage(project: project)
        package.writing.count(WrittenWords(day: "2031-04-02", sections: [chapter: .init(added: 5, removed: 2)]))
        try package.save(to: file)
        let path = file.appending(path: "history/2031.json")
        #expect(String(decoding: try Data(contentsOf: path), as: UTF8.self) == """
        {
         "sections": [
          {
           "section": "\(chapter)",
           "days": [
            {"day": "2031-04-02", "added": 5, "removed": 2}
           ]
          }
         ]
        }

        """)
        let newer = """
        {"sections": [{"section": "\(chapter)", "days": [{"day": "2031-04-02", "added": 5, "mood": 1.50}], "pace": "slow"}], "best": null}
        """
        try Data(newer.utf8).write(to: path)
        var opened = try ProjectPackage.open(file)
        opened.writing.count(WrittenWords(day: "2031-04-02", sections: [chapter: .init(added: 1)]))
        opened.project.title = "Changed"
        try opened.save()
        let text = String(decoding: try Data(contentsOf: path), as: UTF8.self)
        for part in ["\"added\": 6", "\"mood\": 1.50", "\"pace\": \"slow\"", "\"best\": null"] { #expect(text.contains(part), "\(part)") }

        // A day in the wrong year.
        let broken = Data("{\"sections\": [{\"section\": \"\(chapter)\", \"days\": [{\"day\": \"2030-01-01\"}]}]}".utf8)
        try broken.write(to: path)
        opened = try ProjectPackage.open(file)
        #expect(opened.access == .editable && opened.writing.isEmpty)
        #expect(opened.notices.contains { $0.kind == .damaged && $0.path == "history/2031.json" })
        opened.writing.count(WrittenWords(day: "2031-04-05", sections: [chapter: .init(added: 1)]))
        opened.project.title = "Again"
        try opened.save()
        opened = try ProjectPackage.open(file)
        #expect(opened.writing.words() == WordChange(added: 1))
        let aside = try #require(opened.notices.first { $0.kind == .setAside })
        #expect(try Data(contentsOf: file.appending(path: aside.path)) == broken)
    }

    @Test("Words from elsewhere are kept beside the written ones, on their own day, and undo takes them off")
    mutating func broughtIn() throws {
        try write("Two words")
        let before = project
        try project.type("five words from somewhere else ", replacing: 0..<3, in: chapter, ids: &ids)
        history.record("Paste", before: before)
        let words = WrittenWords(from: before, to: project, on: "2031-04-03", broughtIn: true)
        // What was replaced is no writing either.
        #expect(words.sections == [chapter: WordChange(brought: 5)])
        history.countLatest(words, in: &writing)
        #expect(writing.words() == WordChange(added: 2, brought: 5))
        #expect(writing.byDay["2031-04-03"] == [chapter: WordChange(brought: 5)])
        // The day the author last wrote is another question.
        #expect(writing.days == ["2031-04-02"] && writing.lastDays == [chapter: "2031-04-02"])
        #expect(history.undo(&project, writing: &writing) && writing.words() == WordChange(added: 2))
        #expect(history.redo(&project, writing: &writing) && writing.words() == WordChange(added: 2, brought: 5))
    }

    @Test("A program that does not know where words came from leaves the number alone, and old days have none")
    func broughtInAndOlderPrograms() throws {
        var known = WritingHistory()
        known.count(WrittenWords(day: "2031-04-02", sections: [chapter: WordChange(added: 3, removed: 1, brought: 40)]))
        known.count(WrittenWords(day: "2031-04-03", sections: [chapter: WordChange(brought: 7)]))
        let file = try #require(known.years[2031]).json
        #expect(String(decoding: file.data, as: UTF8.self).contains("\"brought\": 40"))
        #expect(try WritingHistory.Year(json: file, year: 2031, place: "history") == known.years[2031])

        // The older program reads the same bytes under a name it does not know.
        func renamed(_ json: JSON, _ old: String, _ new: String) throws -> JSON {
            try JSON(data: Data(String(decoding: json.data, as: UTF8.self).replacingOccurrences(of: "\"\(old)\"", with: "\"\(new)\"").utf8))
        }
        var older = WritingHistory()
        older.years[2031] = try .init(json: renamed(file, "brought", "hidden"), year: 2031, place: "history")
        #expect(older.words() == WordChange(added: 3, removed: 1))
        older.count(WrittenWords(day: "2031-04-02", sections: [chapter: WordChange(added: 2)]))
        older.count(WrittenWords(day: "2031-04-03", sections: [chapter: WordChange(added: 1)]))
        older.takeBack(WrittenWords(day: "2031-04-03", sections: [chapter: WordChange(added: 1)]))
        let back = try renamed(try #require(older.years[2031]).json, "hidden", "brought")
        var again = WritingHistory()
        again.years[2031] = try .init(json: back, year: 2031, place: "history")
        #expect(again.words(on: "2031-04-02") == WordChange(added: 5, removed: 1, brought: 40))
        #expect(again.words(on: "2031-04-03") == WordChange(brought: 7))

        // Days from before: no number, so nothing is written about it either.
        var old = WritingHistory()
        old.count(WrittenWords(day: "2030-04-02", sections: [chapter: WordChange(added: 3)]))
        #expect(!String(decoding: try #require(old.years[2030]).json.data, as: UTF8.self).contains("brought"))
        // Two states of the same day: the one that went on has both.
        var here = known
        here.takeIn(try #require(again.years[2031]), of: 2031)
        #expect(here.words(on: "2031-04-02") == WordChange(added: 5, removed: 1, brought: 40))
    }
}
