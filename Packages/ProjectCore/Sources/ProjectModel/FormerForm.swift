import Foundation

// Made a screenplay, a novel's pages of script follow the rules of a screenplay: every heading begins a scene, and a stage
// direction is action. Nothing in the text says afterwards which of it was there before. So the project remembers that, and
// making it a novel again gives back what was there. Whatever the author changed in between stays as they changed it.

/// What the project was before it was made something else, as far as the rules alone wouldn't bring it back. Most projects
/// have none.
public struct FormerForm: Hashable, Sendable {
    /// Things that were one and became another.
    package struct Turned: Hashable, Sendable {
        var was: ExactString
        var now: ExactString
        var ids: [UUID]
    }

    /// Scenes that begin only because this became a script.
    package struct Parted: Hashable, Sendable {
        var home: Home
        var ids: [SceneID]
    }

    /// What they were a part of.
    package enum Home: Hashable, Sendable {
        case scene(SceneID)
        /// The text before the first scene.
        case opening(SectionID)
    }

    var was: FormID
    /// If the project is something else by now, an older program made it that, and none of this is true any more.
    var now: FormID
    var sections: [Turned] = []
    var lines: [Turned] = []
    var scenes: [Parted] = []
    private var extras = JSONObject()

    fileprivate init(was: FormID, now: FormID) { (self.was, self.now) = (was, now) }

    fileprivate static func add(_ id: UUID, _ was: ExactString, _ now: ExactString, to list: inout [Turned]) {
        if let index = list.firstIndex(where: { $0.was == was && $0.now == now }) { list[index].ids.append(id) } else {
            list.append(Turned(was: was, now: now, ids: [id]))
        }
    }
}

extension Project {
    /// Makes it a novel, a screenplay, a play. No word changes, and nothing is guessed into names and lines. Going back gives
    /// back what was there, but for what the author changed in between.
    public mutating func setForm(_ new: FormID, ids: inout IdentityMaker) throws {
        guard new != form else { return }
        var original = self
        original.formerForm = nil
        if let formerForm, formerForm.now == form, formerForm.was != form { try original.comeBack(from: formerForm, ids: &ids) }
        var result = original
        if new != original.form {
            // From one script to another the scenes stay the ones there are.
            if ProjectForm.named(form).isScript, ProjectForm.named(new).isScript {
                result = self
                result.formerForm = nil
            }
            try result.turn(into: new, ids: &ids)
            result.formerForm = try result.former(original, ids: &ids)
        }
        result.extras[Self.formerFormKey] = nil
        self = result
    }

    /// In `project.json`. What can't be read there stays as it is until the form changes again.
    package static let formerFormKey: ExactString = "formerForm"

    /// What has to be known to go back to that project from this one.
    private func former(_ original: Project, ids: inout IdentityMaker) throws -> FormerForm? {
        var former = FormerForm(was: original.form, now: form), byRules = self
        try byRules.turn(into: original.form, ids: &ids)
        var hasTold = false
        for id in original.outline.all {
            guard let old = original.sections[id], let now = sections[id], let back = byRules.sections[id] else { continue }
            if old.header.role != back.header.role { FormerForm.add(id.uuid, old.header.role.name, now.header.role.name, to: &former.sections) }
            let (kinds, backKinds) = (now.kindsOfBlocks, back.kindsOfBlocks)
            for block in old.blocks {
                hasTold = hasTold || [.action, .stageDirection].contains(block.kind)
                guard let kind = kinds[block.id], backKinds[block.id] != block.kind else { continue }
                FormerForm.add(block.id.uuid, block.kind.name, kind.name, to: &former.lines)
            }
            let known = Set(old.scenes.map(\.id))
            guard now.scenes.contains(where: { !known.contains($0.id) }) else { continue }
            var homes: [BlockID: FormerForm.Home] = [:]
            for block in old.opening { homes[block.id] = .opening(id) }
            for scene in old.scenes { for block in scene.blocks { homes[block.id] = .scene(scene.id) } }
            for scene in now.scenes where !known.contains(scene.id) {
                guard let home = scene.blocks.lazy.compactMap({ homes[$0.id] }).first else { continue }
                if former.scenes.last?.home == home { former.scenes[former.scenes.count - 1].ids.append(scene.id) } else {
                    former.scenes.append(.init(home: home, ids: [scene.id]))
                }
            }
        }
        // With such a line in it, the form after the next one can change what this one left alone. So where it began is known.
        return hasTold || !former.sections.isEmpty || !former.lines.isEmpty || !former.scenes.isEmpty ? former : nil
    }

