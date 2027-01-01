import Foundation
import ProjectModel
import Testing

/// The rules in docs/FORMAT.md, one by one.
@Suite("Identities")
struct IdentityRuleTests {
    /// One chapter: scene A (“one”, “two”), scene B (“three”), scene C (“four”).
    struct Fixture {
        var ids = IdentityMaker.repeatable(5)
        var project: Project
        var chapter: SectionID
        var a, b, c: SceneID
        var blocks: [TextBlock] = []

        init() throws {
            project = Project(id: ids.make())
            chapter = try project.addSection(role: .chapter, ids: &ids)
            a = ids.make()
            b = ids.make()
            c = ids.make()
            for word in ["one", "two", "three", "four"] as [ExactString] {
                blocks.append(TextBlock(id: ids.make(), text: word))
            }
            let header = project.sections[chapter]!.header
            try project.setSection(ProjectSection(header: header, scenes: [
                ProjectScene(id: a, title: "A", note: "note a", blocks: [blocks[0], blocks[1]]),
                ProjectScene(id: b, title: "B", note: "note b", blocks: [blocks[2]]),
                ProjectScene(id: c, title: "C", note: "note c", blocks: [blocks[3]]),
            ]))
        }

        var section: ProjectSection { project.sections[chapter]! }
        /// Position of the first character of a word.
        func at(_ index: Int) -> Int { section.position(of: blocks[index].id)! }
    }

    @Test("Splitting a paragraph: the first piece with text keeps the identity")
    func splitParagraph() throws {
        var fixture = try Fixture()
        try fixture.project.type("\n", replacing: 1..<1, in: fixture.chapter, ids: &fixture.ids)
        #expect(fixture.section.blocks[0].id == fixture.blocks[0].id)
        #expect(fixture.section.blocks[1].id != fixture.blocks[0].id)
        #expect(fixture.section.blocks[1].plainText == "ne")

        fixture = try Fixture()
        try fixture.project.type("\n", replacing: 0..<0, in: fixture.chapter, ids: &fixture.ids)
        #expect(fixture.section.blocks[0].length == 0)
        #expect(fixture.section.blocks[1].id == fixture.blocks[0].id)
        #expect(fixture.section.scenes[0].id == fixture.a)
        #expect(fixture.project.problems() == [])
    }

    @Test("Joining paragraphs: the first with text keeps the identity")
    func joinParagraphs() throws {
        var fixture = try Fixture()
        try fixture.project.type("", replacing: 3..<4, in: fixture.chapter, ids: &fixture.ids)
        #expect(fixture.section.blocks[0].id == fixture.blocks[0].id)
        #expect(fixture.section.blocks[0].plainText == "onetwo")

        // Deleting everything in the first paragraph and its break leaves the second as it was.
        fixture = try Fixture()
        try fixture.project.type("", replacing: 0..<4, in: fixture.chapter, ids: &fixture.ids)
        #expect(fixture.section.blocks[0] == fixture.blocks[1])
        #expect(fixture.project.problems() == [])
    }

    @Test("Deleting across a break joins the scenes and keeps the lost one's title and note")
    func joinScenes() throws {
        var fixture = try Fixture()
        try fixture.project.type("", replacing: (fixture.at(1) + 1)..<(fixture.at(3) + 1), in: fixture.chapter, ids: &fixture.ids)
        #expect(fixture.section.scenes.map(\.id) == [fixture.a])
        #expect(fixture.section.scenes[0].title == "A")
        #expect(fixture.section.scenes[0].header.absorbed.map(\.note) == ["note b", "note c"])
        #expect(fixture.section.plainText == "one\ntour\n")
        #expect(fixture.project.home(of: fixture.c) == .scene(fixture.a, in: fixture.chapter))
        #expect(fixture.project.problems() == [])
    }

    @Test("Deleting all of a scene's text leaves the next scene itself")
    func deleteWholeSceneText() throws {
        var fixture = try Fixture()
        try fixture.project.type("", replacing: fixture.at(2)..<fixture.at(3), in: fixture.chapter, ids: &fixture.ids)
        #expect(fixture.section.scenes.map(\.id) == [fixture.a, fixture.c])
        #expect(fixture.section.scenes[1].title == "C")
        #expect(fixture.section.scenes[1].header.absorbed.map(\.note) == ["note b"])
        #expect(fixture.section.scenes[1].blocks == [fixture.blocks[3]])
    }

