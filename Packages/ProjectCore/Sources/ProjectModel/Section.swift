import Foundation

/// What a section is for. The form decides which are offered; none is forbidden.
public struct SectionRole: OpenName {
    public let name: ExactString
    public init(name: ExactString) { self.name = name }

    public static let part: SectionRole = "part"
    public static let chapter: SectionRole = "chapter"
    public static let prologue: SectionRole = "prologue"
    public static let epilogue: SectionRole = "epilogue"
    public static let story: SectionRole = "story"
    public static let essay: SectionRole = "essay"
    public static let poem: SectionRole = "poem"
    public static let script: SectionRole = "script"
    public static let act: SectionRole = "act"
    public static let spread: SectionRole = "spread"
    public static let titlePage: SectionRole = "title-page"
    public static let dedication: SectionRole = "dedication"
    public static let epigraph: SectionRole = "epigraph"
    public static let foreword: SectionRole = "foreword"
    public static let acknowledgements: SectionRole = "acknowledgements"
    public static let notes: SectionRole = "notes"
    public static let castList: SectionRole = "cast-list"
    /// Holds something with no home yet.
    public static let loose: SectionRole = "loose"
}

/// What the author said about a scene, kept whole even after the scene was joined to another.
public struct SceneRecord: Hashable, Sendable {
    public package(set) var id: SceneID
    public var title: ExactString
    /// The author's own note: what they picture, or what is planned.
    public var note: ExactString
    /// At most one for now. Changed with `Project.setLabel`.
    public package(set) var labels: [LabelID]
    /// How long the author wants it to be. Nil, the usual, means no target.
    public var wordTarget: Int? { didSet { wordTarget = wordTarget.flatMap(wordTargetOrNone) } }
    public var extras: JSONObject

    public init(
        id: SceneID, title: ExactString = "", note: ExactString = "", labels: [LabelID] = [],
        wordTarget: Int? = nil, extras: JSONObject = JSONObject()
    ) {
        self.id = id
        self.title = title
        self.note = note
        self.labels = labels
        self.wordTarget = wordTarget.flatMap(wordTargetOrNone)
        self.extras = extras
    }
}

/// A scene's record, plus the records of scenes that were joined into it.
public struct SceneHeader: Hashable, Sendable {
    public package(set) var record: SceneRecord
    /// Links to a joined scene lead here, and its title and note are still readable.
    public package(set) var absorbed: [SceneRecord]

    public init(record: SceneRecord, absorbed: [SceneRecord] = []) {
        self.record = record
        self.absorbed = absorbed
    }

    public var id: SceneID { record.id }

    package var allRecords: [SceneRecord] { [record] + absorbed }

    package mutating func absorb(_ headers: [SceneHeader]) {
        absorbed += headers.flatMap(\.allRecords)
    }
}

public struct ProjectScene: Hashable, Sendable, Identifiable {
    public package(set) var header: SceneHeader
    /// Never empty. A planned scene holds one empty paragraph.
    public private(set) var blocks: [TextBlock]

    public init(header: SceneHeader, blocks: [TextBlock]) {
        self.header = header
        self.blocks = blocks.isEmpty ? [TextBlock(id: BlockID(header.id.uuid.derived(2)))] : blocks
    }

    public init(id: SceneID, title: ExactString = "", note: ExactString = "", blocks: [TextBlock]) {
        self.init(header: SceneHeader(record: SceneRecord(id: id, title: title, note: note)), blocks: blocks)
    }

    public var id: SceneID { header.id }
    public var title: ExactString { header.record.title }
    public var note: ExactString { header.record.note }

    /// Planned but not written yet: no text at all.
    public var isUnwritten: Bool { blocks.allSatisfy { $0.length == 0 } }
}

public struct SectionRecord: Hashable, Sendable {
    public package(set) var id: SectionID
    public var title: ExactString
    public var note: ExactString
    public package(set) var labels: [LabelID]
    public package(set) var wordTarget: Int?
    public var extras: JSONObject

    public init(
        id: SectionID, title: ExactString = "", note: ExactString = "", labels: [LabelID] = [],
        wordTarget: Int? = nil, extras: JSONObject = JSONObject()
    ) {
        self.id = id
        self.title = title
        self.note = note
        self.labels = labels
        self.wordTarget = wordTarget.flatMap(wordTargetOrNone)
        self.extras = extras
    }
}

/// A target of no words is no target.
package func wordTargetOrNone(_ target: Int) -> Int? { target > 0 ? target : nil }

