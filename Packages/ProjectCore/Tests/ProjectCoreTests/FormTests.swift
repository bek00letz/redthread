import Foundation
import ProjectFile
import ProjectModel
import ProjectText
import Testing

@Suite("Every form in the brief")
struct FormTests {
    static let forms = ProjectForm.all.map(\.id)

    @Test("fits the model, the text view, the disk, a version and the journal", arguments: forms)
    func survivesEverything(_ form: FormID) throws {
        let project = try #require(try Samples.make(form), "There is no example of \(form) yet")
        #expect(project.form == form)
        #expect(project.problems() == [])

        var ids = IdentityMaker.repeatable(7)
        for section in project.sections.values {
            let text = SectionText.render(section)
            let reading = SectionText.read(text, into: section.emptied, ids: &ids)
            #expect(reading.section == section)
            #expect(reading.brokenCharacters == 0)
        }

        let folder = try TemporaryFolder()
        var package = ProjectPackage(project: project)
        let version = package.keepVersion(named: "First draft", at: Date(timeIntervalSince1970: 0), ids: &ids)
        try package.save(to: folder.file("Sample"))
        let opened = try ProjectPackage.open(folder.file("Sample"))
        #expect(opened.project == project)
        #expect(opened.access == .editable)
        // The examples name pictures without having the files, and that is all that is wrong with them.
        #expect(opened.notices.allSatisfy { $0.kind == .missing && $0.path.hasPrefix("assets/") })
        #expect(opened.notices.count == project.pictures.count)
        #expect(opened.project(in: version).project == project)

        var journal = try RecoveryJournal(folder: folder.file("Journal"))
        try journal.record(ProjectPackage(project: project))
        #expect(try RecoveryJournal(folder: folder.file("Journal")).recoverWithoutFile()?.project == project)
    }

    @Test("can be changed to any other form without touching the text", arguments: forms)
    func changesForm(_ form: FormID) throws {
        let project = try #require(try Samples.make(form))
        for other in Self.forms {
            var changed = project
            changed.form = other
            #expect(changed.sections == project.sections)
            #expect(changed.problems() == [])
            #expect(try changed.throughFiles().project == changed)
        }
    }

    @Test("A form invented by a newer version is kept, and something sensible is offered")
    func unknownForm() throws {
        var project = try Samples.novel()
        project.form = "radio-play"
        #expect(ProjectForm.named(project.form).bodyRoles.isEmpty == false)
        #expect(try project.throughFiles().project.form == "radio-play")
    }

    @Test("A collection keeps its worlds apart")
    func separateWorlds() throws {
        var project = try Samples.collection()
        let annas = project.items.filter { $0.name == "Anna" }
        #expect(annas.count == 2)
        #expect(annas[0].world != annas[1].world)
        #expect(throws: EditError.differentWorlds) { try project.joinItems(annas[0].id, annas[1].id) }
        let stories = project.outline.all
        var ids = IdentityMaker.repeatable()
        #expect(throws: EditError.differentWorlds) { try project.joinSectionToPrevious(stories[1], ids: &ids) }
        #expect(project.items.count == 2)
    }

    @Test("An essay has no scenes and a poem keeps its line breaks and indents")
    func withoutScenes() throws {
        #expect(try Samples.essays().sections.values.allSatisfy { $0.scenes.isEmpty })
        let poem = try #require(try Samples.verse().sections.values.first { $0.title == "Four o’clock" })
        #expect(poem.plainText == "The rain has one idea\n    and says it to the roof.\n\nThe roof says yes,\u{2028}yes.\n")
    }

    @Test("Return follows the form: a cue leads to dialogue, a heading to text")
    func returnKey() throws {
        var ids = IdentityMaker.repeatable()
        var play = try Samples.screenplay()
        let script = try #require(play.sections.values.first)
        let cue = try #require(script.blocks.first { $0.kind == .cue })
        let end = try #require(script.position(of: cue.id)) + cue.length
        try play.splitBlock(at: end, in: script.id, ids: &ids)
        let blocks = try #require(play.sections[script.id]).blocks
        let index = try #require(blocks.firstIndex { $0.id == cue.id })
        #expect(blocks[index + 1].kind == .dialogue)
        #expect(blocks[index + 1].length == 0)
        #expect(play.problems() == [])
    }
}