    @Test("Splitting a scene: title, note and identity stay with the first part that has text")
    func splitScene() throws {
        var fixture = try Fixture()
        let new = try fixture.project.splitScene(at: fixture.at(1), in: fixture.chapter, ids: &fixture.ids)
        #expect(fixture.section.scenes.map(\.id) == [fixture.a, new, fixture.b, fixture.c])
        #expect(fixture.section.scenes[0].blocks == [fixture.blocks[0]])
        #expect(fixture.section.scenes[1].blocks == [fixture.blocks[1]])
        #expect(fixture.section.scenes[1].title == "")

        fixture = try Fixture()
        let before = try fixture.project.splitScene(at: 0, in: fixture.chapter, ids: &fixture.ids)
        #expect(fixture.section.scenes.map(\.id) == [before, fixture.a, fixture.b, fixture.c])
        #expect(fixture.section.scenes[0].isUnwritten)
        #expect(fixture.project.problems() == [])
    }

    @Test("Cut and paste moves: paragraphs, scenes and decisions about them come back as themselves")
    func cutAndPaste() throws {
        var fixture = try Fixture()
        let passage = try #require(fixture.project.passage(in: fixture.blocks[2].id, 0..<5))
        let decision = fixture.project.addDecision(.onPurpose, passages: [passage], ids: &fixture.ids)
        let before = fixture.section
        // From the end of “two” to the end of “four”: scenes B and C entirely.
        let range = (fixture.at(1) + 3)..<(fixture.at(3) + 4)
        let taken = try fixture.project.cut(range, in: fixture.chapter, ids: &fixture.ids)
        #expect(fixture.section.scenes.map(\.id) == [fixture.a])
        #expect(fixture.section.scenes[0].header.absorbed.isEmpty)
        try fixture.project.paste(taken, replacing: range.lowerBound..<range.lowerBound, in: fixture.chapter, ids: &fixture.ids)
        #expect(fixture.section == before)
        let after = try #require(fixture.project.decisions.first { $0.id == decision })
        #expect(after.passages == [passage])
        #expect(fixture.project.stillReads(after.passages[0]))

        // A second paste is a copy: same words, title and note, new identities.
        try fixture.project.paste(taken, replacing: 0..<0, in: fixture.chapter, ids: &fixture.ids)
        #expect(fixture.project.problems() == [])
        #expect(fixture.section.scenes.filter { $0.title == "B" }.count == 2)
        #expect(fixture.section.scenes.filter { $0.id == fixture.b }.count == 1)
    }

    @Test("Words cut out of a paragraph take the decisions about them along")
    func cutWithinParagraphs() throws {
        var ids = IdentityMaker.repeatable(12), project = Project(id: ids.make())
        let chapter = try project.addSection(role: .chapter, ids: &ids)
        try project.type("One. Her hair was red. Two.\nThree. Four.\nFive.", replacing: 0..<0, in: chapter, ids: &ids)
        func about(_ words: String) {
            for block in project.sections[chapter]!.blocks {
                guard let place = block.plainText.onlyPlace(of: words) else { continue }
                project.addDecision(.misread, passages: [project.passage(in: block.id, place)!], ids: &ids)
            }
        }
        for words in ["hair was red", "Two", "Three"] { about(words) }
        let before = project

        // One sentence into another paragraph, and through the clipboard.
        var taken = try project.cut(5..<23, in: chapter, ids: &ids)
        taken = try Fragment(json: JSON(data: taken.json.data), place: "clipboard")
        #expect(!project.stillReads(project.decisions[0].passages[0]))
        let end = project.sections[chapter]!.length - 1
        try project.paste(taken, replacing: end..<end, in: chapter, ids: &ids)
        #expect(project.sections[chapter]!.plainText.contains("Five.Her hair was red."))
        #expect(project.decisions.flatMap(\.passages).allSatisfy(project.stillReads))
        // A second paste is a copy.
        let place = project.decisions[0].passages
        try project.paste(taken, replacing: 0..<0, in: chapter, ids: &ids)
        #expect(project.stillReads(project.decisions[0].passages[0]) && project.decisions[0].passages.map(\.quote) == place.map(\.quote))

        // From the middle of one paragraph to the middle of the next.
        project = before
        taken = try project.cut(23..<34, in: chapter, ids: &ids)
        try project.paste(taken, replacing: 0..<0, in: chapter, ids: &ids)
        #expect(project.sections[chapter]!.plainText.hasPrefix("Two.\nThree.One."))
        #expect(project.decisions.flatMap(\.passages).allSatisfy(project.stillReads))
    }

