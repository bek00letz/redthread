import Foundation
import ProjectFile
import ProjectModel
import Testing

@Suite("Labels, targets and what the author told the memory")
struct LabelTests {
    var ids = IdentityMaker.repeatable(61)
    var project: Project
    let chapter: SectionID
    let done: LabelID
    let work: LabelID

    init() throws {
        project = Project(id: ids.make())
        chapter = try project.addSection(role: .chapter, ids: &ids)
        try project.type("One fish. Two fish.\nRed fish.", replacing: 0..<0, in: chapter, ids: &ids)
        (work, done) = (project.labels[0].id, project.labels[1].id)
    }

    private var scenes: [ProjectScene] { project.sections[chapter]?.scenes ?? [] }
    private func name(_ subject: Subject) -> ExactString? { project.label(of: subject)?.name }

    @Test("Labels are the author's own list: renamed, recoloured, reordered and removed like any other data")
    mutating func ownList() throws {
        #expect(project.labels.map(\.name) == ["Needs work", "Done"])
        let tide = project.addLabel(name: "Check the tide", color: .custom(.init("#A0C4E8")!), ids: &ids)
        let scene = scenes[0].id
        #expect(name(.scene(scene)) == nil)
        try project.setLabel(work, of: .scene(scene))
        try project.setLabel(tide, of: .scene(scene))
        try project.setLabel(done, of: .section(chapter))
        #expect(scenes[0].header.record.labels == [tide])
        try project.moveLabel(tide, to: 0)
        try project.updateLabel(tide) { $0.name = "Tide"; $0.color = .palette("sky") }
        #expect(project.labels.map(\.name) == ["Tide", "Needs work", "Done"])
        #expect(name(.scene(scene)) == "Tide" && name(.section(chapter)) == "Done")

        let before = project
        var history = ProjectHistory()
        history.record("Remove label", before: project)
        try project.removeLabel(tide)
        #expect(name(.scene(scene)) == nil && scenes[0].header.record.labels == [])
        #expect(throws: EditError.noSuchLabel) { try project.setLabel(tide, of: .scene(scene)) }
        #expect(throws: EditError.noSuchScene) { try project.setLabel(done, of: .scene(ids.make())) }
        let undone = history.undo(&project)
        #expect(undone && project == before)

        // An author who wants none keeps none.
        for label in project.labels { try project.removeLabel(label.id) }
        #expect(try project.throughFiles().project.labels == [])
    }

    @Test("Labels are used once something has one, or once the author made them their own")
    mutating func whetherUsed() throws {
        #expect(!project.usesLabels)
        #expect(try !project.throughFiles().project.usesLabels)
        let fresh = project
        for subject in [Subject.scene(scenes[0].id), .section(chapter)] {
            try project.setLabel(work, of: subject)
            #expect(project.usesLabels)
            try project.setLabel(nil, of: subject)
            #expect(!project.usesLabels)
        }
        try project.updateLabel(work) { $0.name = "Again" }
        #expect(project.usesLabels)
        project = fresh
        project.addLabel(name: "Check the tide", color: .palette("sky"), ids: &ids)
        #expect(project.usesLabels)
        project = fresh
        for label in project.labels { try project.removeLabel(label.id) }
        #expect(!project.usesLabels)
    }

    @Test("A label stays with the title and note: splitting, joining, moving, copying, cutting")
    mutating func followScenes() throws {
        let first = scenes[0].id
        try project.setLabel(work, of: .scene(first))
        let second = try project.splitScene(at: 10, in: chapter, ids: &ids)
        #expect(name(.scene(first)) == "Needs work" && name(.scene(second)) == nil)
        try project.setLabel(done, of: .scene(second))
        let copy = try project.duplicateScene(second, ids: &ids)
        #expect(name(.scene(copy)) == "Done")
        let other = try project.addSection(role: .chapter, ids: &ids)
        try project.moveScene(copy, to: other, at: 0, ids: &ids)
        #expect(name(.scene(copy)) == "Done")
        try project.joinSceneToPrevious(second)
        #expect(name(.scene(first)) == "Needs work")
        #expect(scenes[0].header.absorbed.map(\.labels) == [[done]])

        // A whole scene that is cut and pasted is still itself.
        let third = try project.splitScene(at: 10, in: chapter, ids: &ids)
        try project.setLabel(done, of: .scene(third))
        let end = try #require(project.sections[chapter]).length - 1
        let cut = try project.cut(9..<end, in: chapter, ids: &ids)
        #expect(scenes.count == 1)
        try project.paste(cut, replacing: 9..<9, in: chapter, ids: &ids)
        #expect(scenes.map(\.id) == [first, third] && name(.scene(third)) == "Done")
    }

