import Foundation
import ProjectFile
import ProjectModel
import Testing

/// What the author wrote "in my head" stays in sight and with its scene, whatever happens to the scenes.
@Suite("Notes in my head")
struct HeadNoteTests {
    typealias Fixture = IdentityRuleTests.Fixture

    /// Every note that is in the file has a place in the text where the author sees it.
    private func hidden(in project: Project) -> [ExactString] {
        project.sections.values.flatMap { section -> [ExactString] in
            let owners = section.scenes.map { NoteOwner.scene($0.id) } + [section.noteOwner(at: nil)].compactMap { $0 }
            let seen = owners.compactMap { project.note(of: $0)?.string }
            let kept = [section.header.note] + section.header.absorbedScenes.map(\.note) + section.header.absorbedSections.map(\.note)
                + section.scenes.flatMap { [$0.note] + $0.header.absorbed.map(\.note) }
            return kept.filter { note in !seen.contains { $0.contains(note.string) } && !note.isEmpty }
        }
    }

    @Test("A note goes with its scene when the scene moves, is split, joined or set aside")
    func followsItsScene() throws {
        var it = try Fixture()
        try it.project.setNote("the lamp goes out", of: .scene(it.b))
        let other = try it.project.addSection(role: .chapter, ids: &it.ids)
        try it.project.moveScene(it.b, to: other, at: 0, ids: &it.ids)
        #expect(it.project.note(of: .scene(it.b)) == "the lamp goes out")
        #expect(it.project.section(of: .scene(it.b)) == other)
        let new = try it.project.splitScene(at: 2, in: other, ids: &it.ids)
        #expect(it.project.note(of: .scene(it.b)) == "the lamp goes out")
        #expect(it.project.note(of: .scene(new)) == "")
        let holder = try it.project.setAside(it.b, ids: &it.ids)
        #expect(it.project.section(of: .scene(it.b)) == holder)
        #expect(it.project.note(of: .scene(it.b)) == "the lamp goes out")
        try it.project.deleteScene(it.b, ids: &it.ids)
        #expect(it.project.note(of: .scene(it.b)) == nil)
        #expect(throws: EditError.noSuchNote) { try it.project.setNote("too late", of: .scene(it.b)) }
    }

    @Test("Joined scenes show both notes as one text, and changing it leaves one")
    func joined() throws {
        var it = try Fixture()
        try it.project.joinSceneToPrevious(it.b)
        #expect(it.project.note(of: .scene(it.a)) == "note a\n\nnote b")
        try it.project.setNote("note a, and b", of: .scene(it.a))
        #expect(it.project.note(of: .scene(it.a)) == "note a, and b")
        #expect(it.project.home(of: it.b) == .scene(it.a, in: it.chapter), "Links to the joined scene still lead here")
        #expect(it.section.scenes[0].header.absorbed.map(\.title) == ["B"], "Only its note went into the other")
        // Emptied by the author, so nothing comes back.
        try it.project.setNote("", of: .scene(it.a))
        #expect(it.project.note(of: .scene(it.a)) == "")
        #expect(try it.project.throughFiles().project == it.project)
    }

    @Test("A section's own note is with its own text, and with its first scene once there is none")
    func ofASection() throws {
        var it = try Fixture()
        let page = try it.project.addSection(role: .dedication, in: .front, ids: &it.ids)
        #expect(it.project.sections[page]?.noteOwner(at: nil) == .section(page))
        #expect(it.section.noteOwner(at: nil) == nil, "The chapter has no text outside its scenes")
        #expect(it.section.noteOwner(at: it.b) == .scene(it.b))
        try it.project.setNote("for whom?", of: .section(page))
        #expect(it.project.note(of: .section(page)) == "for whom?")
        // An empty page takes in a scene, and has no text of its own any more.
        try it.project.moveScene(it.c, to: page, at: 0, ids: &it.ids)
        #expect(it.project.note(of: .section(page)) == nil)
        #expect(it.project.note(of: .scene(it.c)) == "for whom?\n\nnote c")
        try it.project.setNote("one text", of: .scene(it.c))
        #expect(it.project.sections[page]?.header.note == "")
        #expect(it.project.note(of: .scene(it.c)) == "one text")
    }

    @Test("Whatever is done to a book, no note is ever out of sight")
    func neverHidden() throws {
        for seed in 0..<60 as Range<UInt64> {
            var session = try RandomSession(seed: seed), dice = RepeatableGenerator(seed: seed)
            for step in 0..<40 {
                try session.advance()
                #expect(hidden(in: session.project) == [], "seed \(seed), step \(step)")
                guard step % 5 == 0, let section = session.project.sections.values.sorted(by: { "\($0.id)" < "\($1.id)" }).randomElement(using: &dice),
                      let owner = section.noteOwner(at: section.scenes.randomElement(using: &dice)?.id) else { continue }
                var project = session.project
                let others = project.sections.values.flatMap { $0.scenes.map { NoteOwner.scene($0.id) } }.filter { $0 != owner }
                let before = others.map { project.note(of: $0) }
                try project.setNote("changed", of: owner)
                #expect(project.note(of: owner) == "changed")
                #expect(others.map { project.note(of: $0) } == before, "Another scene's note changed. Seed \(seed), step \(step)")
                #expect(project.sections.mapValues(\.plainText) == session.project.sections.mapValues(\.plainText))
            }
        }
    }

    @Test("Days between two dates, also over a leap day and a change of the clocks")
    func days() {
        #expect(("2031-04-02" as CalendarDay).days(until: "2031-04-09") == 7)
        #expect(("2028-02-25" as CalendarDay).days(until: "2028-03-03") == 7)
        #expect(("2031-12-30" as CalendarDay).days(until: "2032-01-02") == 3)
        #expect(("2031-04-02" as CalendarDay).days(until: "2031-04-01") == -1)
        for name in ["Pacific/Auckland", "America/Los_Angeles", "Pacific/Kiritimati", "UTC"] {
            let zone = TimeZone(identifier: name) ?? .gmt
            #expect(CalendarDay(("2031-04-02" as CalendarDay).date(in: zone), in: zone) == "2031-04-02")
        }
    }

    @Test("The last day of each section, over the years")
    func lastDays() throws {
        var it = try Fixture()
        let old = it.project
        try it.project.type("more words ", replacing: 0..<0, in: it.chapter, ids: &it.ids)
        var history = WritingHistory()
        #expect(history.lastDays.isEmpty)
        for day in ["2031-12-30", "2030-01-01", "2032-01-05"] as [CalendarDay] {
            history.count(WrittenWords(from: old, to: it.project, on: day))
        }
        #expect(history.lastDays == [it.chapter: "2032-01-05"])
    }
}