    @Test("Copy and paste never repeats an identity, not even inside footnotes")
    func copyAndPaste() throws {
        var project = try Samples.novel()
        var ids = IdentityMaker.repeatable(9)
        let section = try #require(project.sections.values.first { $0.title == "The crossing" })
        let all = try project.copy(0..<(section.length - 1), in: section.id)
        try project.paste(all, replacing: 5..<5, in: section.id, ids: &ids)
        try project.paste(all, replacing: 0..<0, in: section.id, ids: &ids)
        #expect(project.problems() == [])
        let footnotes = project.sections[section.id]!.blocks.flatMap(\.inlines).filter(\.isElement)
        #expect(footnotes.count == 3)
        #expect(Set(footnotes.compactMap(\.elementID)).count == 3)
    }

    @Test("Text from another project always gets new identities")
    func anotherProject() throws {
        var fixture = try Fixture()
        let other = try Samples.novel()
        let source = try #require(other.sections.values.first { $0.title == "The crossing" })
        let taken = try other.copy(0..<(source.length - 1), in: source.id)
        let clipboard = try Fragment(json: JSON(data: taken.json.data), place: "clipboard")
        #expect(clipboard == taken)
        try fixture.project.paste(clipboard, replacing: 0..<0, in: fixture.chapter, ids: &fixture.ids)
        #expect(fixture.project.problems() == [])
        #expect(Set(fixture.section.identities).isDisjoint(with: source.identities))
        #expect(fixture.section.plainText.hasPrefix(String(source.plainText.dropLast())))
    }

    @Test("Duplicating a scene or section copies words, title and note, with new identities")
    func duplicate() throws {
        var fixture = try Fixture()
        let copy = try fixture.project.duplicateScene(fixture.b, ids: &fixture.ids)
        #expect(fixture.section.scenes.map(\.id) == [fixture.a, fixture.b, copy, fixture.c])
        #expect(fixture.section.scenes[2].note == "note b")
        let chapter = try fixture.project.duplicateSection(fixture.chapter, ids: &fixture.ids)
        #expect(fixture.project.sections[chapter]?.plainText == fixture.section.plainText)
        #expect(fixture.project.problems() == [])
    }

    @Test("Undo and redo bring back every identity, note and decision exactly")
    func undo() throws {
        var fixture = try Fixture()
        var history = ProjectHistory()
        let start = fixture.project
        history.record("Delete", before: fixture.project)
        try fixture.project.type("", replacing: 0..<(fixture.at(3) + 2), in: fixture.chapter, ids: &fixture.ids)
        let after = fixture.project
        let undone = history.undo(&fixture.project)
        #expect(undone)
        #expect(fixture.project == start)
        let redone = history.redo(&fixture.project)
        #expect(redone)
        #expect(fixture.project == after)
    }

    @Test("Moving a scene between sections, and splitting and joining sections, keeps everything")
    func sections() throws {
        var fixture = try Fixture()
        let second = try fixture.project.splitSection(fixture.chapter, at: fixture.at(2), ids: &fixture.ids)
        #expect(fixture.section.scenes.map(\.id) == [fixture.a])
        #expect(fixture.project.sections[second]?.scenes.map(\.id) == [fixture.b, fixture.c])
        try fixture.project.updateSection(second) { $0.title = "Two"; $0.note = "keep me" }
        try fixture.project.moveScene(fixture.c, to: fixture.chapter, at: 0, ids: &fixture.ids)
        #expect(fixture.section.scenes.map(\.id) == [fixture.c, fixture.a])
        #expect(fixture.section.scenes[0].note == "note c")
        try fixture.project.moveScene(fixture.b, to: fixture.chapter, at: 9, ids: &fixture.ids)
        #expect(fixture.project.sections[second]?.blocks.count == 1)
        try fixture.project.joinSectionToPrevious(second, ids: &fixture.ids)
        #expect(fixture.section.header.absorbedSections.map(\.note) == ["keep me"])
        #expect(fixture.project.sections.count == 1)
        #expect(fixture.project.problems() == [])
    }