/// Everything about a section except its text.
public struct SectionHeader: Hashable, Sendable {
    public package(set) var id: SectionID
    public var role: SectionRole
    public var title: ExactString
    public var note: ExactString
    /// At most one for now. Changed with `Project.setLabel`.
    public package(set) var labels: [LabelID]
    /// How long the author wants it to be. Nil, the usual, means no target.
    public var wordTarget: Int? { didSet { wordTarget = wordTarget.flatMap(wordTargetOrNone) } }
    /// Set only where the section differs from the project.
    public var language: LanguageTag?
    /// Set only where the section belongs to another story world than its parent.
    public var world: WorldID?
    /// Scenes whose text became part of this section's own opening.
    public package(set) var absorbedScenes: [SceneRecord]
    /// Titles and notes of sections joined into this one.
    public package(set) var absorbedSections: [SectionRecord]
    public var extras: JSONObject

    public init(
        id: SectionID, role: SectionRole, title: ExactString = "", note: ExactString = "",
        labels: [LabelID] = [], wordTarget: Int? = nil,
        language: LanguageTag? = nil, world: WorldID? = nil,
        absorbedScenes: [SceneRecord] = [], absorbedSections: [SectionRecord] = [],
        extras: JSONObject = JSONObject()
    ) {
        self.id = id
        self.role = role
        self.title = title
        self.note = note
        self.labels = labels
        self.wordTarget = wordTarget.flatMap(wordTargetOrNone)
        self.language = language
        self.world = world
        self.absorbedScenes = absorbedScenes
        self.absorbedSections = absorbedSections
        self.extras = extras
    }
}

/// A chapter, story, essay, poem, act or any other division: the piece shown and edited at one time.
///
/// Text before the first scene belongs to the section itself. A piece without scenes is all opening,
/// so nothing has to pretend to be a scene. A section always holds at least one paragraph.
public struct ProjectSection: Hashable, Sendable, Identifiable {
    public package(set) var header: SectionHeader
    public private(set) var opening: [TextBlock]
    public private(set) var scenes: [ProjectScene]

    public init(header: SectionHeader, opening: [TextBlock] = [], scenes: [ProjectScene] = []) {
        self.header = header
        self.scenes = scenes
        self.opening = opening.isEmpty && scenes.isEmpty
            ? [TextBlock(id: BlockID(header.id.uuid.derived(3)))] : opening
    }

    public var id: SectionID { header.id }
    public var title: ExactString { header.title }

    public var blocks: [TextBlock] { opening + scenes.flatMap(\.blocks) }

    /// Length in UTF-16 units of the section as one text, every paragraph ending in one break.
    public var length: Int { blocks.reduce(0) { $0 + $1.length + 1 } }

    /// The section as one text, exactly as its attributed string spells it.
    public var plainText: String { blocks.reduce(into: "") { $0 += $1.plainText + "\n" } }

    /// Changes a scene's title, note or other details. Its identity cannot change.
    @discardableResult
    public mutating func updateScene(_ id: SceneID, _ change: (inout SceneRecord) -> Void) -> Bool {
        guard let index = scenes.firstIndex(where: { $0.id == id }) else { return false }
        change(&scenes[index].header.record)
        scenes[index].header.record.id = id
        return true
    }

    /// Changes what is said about a scene and about those joined into it.
    package mutating func changeSceneHeader(_ id: SceneID, _ change: (inout SceneHeader) -> Void) {
        guard let index = scenes.firstIndex(where: { $0.id == id }) else { return }
        change(&scenes[index].header)
        scenes[index].header.record.id = id
    }

    package mutating func changeLabels(_ change: (inout [LabelID]) -> Void) {
        change(&header.labels)
        for index in header.absorbedScenes.indices { change(&header.absorbedScenes[index].labels) }
        for index in header.absorbedSections.indices { change(&header.absorbedSections[index].labels) }
        for index in scenes.indices { scenes[index].header.changeLabels(change) }
    }

    package func collectIdentities(into found: inout [UUID]) {
        found.append(id.uuid)
        found += header.absorbedScenes.map(\.id.uuid) + header.absorbedSections.map(\.id.uuid)
        for block in opening { block.collectIdentities(into: &found) }
        for scene in scenes {
            found += scene.header.allRecords.map(\.id.uuid)
            for block in scene.blocks { block.collectIdentities(into: &found) }
        }
    }

    package var identities: [UUID] {
        var found: [UUID] = []
        collectIdentities(into: &found)
        return found
    }
}

