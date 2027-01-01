import Foundation
import ProjectFile
import ProjectModel
import Testing

@Suite("Storylines: a label, and where it comes out")
struct StorylineTests {
    var ids = IdentityMaker.repeatable(73)
    var project: Project
    let part: SectionID, chapter: SectionID, next: SectionID
    let scenes: [SceneID]
    let boat: LabelID, letter: LabelID

    init() throws {
        project = Project(id: ids.make())
        part = try project.addSection(role: .part, ids: &ids)
        chapter = try project.addSection(role: .chapter, inside: part, ids: &ids)
        next = try project.addSection(role: .chapter, inside: part, ids: &ids)
        try project.type("One fish. Two fish. Red fish.", replacing: 0..<0, in: chapter, ids: &ids)
        try project.type("Blue fish.", replacing: 0..<0, in: next, ids: &ids)
        let first = try #require(project.sections[chapter]?.scenes.first).id
        let third = try project.splitScene(at: 20, in: chapter, ids: &ids)
        let second = try project.splitScene(at: 10, in: chapter, ids: &ids)
        scenes = [first, second, third]
        boat = project.addLabel(name: "The boat", color: .palette("sky"), ids: &ids)
        letter = project.addLabel(name: "The letter", color: .palette("rose"), ids: &ids)
    }

    private func worn(_ scene: Int) -> [LabelID] {
        project.sections[chapter]?.scenes.first { $0.id == scenes[scene] }?.header.record.labels ?? []
    }

    @Test("A scene can be in several, and its mark and its other labels stay as they are")
    mutating func several() throws {
        let work = project.labels[0].id
        try project.setLabel(work, of: .scene(scenes[0]))
        for storyline in [boat, letter, boat] { try project.setStoryline(storyline, true, of: .scene(scenes[0])) }
        #expect(worn(0) == [work, boat, letter] && project.label(of: .scene(scenes[0]))?.id == work)
        try project.setStoryline(boat, false, of: .scene(scenes[0]))
        #expect(worn(0) == [work, letter])
        #expect(project.isIn(letter, .scene(scenes[0])) && !project.isIn(letter, .scene(scenes[1])))
    }

    @Test("In the sidebar's menu a storyline is beside the one other label, and None takes off all of them")
    mutating func besideTheLabel() throws {
        let (work, done) = (project.labels[0].id, project.labels[1].id), scene = Subject.scene(scenes[0])
        try project.setStoryline(boat, true, of: scene)
        try project.setEnd(of: letter, scene)
        try project.setLabel(work, of: scene)
        #expect(worn(0) == [work, boat, letter])
        try project.setLabel(done, of: scene)
        #expect(worn(0) == [done, boat, letter] && project.end(of: letter) == scene)
        try project.setLabel(nil, of: scene)
        #expect(worn(0) == [] && project.end(of: letter) == nil)
        try project.setLabel(boat, of: scene)
        try project.setLabel(letter, of: scene)
        #expect(worn(0) == [boat, letter])
    }

    @Test("A label on a part or a chapter counts for what is in it, and taking one scene off leaves it on the rest")
    mutating func inside() throws {
        try project.setLabel(boat, of: .section(part))
        #expect(scenes.allSatisfy { project.isIn(boat, .scene($0)) } && project.isIn(boat, .section(next)))
        try project.setStoryline(boat, false, of: .scene(scenes[1]))
        #expect([0, 1, 2].map { worn($0) } == [[boat], [], [boat]])
        #expect(project.sections[part]?.header.labels == [] && project.sections[chapter]?.header.labels == [])
        #expect(project.isIn(boat, .section(next)))
        // A whole chapter off is off for its scenes too.
        try project.setStoryline(boat, false, of: .section(chapter))
        #expect([0, 1, 2].allSatisfy { worn($0).isEmpty } && project.isIn(boat, .section(next)))
    }

    @Test("What is shown as one: labels in use, not the ones a project starts with, and always the author's word")
    mutating func which() throws {
        let work = project.labels[0].id
        #expect(project.storylines == [])
        try project.setLabel(work, of: .scene(scenes[0]))
        try project.setLabel(boat, of: .scene(scenes[1]))
        #expect(project.storylines.map(\.id) == [boat])
        try project.updateLabel(boat) { $0.isStoryline = false }
        try project.updateLabel(letter) { $0.isStoryline = true }
        #expect(project.storylines.map(\.id) == [letter])
        try project.setStoryline(work, true, of: .scene(scenes[2]))
        #expect(project.storylines.map(\.id) == [work, letter])
        try project.updateLabel(work) { $0.isStoryline = nil; $0.name = "The cook" }
        #expect(project.storylines.map(\.id) == [work, letter])
    }

    @Test("Where it comes out moves with the scene, goes with it, and comes back with it")
    mutating func end() throws {
        try project.setEnd(of: boat, .scene(scenes[2]))
        #expect(worn(2) == [boat] && project.end(of: boat) == .scene(scenes[2]))
        try project.moveScene(scenes[2], to: next, at: 0, ids: &ids)
        #expect(project.end(of: boat) == .scene(scenes[2]))
        try project.moveScene(scenes[2], to: chapter, at: 2, ids: &ids)
        try project.joinSceneToPrevious(scenes[2])
        #expect(project.end(of: boat) == .scene(scenes[1]))

        let before = project
        try project.deleteSection(chapter)
        #expect(project.end(of: boat) == nil && project.problems() == [])
        #expect(try project.throughFiles().project == project)
        #expect(before.end(of: boat) == .scene(scenes[1]))

        project = before
        try project.setEnd(of: boat, nil)
        #expect(project.end(of: boat) == nil && project.isStoryline(boat))
    }

    @Test("A storyline can't come out where it isn't")
    mutating func endTakenOff() throws {
        try project.setLabel(boat, of: .section(part))
        try project.setEnd(of: boat, .scene(scenes[2]))
        try project.setStoryline(boat, false, of: .scene(scenes[0]))
        #expect(project.end(of: boat) == .scene(scenes[2]))
        try project.setStoryline(boat, false, of: .section(chapter))
        #expect(project.end(of: boat) == nil && project.labels.first { $0.id == boat }?.comesOut == nil)
    }

    @Test("The file holds two small fields after the others, only once there is something to say")
    mutating func file() throws {
        func text() throws -> String { String(decoding: try #require(project.labels.first { $0.id == boat }).json.data, as: UTF8.self) }
        #expect(try !text().contains("storyline") && !text().contains("comesOut"))
        try project.setEnd(of: boat, .scene(scenes[1]))
        let order = try ["\"color\"", "\"storyline\"", "\"comesOut\""].map { try #require(text().range(of: $0)).lowerBound }
        #expect(order == order.sorted())
        let read = try project.throughFiles()
        #expect(read.project == project && read.notices == [])
    }

    @Test("In another book it is still a storyline, and is open there")
    mutating func elsewhere() throws {
        try project.setEnd(of: boat, .scene(scenes[1]))
        let copied = try project.copy(0..<(try #require(project.sections[chapter]).length - 1), in: chapter)
        var other = Project(id: ids.make())
        let page = try other.addSection(role: .chapter, ids: &ids)
        try other.paste(copied, replacing: 0..<0, in: page, ids: &ids)
        let label = try #require(other.labels.last)
        #expect(label.name == "The boat" && label.isStoryline == true && label.comesOut == nil)
    }
}