    @Test("In another project a pasted scene gets the label of the same name, or brings its own", arguments: [true, false])
    mutating func otherProject(_ hasLabel: Bool) throws {
        let second = try project.splitScene(at: 10, in: chapter, ids: &ids)
        try project.setLabel(done, of: .scene(second))
        let copied = try project.copy(0..<(try #require(project.sections[chapter]).length - 1), in: chapter)
        let clip = try Fragment(json: JSON(data: copied.json.data), place: "clipboard")
        #expect(clip == copied)

        var elsewhere = Project(id: ids.make())
        let page = try elsewhere.addSection(role: .chapter, ids: &ids)
        try elsewhere.updateLabel(elsewhere.labels[1].id) { $0.color = .palette("sky") }
        if !hasLabel { try elsewhere.removeLabel(elsewhere.labels[1].id) }
        let own = elsewhere.labels
        try elsewhere.paste(clip, replacing: 0..<0, in: page, ids: &ids)
        let scene = try #require(elsewhere.sections[page]?.scenes.last)
        let label = try #require(elsewhere.label(of: .scene(scene.id)))
        #expect(label.name == "Done" && label.id != done)
        #expect(label.color == .palette(hasLabel ? "sky" : "pistachio"))
        #expect(elsewhere.labels == (hasLabel ? own : own + [label]))
        #expect(elsewhere.problems() == [])
    }

    @Test("Label and target stay with a section that is split or joined, and come along when it is duplicated")
    mutating func followSections() throws {
        try project.setLabel(done, of: .section(chapter))
        try project.updateSection(chapter) { $0.wordTarget = 3000 }
        let copy = try project.duplicateSection(chapter, ids: &ids)
        #expect(name(.section(copy)) == "Done" && project.sections[copy]?.header.wordTarget == 3000)
        let rest = try project.splitSection(copy, at: 10, ids: &ids)
        #expect(name(.section(rest)) == nil && project.sections[rest]?.header.wordTarget == nil)
        #expect(name(.section(copy)) == "Done")
        try project.joinSectionToPrevious(copy, ids: &ids)
        let record = try #require(project.sections[chapter]?.header.absorbedSections.first)
        #expect(record.labels == [done] && record.wordTarget == 3000)
        #expect(project.home(of: copy) == chapter)
        #expect(try project.throughFiles().project == project)
    }

    @Test("Several labels from a newer version, and one the project does not know, are kept until the author chooses")
    mutating func newerLabels() throws {
        let unknown: LabelID = ids.make()
        let scene = scenes[0].id, several = [unknown, done, work]
        try project.updateScene(scene) { $0.labels = several }
        let read = try project.throughFiles()
        #expect(read.notices == [] && read.project == project)
        #expect(name(.scene(scene)) == "Done")
        try project.setLabel(work, of: .scene(scene))
        #expect(scenes[0].header.record.labels == [work])
    }

    @Test("Targets are off unless set, and no words is no target")
    mutating func targets() throws {
        let plain = String(decoding: ProjectParts.projectPart(project).data, as: UTF8.self)
        #expect(!plain.contains("Target"))
        project.wordTarget = 90_000
        project.dayTarget = 500
        #expect(try project.throughFiles().project == project)
        project.wordTarget = 0
        project.dayTarget = -1
        try project.updateSection(chapter) { $0.wordTarget = 0 }
        #expect(project.wordTarget == nil && project.dayTarget == nil && project.sections[chapter]?.header.wordTarget == nil)
    }

    @Test("A rename reaches the words, the answers about them and the passages that hold them, in one change")
    mutating func rename() throws {
        let block = scenes[0].blocks[0].id, world = project.worlds[0].id, otherWorld = project.addWorld(name: "Else", ids: &ids)
        project.addDecision(.sameThing, names: ["fish", "Two fish"], in: world, ids: &ids)
        project.addDecision(.onlyOne, names: ["fish"], in: otherWorld, ids: &ids)
        // The word alone, more than the word, only half of it, and the word beside it.
        for range in [4..<8, 0..<9, 4..<6, 10..<13] {
            let passage = try #require(project.passage(in: block, range))
            project.addDecision(.mention, passages: [passage], ids: &ids)
        }
        let text = try #require(project.texts.first { $0.place == .block(block) })
        var changes = [Project.NameChange(.block(block), was: text.text, parts: [.init(4..<8, "herring"), .init(14..<18, "herring")])]
        for (index, new) in ["herring", "Two herring"].enumerated() {
            let place = TextPlace.decisionName(project.decisions[0].id, index)
            let name = try #require(project.texts.first { $0.place == place }).text
            changes.append(.init(place, was: name, parts: [.init(0..<name.length, ExactString(new))]))
        }
        let before = project
        #expect(throws: EditError.textChanged) { try project.rename(changes + [.init(.projectTitle, was: "Another", parts: [])]) }
        #expect(project == before)
        try project.rename(changes)
        #expect(project.sections[chapter]?.plainText == "One herring. Two herring.\nRed fish.\n")
        #expect(project.decisions[0].names == ["herring", "Two herring"])
        #expect(project.decisions[1].names == ["fish"])
        #expect(project.decisions[2...].map { $0.passages[0].quote } == ["herring", "One herring.", "fi", "Two"])
        #expect(project.decisions[2...].map { project.stillReads($0.passages[0]) } == [true, true, false, true])
    }

    @Test("A passage can be in a footnote or a caption, and an item can be given its identity")
    func requestedByTheMemory() throws {
        var project = try Samples.novel()
        for words in ["flat boat", "gull"] {
            let block = try #require(project.sections.values.flatMap(\.blocks).flatMap(\.withInner).first { $0.plainText.contains(words) })
            #expect(project.sections.values.allSatisfy { $0.block(block.id) == nil })
            let low = try #require(block.plainText.range(of: words)).lowerBound.utf16Offset(in: block.plainText)
            let passage = try #require(project.passage(in: block.id, low..<(low + words.utf16.count)))
            #expect(passage.quote.string == words && project.stillReads(passage))
        }
        var ids = IdentityMaker.repeatable(62)
        let id: ItemID = ids.make(), other = project.items[0].id
        try project.addItem("Ansgar", id: id, foundAs: .person)
        #expect(project.item(id)?.name == "Ansgar")
        try project.joinItems(id, other)
        let section = try #require(project.sections.keys.first), before = project
        for used in [id, other, ItemID(section.uuid), ItemID(project.labels[0].id.uuid), ItemID(project.id.uuid)] {
            #expect(throws: EditError.identityInUse) { try project.addItem("Again", id: used) }
        }
        #expect(project == before)
    }
}