// MARK: - Storage

extension SceneRecord: Storable {
    public init(json: JSON, place: String) throws {
        var fields = try FieldReader(json, place: place)
        id = try fields.requiredIdentity("id")
        title = try fields.text("title") ?? ""
        note = try fields.text("note") ?? ""
        labels = try fields.identities("labels")
        wordTarget = try fields.integer("wordTarget").flatMap(wordTargetOrNone)
        extras = fields.rest
    }

    public var json: JSON {
        var fields = FieldWriter()
        fields.set("id", id)
        fields.set("title", text: title)
        fields.set("note", text: note)
        fields.set("labels", labels)
        fields.set("wordTarget", wordTarget.map(JSON.integer))
        return fields.finish(extras)
    }
}

extension SectionRecord: Storable {
    public init(json: JSON, place: String) throws {
        var fields = try FieldReader(json, place: place)
        id = try fields.requiredIdentity("id")
        title = try fields.text("title") ?? ""
        note = try fields.text("note") ?? ""
        labels = try fields.identities("labels")
        wordTarget = try fields.integer("wordTarget").flatMap(wordTargetOrNone)
        extras = fields.rest
    }

    public var json: JSON {
        var fields = FieldWriter()
        fields.set("id", id)
        fields.set("title", text: title)
        fields.set("note", text: note)
        fields.set("labels", labels)
        fields.set("wordTarget", wordTarget.map(JSON.integer))
        return fields.finish(extras)
    }
}

extension ProjectScene: Storable {
    public init(json: JSON, place: String) throws {
        var fields = try FieldReader(json, place: place)
        let id: SceneID = try fields.requiredIdentity("id")
        let title = try fields.text("title") ?? ""
        let note = try fields.text("note") ?? ""
        let labels: [LabelID] = try fields.identities("labels")
        let wordTarget = try fields.integer("wordTarget")
        let absorbed: [SceneRecord] = try fields.list("joined")
        let blocks: [TextBlock] = try fields.list("blocks")
        let record = SceneRecord(
            id: id, title: title, note: note, labels: labels, wordTarget: wordTarget, extras: fields.rest
        )
        self.init(header: SceneHeader(record: record, absorbed: absorbed), blocks: blocks)
    }

    public var json: JSON {
        var fields = FieldWriter()
        fields.set("id", id)
        fields.set("title", text: title)
        fields.set("note", text: note)
        fields.set("labels", header.record.labels)
        fields.set("wordTarget", header.record.wordTarget.map(JSON.integer))
        fields.set("joined", header.absorbed)
        fields.set("blocks", blocks)
        return fields.finish(header.record.extras)
    }
}

extension ProjectSection: Storable {
    public init(json: JSON, place: String) throws {
        var fields = try FieldReader(json, place: place)
        let id: SectionID = try fields.requiredIdentity("id")
        let role: SectionRole = try fields.name("role") ?? .chapter
        let title = try fields.text("title") ?? ""
        let note = try fields.text("note") ?? ""
        let labels: [LabelID] = try fields.identities("labels")
        let wordTarget = try fields.integer("wordTarget")
        let language: LanguageTag? = try fields.name("language")
        let world: WorldID? = try fields.identity("world")
        let absorbedScenes: [SceneRecord] = try fields.list("joinedScenes")
        let absorbedSections: [SectionRecord] = try fields.list("joinedSections")
        let opening: [TextBlock] = try fields.list("opening")
        let scenes: [ProjectScene] = try fields.list("scenes")
        self.init(
            header: SectionHeader(
                id: id, role: role, title: title, note: note, labels: labels, wordTarget: wordTarget,
                language: language, world: world,
                absorbedScenes: absorbedScenes, absorbedSections: absorbedSections, extras: fields.rest
            ),
            opening: opening, scenes: scenes
        )
    }

    public var json: JSON {
        var fields = FieldWriter()
        fields.set("id", id)
        fields.set("role", name: header.role)
        fields.set("title", text: title)
        fields.set("note", text: header.note)
        fields.set("labels", header.labels)
        fields.set("wordTarget", header.wordTarget.map(JSON.integer))
        fields.set("language", name: header.language)
        fields.set("world", header.world)
        fields.set("joinedScenes", header.absorbedScenes)
        fields.set("joinedSections", header.absorbedSections)
        fields.set("opening", opening)
        fields.set("scenes", scenes)
        return fields.finish(header.extras)
    }
}