    private mutating func comeBack(from former: FormerForm, ids: inout IdentityMaker) throws {
        let before = self
        try turn(into: former.was, ids: &ids)
        for turned in former.sections {
            for id in turned.ids.map(SectionID.init) where before.sections[id]?.header.role.name == turned.now {
                try updateSection(id) { $0.role = SectionRole(name: turned.was) }
            }
        }
        var lines: [BlockID: (was: BlockKind, now: BlockKind)] = [:], homes: [SceneID: FormerForm.Home] = [:]
        for turned in former.lines { for id in turned.ids { lines[BlockID(id)] = (BlockKind(name: turned.was), BlockKind(name: turned.now)) } }
        for parted in former.scenes { for id in parted.ids { homes[id] = parted.home } }
        let used = scenesSpokenOf
        for (id, section) in before.sections {
            var kinds: [BlockID: BlockKind] = [:]
            for block in section.blocks { if let line = lines[block.id], line.now == block.kind { kinds[block.id] = line.was } }
            if !kinds.isEmpty { try turnLines(in: id) { kinds[$0.id] } }
            if let joined = sections[id]?.joining(homes, except: used) { try setSection(joined) }
        }
    }

    /// Scenes something outside the text leads to, such as a card on the pinboard.
    private var scenesSpokenOf: Set<SceneID> {
        let pins = board?.pins ?? []
        let subjects = pins.flatMap { $0.subjects + [$0.shows.subject].compactMap(\.self) } + decisions.flatMap(\.subjects) + kindAssignments.map(\.subject)
        return Set(subjects.filter { $0.form == .scene }.map { SceneID($0.uuid) })
    }
}

extension ProjectSection {
    fileprivate var kindsOfBlocks: [BlockID: BlockKind] { Dictionary(blocks.map { ($0.id, $0.kind) }) { first, _ in first } }

    /// Without the breaks inside what was one scene. A scene the author did something with stays one, and so does what comes
    /// after it: nobody said that it belongs to that one.
    /// - Returns: nil if there is none.
    fileprivate func joining(_ homes: [SceneID: FormerForm.Home], except used: Set<SceneID>) -> ProjectSection? {
        guard scenes.contains(where: { homes[$0.id] != nil }) else { return nil }
        var groups: [(home: FormerForm.Home, header: SceneHeader?, blocks: [TextBlock])] = [(.opening(id), nil, opening)]
        for scene in scenes {
            let own = FormerForm.Home.scene(scene.id)
            let home = scene.header.isPlain && !used.contains(scene.id) ? homes[scene.id] ?? own : own
            guard let last = groups.last, last.home == home else {
                groups.append((home, scene.header, scene.blocks))
                continue
            }
            groups[groups.count - 1].blocks += scene.blocks
            if home == own { groups[groups.count - 1].header = scene.header }
        }
        guard groups.count <= scenes.count else { return nil }
        return ProjectSection(header: header, opening: groups[0].blocks, scenes: groups.dropFirst().compactMap { group in
            group.header.map { ProjectScene(header: $0, blocks: group.blocks) }
        })
    }
}

// MARK: - In the file

extension FormerForm: Storable {
    public init(json: JSON, place: String) throws {
        var fields = try FieldReader(json, place: place)
        was = FormID(name: try fields.requiredText("form"))
        now = FormID(name: try fields.requiredText("now"))
        sections = try fields.list("sections")
        lines = try fields.list("lines")
        scenes = try fields.list("scenes")
        extras = fields.rest
    }

    public var json: JSON {
        var fields = FieldWriter()
        fields.set("form", name: was)
        fields.set("now", name: now)
        fields.set("sections", sections)
        fields.set("lines", lines)
        fields.set("scenes", scenes)
        return fields.finish(extras)
    }
}

extension FormerForm.Turned: Storable {
    public init(json: JSON, place: String) throws {
        var fields = try FieldReader(json, place: place)
        was = try fields.requiredText("was")
        now = try fields.requiredText("now")
        let found: [BlockID] = try fields.identities("ids")
        ids = found.map(\.uuid)
    }

    public var json: JSON {
        var fields = FieldWriter()
        fields.set("was", text: was)
        fields.set("now", text: now)
        fields.set("ids", ids.map { BlockID($0) })
        return fields.finish(JSONObject())
    }
}

extension FormerForm.Parted: Storable {
    public init(json: JSON, place: String) throws {
        var fields = try FieldReader(json, place: place)
        if let scene: SceneID = try fields.identity("scene") { home = .scene(scene) } else { home = .opening(try fields.requiredIdentity("opening")) }
        ids = try fields.identities("ids")
    }

    public var json: JSON {
        var fields = FieldWriter()
        switch home {
        case .scene(let scene): fields.set("scene", scene)
        case .opening(let section): fields.set("opening", section)
        }
        fields.set("ids", ids)
        return fields.finish(JSONObject())
    }
}
