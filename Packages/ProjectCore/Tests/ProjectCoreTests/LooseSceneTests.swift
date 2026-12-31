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

    // MARK: Setting words loose

    /// A chapter with these scenes of these paragraphs, in place of what `init` made.
    private mutating func fill(_ scenes: [[String]]) throws {
        let header = try #require(project.sections[home]).header
        let scenes = scenes.map { ProjectScene(id: ids.make(), blocks: $0.map { TextBlock(id: ids.make(), text: ExactString($0)) }) }
        try project.setSection(ProjectSection(header: header, scenes: scenes))
    }

    private func texts(_ id: SectionID) -> [[String]] { project.sections[id]!.scenes.map { $0.blocks.map(\.plainText) } }

    private func range(_ first: String, _ last: String? = nil) -> Range<Int> {
        let text = project.sections[home]!.plainText as NSString, end = text.range(of: last ?? first)
        return text.range(of: first).location..<end.location + end.length
    }

    @Test("Whole paragraphs go and leave no empty one, whether their last break was selected or not", arguments: [0, 1])
    mutating func whole(_ more: Int) throws {
        try fill([["One.", "Two.", "Three.", "Four."]])
        let blocks = project.sections[home]!.blocks.map(\.id), selection = range("Two.", "Three.")
        let result = try project.setLoose(selection.lowerBound..<selection.upperBound + more, in: home, ids: &ids)
        #expect(texts(home) == [["One.", "Four."]] && texts(result.holders[0]) == [["Two.", "Three."]])
        #expect(project.sections[result.holders[0]]?.blocks.map(\.id) == [blocks[1], blocks[2]])
        #expect(result.caret == 5 && project.outline[.unplaced].map(\.section) == result.holders)
        #expect(project.problems().isEmpty)
    }

    @Test("Half a paragraph is split cleanly, and what stays reads on", arguments: [
        ("One. Two. Three.", "Two.", "One. Three.", 5), ("One. Two. Three.", " Two. ", "One. Three.", 5), ("One. Two.", "One.", "Two.", 0),
        ("One. Two.", "Two.", "One.", 4), ("unbroken", "bro", "unken", 2), ("a\u{2028}b\u{2028}c", "b", "a\u{2028}c", 2),
        ("Она ушла. Он остался. Всё.", "Он остался.", "Она ушла. Всё.", 10), ("潮が引いた。舟は赤い。", "潮が引いた。", "舟は赤い。", 0),
    ])
    mutating func half(_ text: String, _ words: String, _ rest: String, _ caret: Int) throws {
        try fill([[text]])
        let result = try project.setLoose(range(words), in: home, ids: &ids)
        #expect(texts(home) == [[rest]] && texts(result.holders[0]) == [[words.trimmingCharacters(in: .whitespaces)]])
        #expect(result.caret == caret && project.problems().isEmpty)
    }

    @Test("From the middle of one paragraph to the middle of another, the two halves that stay are two paragraphs")
    mutating func halves() throws {
        try fill([["One a. One b.", "Two.", "Three a. Three b."]])
        let result = try project.setLoose(range("One b.", "Three a."), in: home, ids: &ids)
        #expect(texts(home) == [["One a.", "Three b."]] && texts(result.holders[0]) == [["One b.", "Two.", "Three a."]])
        #expect(result.caret == 7 && project.problems().isEmpty)
    }

    @Test("Words of several scenes stay as many scenes, and a whole one keeps its title")
    mutating func several() throws {
        try fill([["One a. One b."], ["Two."], ["Three."]])
        let middle = project.sections[home]!.scenes[1].id, name = project.sections[home]!.scenes[0].id
        try project.updateScene(middle) { $0.title = "The lamp house" }
        try project.updateScene(name) { $0.title = "Stays" }
        let result = try project.setLoose(range("One b.", "Two."), in: home, ids: &ids)
        #expect(texts(home) == [["One a."], ["Three."]] && result.holders.map(texts) == [[["One b."]], [["Two."]]])
        #expect(project.sections[result.holders[1]]?.scenes[0].title == "The lamp house" && project.sections[home]?.scenes[0].title == "Stays")
        #expect(project.sections[result.holders[0]]?.scenes[0].title == "" && result.caret == 6)
        #expect(project.outline[.unplaced].map(\.section) == result.holders && project.problems().isEmpty)
    }

    @Test("The first words of a scene go without its title, and the last ones leave the caret above the break")
    mutating func edges() throws {
        try fill([["One.", "Two."], ["Three."]])
        let first = project.sections[home]!.scenes[0].id
        try project.updateScene(first) { $0.title = "The lamp house" }
        var other = project
        let second = range("Two.")
        let holder = try project.setLoose(range("One."), in: home, ids: &ids).holders[0]
        #expect(project.sections[home]?.scenes[0].id == first && project.sections[holder]?.scenes[0].title == "")
        #expect(try other.setLoose(second, in: home, ids: &ids).caret == 4)
    }

    @Test("All of a chapter can go, and leaves an empty page. Nothing, blank lines and what is loose already can't")
    mutating func ends() throws {
        try fill([["One.", "", "Two."]])
        #expect(!project.canSetLoose(0..<0, in: home) && !project.canSetLoose(4..<6, in: home))
        let holder = try project.setLoose(0..<project.sections[home]!.length, in: home, ids: &ids).holders[0]
        #expect(texts(holder) == [["One.", "", "Two."]] && project.sections[home]?.plainText == "\n")
        #expect(!project.canSetLoose(0..<10, in: holder) && project.canSetLoose(0..<4, in: holder))
        #expect(project.problems().isEmpty)
        // Text before the first scene is no scene, and still can go.
        let header = project.sections[other]!.header
        try project.setSection(ProjectSection(header: header, opening: [TextBlock(id: ids.make(), text: "Before.")]))
        let last = try project.setLoose(0..<7, in: other, ids: &ids)
        #expect(texts(last.holders[0]) == [["Before."]] && project.sections[other]?.plainText == "\n" && last.caret == 0)
        #expect(project.problems().isEmpty)
    }

    @Test("Footnotes, pictures, looks and decisions go with their words, and come back with them")
    mutating func belongings() throws {
        let header = try #require(project.sections[home]).header
        let note = Footnote(id: ids.make(), content: [TextBlock(id: ids.make(), text: "Below.")]), picture = Picture(id: ids.make(), asset: try #require(AssetName(data: Data([1]), fileExtension: "png")))
        let block = TextBlock(header: BlockHeader(id: ids.make(), kind: .quote), inlines: [
            .text("She stayed. ", .none), .text("Nobody", Marks(styles: [.emphasis])), .text(" knew", .none), .footnote(note), .text(" why", .none), .picture(picture), .text(".", .none),
        ])
        try project.setSection(ProjectSection(header: header, scenes: [ProjectScene(id: ids.make(), blocks: [block])]))
        let passage = try #require(project.passage(in: block.id, 12..<23))
        project.addDecision(.onPurpose, passages: [passage], ids: &ids)
        let holder = try project.setLoose(12..<project.sections[home]!.length, in: home, ids: &ids).holders[0]
        let loose = try #require(project.sections[holder]?.blocks.first)
        #expect(loose.inlines == Array(block.inlines.dropFirst()) && loose.kind == .quote && texts(home) == [["She stayed."]])
        let kept = project.decisions[0].passages[0]
        #expect(kept.block == loose.id && kept.range == 0..<11 && project.stillReads(kept))
        try project.moveLooseScene(from: holder, to: home, at: 1, ids: &ids)
        #expect(project.stillReads(project.decisions[0].passages[0]) && project.outline[.unplaced].isEmpty && project.problems().isEmpty)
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