    @Test("A deleted part gives its chapters back, and a chapter keeps its world when it moves")
    func parts() throws {
        var project = try Samples.novel()
        let part = try #require(project.outline[.body].first)
        try project.deleteSection(part.section)
        #expect(project.outline[.body].map(\.section) == part.children.map(\.section))

        var collection = try Samples.collection()
        let story = try #require(collection.outline[.body].first).section
        let world = collection.world(of: story)
        try collection.moveSection(story, to: .unplaced)
        #expect(collection.world(of: story) == world)
        #expect(throws: EditError.wouldContainItself) { try collection.moveSection(story, to: .body, inside: story) }
        #expect(collection.problems() == [])
    }

    @Test("Text keeps its language when it lands among another")
    func language() throws {
        var fixture = try Fixture()
        let other = try fixture.project.addSection(role: .chapter, ids: &fixture.ids)
        try fixture.project.updateSection(other) { $0.language = "ro" }
        try fixture.project.type("bună", replacing: 0..<0, in: other, ids: &fixture.ids)
        let taken = try fixture.project.copy(0..<4, in: other)
        try fixture.project.paste(taken, replacing: 1..<1, in: fixture.chapter, ids: &fixture.ids)
        #expect(fixture.section.blocks[0].inlines == [
            .text("o", .none), .text("bună", Marks(language: "ro")), .text("ne", .none),
        ])

        // Joining a paragraph of another language into one of this keeps it marked.
        try fixture.project.updateBlock(fixture.blocks[1].id, in: fixture.chapter) { $0.language = "ru" }
        let end = fixture.section.blocks[0].length
        try fixture.project.type("", replacing: end..<(end + 1), in: fixture.chapter, ids: &fixture.ids)
        #expect(fixture.section.blocks[0].inlines.last == .text("two", Marks(language: "ru")))
    }

    @Test("Decisions follow their words, and are kept even when the words go")
    func passages() throws {
        var fixture = try Fixture()
        // “re” in “three”.
        let passage = try #require(fixture.project.passage(in: fixture.blocks[2].id, 2..<4))
        #expect(passage.quote == "re")
        fixture.project.addDecision(.missed, passages: [passage], ids: &fixture.ids)
        let start = fixture.at(2)
        try fixture.project.type("x\ny", replacing: (start + 1)..<(start + 1), in: fixture.chapter, ids: &fixture.ids)
        #expect(fixture.project.stillReads(fixture.project.decisions[0].passages[0]))
        #expect(fixture.project.decisions[0].passages[0].block != fixture.blocks[2].id)

        let section = fixture.section
        try fixture.project.type("", replacing: 0..<(section.length - 1), in: fixture.chapter, ids: &fixture.ids)
        let left = fixture.project.decisions[0].passages[0]
        #expect(left.quote == "re")
        #expect(!fixture.project.stillReads(left))
        #expect(fixture.section.block(left.block) != nil)
    }

    @Test("Two items said to be the same: links, names, notes and places inside survive")
    func joinItems() throws {
        var project = try Samples.novel()
        var ids = IdentityMaker.repeatable(3)
        let ilse = try #require(project.items.first { $0.name == "Ilse" }).id
        let other = project.addItem("The girl", foundAs: .person, ids: &ids)
        try project.updateItem(other) { $0.note = "Seen at the pier" }
        try project.joinItems(ilse, other)
        #expect(project.item(other)?.id == ilse)
        #expect(project.item(ilse)?.absorbed.first?.note == "Seen at the pier")
        let joined = project
        try project.partItem(other)
        #expect(project.item(other)?.id == other && project.item(other)?.note == "Seen at the pier" && project.item(ilse)?.absorbed == [])
        #expect(throws: EditError.noSuchItem) { try project.partItem(other) }
        project = joined

        let harbour = try #require(project.items.first { $0.name == "The harbour" }).id
        let lamp = try #require(project.items.first { $0.name == "The lamp room" }).id
        #expect(throws: EditError.wouldContainItself) { try project.setContainer(harbour, within: lamp) }
        try project.joinItems(lamp, harbour)
        #expect(project.problems() == [])
    }
}
