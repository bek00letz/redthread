import Foundation
import Testing
import ProjectModel

/// A scene under Not placed has a section around it that goes when the scene finds a chapter.
@Suite("Scenes that stand alone")
struct LooseSceneTests {
    private var ids = IdentityMaker.repeatable(77)
    private var project: Project
    private let home: SectionID, other: SectionID
    private let scene: SceneID
    private let label: LabelID, second: LabelID

    init() throws {
        project = Project(id: ids.make(), title: "The Salt Ferry")
        home = try project.addSection(role: .chapter, title: "The crossing", ids: &ids)
        other = try project.addSection(role: .chapter, title: "A letter", ids: &ids)
        try project.type("The lamp was out.", replacing: 0..<0, in: home, ids: &ids)
        scene = try project.splitScene(at: 8, in: home, ids: &ids)
        label = project.labels[0].id
        second = project.labels[1].id
    }

    /// The names of the stored fields, so that a new one is noticed.
    private func fields(of value: Any) -> Set<String> { Set(Mirror(reflecting: value).children.compactMap(\.label)) }

    private var extras: JSONObject {
        var extras = JSONObject()
        extras["later"] = .string("Kept.")
        return extras
    }

    /// Says something in every field a scene has.
    private mutating func fillScene() throws {
        let label = label, extras = extras
        try project.updateScene(scene) {
            $0.title = "The lamp house"
            $0.note = "Whose hand?"
            $0.labels = [label]
            $0.wordTarget = 800
            $0.extras = extras
        }
        // Another scene that was joined to it.
        let joined = try project.splitScene(at: 12, in: home, ids: &ids)
        try project.updateScene(joined) { $0.title = "Joined" }
        try project.joinSceneToPrevious(joined)
    }

    @Test("Nothing a scene has is lost when it is set aside, and going back leaves no trace")
    mutating func aside() throws {
        try fillScene()
        let before = project, whole = try #require(project.sections[home]?.scenes.last)
        // If this fails, a field was added: say something in it above, so that the way there and back is checked.
        #expect(fields(of: whole) == ["header", "blocks"])
        #expect(fields(of: whole.header) == ["record", "absorbed"])
        #expect(fields(of: whole.header.record) == ["id", "title", "note", "labels", "wordTarget", "extras"])
        #expect(!whole.header.absorbed.isEmpty)

        let holder = try project.setAside(scene, ids: &ids)
        #expect(project.sections[holder]?.scenes == [whole])
        #expect(project.sections[holder]?.looseScene == whole)
        #expect(project.problems() == [])
        try project.moveLooseScene(from: holder, to: home, at: 1, ids: &ids)
        #expect(project == before)
    }

    @Test("A chapter's own language and world stay with a scene that is set aside")
    mutating func place() throws {
        try project.updateSection(home) { $0.language = LanguageTag(name: "fr") }
        let world = World(id: ids.make(), name: "Elsewhere")
        project.worlds.append(world)
        try project.updateSection(home) { $0.world = world.id }
        let before = project
        let holder = try project.setAside(scene, ids: &ids)
        #expect(project.language(of: holder) == LanguageTag(name: "fr") && project.world(of: holder) == world.id)
        #expect(project.sections[holder]?.scenes == before.sections[home]?.scenes.suffix(1))
        try project.moveLooseScene(from: holder, to: home, at: 1, ids: &ids)
        #expect(project == before)
    }

    /// What becomes of each field of the holder.
    private enum Fate {
        /// It is found in the chapter afterwards.
        case carried((inout SectionHeader) -> Void, (ProjectSection, ProjectScene) -> Bool)
        /// The holder stays a section, so nothing can be lost.
        case stays((inout SectionHeader) -> Void)
        /// It belongs to the holder or its place, not to the scene.
        case holdersOwn
    }

    @Test("Whatever is said about the holder comes along into the chapter, or keeps the holder where it is")
    mutating func holder() throws {
        let label = label, world = project.worlds[0].id, extras = extras
        let joinedScene = SceneRecord(id: ids.make(), title: "Joined scene")
        let joinedSection = SectionRecord(id: ids.make(), title: "Joined section")
        let fates: [String: Fate] = [
            "id": .holdersOwn,
            "role": .holdersOwn,
            "title": .carried({ $0.title = "Aside" }) { $1.title == "Aside" },
            "note": .carried({ $0.note = "Or later?" }) { $1.note == "Or later?" },
            "labels": .carried({ $0.labels = [label] }) { $1.header.record.labels == [label] },
            "wordTarget": .carried({ $0.wordTarget = 1200 }) { $1.header.record.wordTarget == 1200 },
            // As for every scene that moves, its words are marked and its world is the chapter's.
            "language": .carried({ $0.language = LanguageTag(name: "fr") }) {
                $1.blocks.allSatisfy { $0.header.language == LanguageTag(name: "fr") }
            },
            "world": .carried({ $0.world = world }) { section, _ in section.header.world == nil },
            "absorbedScenes": .carried({ $0.absorbedScenes = [joinedScene] }) { $1.header.absorbed == [joinedScene] },
            "absorbedSections": .carried({ $0.absorbedSections = [joinedSection] }) { section, _ in
                section.header.absorbedSections == [joinedSection]
            },
            "extras": .stays { $0.extras = extras },
        ]
        let holder = try project.setAside(scene, ids: &ids)
        let start = project, header = try #require(project.sections[holder]?.header)
        // If this fails, a field was added: decide in `looseScene` what becomes of it, and say so here.
        #expect(fields(of: header) == Set(fates.keys))
        #expect(fields(of: try #require(project.sections[holder])) == ["header", "opening", "scenes"])

        for (name, fate) in fates {
            project = start
            switch fate {
            case .holdersOwn: continue
            case .carried(let say, let isThere):
                project.sections[holder] = header.said(say, project.sections[holder])
                try project.moveLooseScene(from: holder, to: other, at: 0, ids: &ids)
                let section = try #require(project.sections[other]), moved = try #require(section.scenes.first)
                #expect(moved.id == scene && isThere(section, moved), "\(name)")
                #expect(project.sections[holder] == nil && project.problems() == [], "\(name)")
            case .stays(let say):
                project.sections[holder] = header.said(say, project.sections[holder])
                #expect(project.sections[holder]?.looseScene == nil, "\(name)")
            }
        }
    }

    @Test("Two titles or two notes are never made one, labels add up, and the newer target counts")
    mutating func both() throws {
        try fillScene()
        let holder = try project.setAside(scene, ids: &ids), start = project
        try project.updateSection(holder) { $0.title = "Another title" }
        #expect(project.sections[holder]?.looseScene == nil)
        project = start
        try project.updateSection(holder) { $0.note = "Another note" }
        #expect(project.sections[holder]?.looseScene == nil)
        project = start
        try project.setLabel(second, of: .section(holder))
        try project.updateSection(holder) { $0.wordTarget = 500 }
        try project.moveLooseScene(from: holder, to: other, at: 0, ids: &ids)
        let record = try #require(project.sections[other]?.scenes.first?.header.record)
        #expect(record.labels == [second, label] && record.wordTarget == 500)
        #expect(project.label(of: .scene(scene))?.id == second)
    }
}

private extension SectionHeader {
    /// The section with something said about it.
    func said(_ say: (inout SectionHeader) -> Void, _ section: ProjectSection?) -> ProjectSection? {
        var header = self
        say(&header)
        #expect(header != self)
        return section.map { ProjectSection(header: header, opening: $0.opening, scenes: $0.scenes) }
    }
}
