import Foundation

/// The whole project as one value. Copying it is cheap, so undo and versions simply keep copies.
public struct Project: Hashable, Sendable, Identifiable {
    public package(set) var id: ProjectID
    public var title: ExactString
    public var author: ExactString
    public var language: LanguageTag
    /// Can be changed at any time. It changes what is offered and never touches the text. For the author's own change
    /// there is `setForm`, which also looks after what is still empty.
    public var form: FormID
    /// What going back to the form before needs. Nil if the rules alone would do.
    public package(set) var formerForm: FormerForm?
    public package(set) var outline: Outline
    public package(set) var sections: [SectionID: ProjectSection]
    public package(set) var kinds: [CardKind]
    public package(set) var findingRules: [FindingRule]
    /// What the author can mark scenes and sections with, in their order. May be empty.
    public package(set) var labels: [SceneLabel]
    /// How long the whole text should be. Nil, the usual, means no target.
    public var wordTarget: Int? { didSet { wordTarget = wordTarget.flatMap(wordTargetOrNone) } }
    /// How many words the author wants to write in a day. Nil, the usual, means no target.
    public var dayTarget: Int? { didSet { dayTarget = dayTarget.flatMap(wordTargetOrNone) } }
    /// How it is printed. Nil until the author chooses something.
    public var pages: PagePlan?
    public package(set) var worlds: [World]
    public package(set) var items: [StoryItem]
    public package(set) var decisions: [Decision]
    public package(set) var kindAssignments: [KindAssignment]
    /// Nil until the author pins something for the first time. From then on there is one, also if it is empty.
    public package(set) var board: Pinboard?
    public var extras: JSONObject
    package var storyExtras: JSONObject
    package var decisionsExtras: JSONObject

    public init(
        id: ProjectID, title: ExactString = "", author: ExactString = "",
        language: LanguageTag = "en", form: FormID = .novel
    ) {
        self.id = id
        self.title = title
        self.author = author
        self.language = language
        self.form = form
        outline = Outline()
        sections = [:]
        (kinds, findingRules) = StartingKinds.make(for: id)
        labels = StartingLabels.make(for: id)
        worlds = [World(id: WorldID(id.uuid.derived(0x10)))]
        items = []
        decisions = []
        kindAssignments = []
        extras = JSONObject()
        storyExtras = JSONObject()
        decisionsExtras = JSONObject()
    }

    // MARK: Identities

    package func collectIdentities(excluding section: SectionID? = nil) -> [UUID] {
        var found: [UUID] = [id.uuid]
        for (key, value) in sections where key != section { value.collectIdentities(into: &found) }
        // A section whose file could not be read still owns its place.
        found += outline.all.filter { sections[$0] == nil }.map(\.uuid)
        found += kinds.flatMap { [$0.id.uuid] + $0.replaces.map(\.uuid) }
        found += labels.map(\.id.uuid)
        found += worlds.map(\.id.uuid) + items.flatMap(\.allIDs).map(\.uuid) + decisions.map(\.id.uuid)
        found += board?.identities ?? []
        return found
    }

    /// Every rule that must hold after every operation. Empty when all is well.
    public func problems() -> [String] {
        var problems: [String] = []
        var seen: Set<UUID> = []
        for uuid in collectIdentities() where !seen.insert(uuid).inserted {
            problems.append("identity \(uuid) is used twice")
        }
        let listed = outline.all
        if Set(listed).count != listed.count { problems.append("a section is listed twice") }
        for id in sections.keys where !listed.contains(id) { problems.append("section \(id) is not listed") }
        for (id, section) in sections {
            if id != section.id { problems.append("section \(id) is filed under another identity") }
            if section.blocks.isEmpty { problems.append("section \(id) has no paragraph") }
            for scene in section.scenes where scene.blocks.isEmpty { problems.append("scene \(scene.id) has no paragraph") }
            for block in section.blocks where TextBlock.canonical(block.inlines) != block.inlines {
                problems.append("block \(block.id) is not in its canonical shape")
            }
            if let world = section.header.world, !worlds.contains(where: { $0.id == world }) {
                problems.append("section \(id) is in a world that does not exist")
            }
        }
        if worlds.isEmpty { problems.append("there is no story world") }
        if kinds.isEmpty { problems.append("there is no kind") }
        for item in items {
            if !worlds.contains(where: { $0.id == item.world }) { problems.append("item \(item.id) has no world") }
            if hasContainerLoop(item.id) { problems.append("item \(item.id) contains itself") }
        }
        for rule in findingRules where kind(rule.kind) == nil { problems.append("\(rule.finding) leads to no kind") }
        for assignment in kindAssignments where kind(assignment.kind) == nil {
            problems.append("\(assignment.subject.json) has a kind that does not exist")
        }
        if Set(kindAssignments.map(\.subject)).count != kindAssignments.count {
            problems.append("something has two kinds")
        }
        return problems
    }

    /// Whether nobody has put anything into it: it is a new project with at most one empty section, whatever its form
    /// and language. A note, a title, a label or a target is something, also without a word of text.
    public var isUntouched: Bool {
        guard sections.count <= 1, Set(outline.all) == Set(sections.keys), outline.extras == JSONObject(),
              sections.values.allSatisfy({ $0.length <= 1 })
        else { return false }
        var new = Project(id: id, language: language, form: form)
        let usual = ProjectForm.named(form).usualElement.kind
        // What an empty line waits for is the form's doing.
        func blank(_ block: TextBlock) -> TextBlock { TextBlock(id: block.id, kind: block.kind == usual ? usual : .paragraph) }
        new.outline = outline
        if board?.isEmpty == true { new.board = board }
        new.formerForm = formerForm
        for (key, section) in sections {
            let header = SectionHeader(id: key, role: section.header.role)
            new.sections[key] = ProjectSection(
                header: header, opening: section.opening.map(blank),
                scenes: section.scenes.map { ProjectScene(id: $0.id, blocks: $0.blocks.map(blank)) }
            )
        }
        return self == new
    }

    /// A separate project with the same content, such as "Save a copy as a new project".
    /// Identities inside stay as they are; only the project's own differs, so consent and caches start fresh.
    public func duplicated(ids: inout IdentityMaker) -> Project {
        var copy = self
        copy.id = ids.make()
        return copy
    }
}

// MARK: - Text

extension Project {
    /// The language a section is written in, its own or the project's.
    public func language(of id: SectionID) -> LanguageTag { sections[id]?.header.language ?? language }

    /// Runs one change on one section and moves the author's decisions along with their words.
    @discardableResult
    package mutating func edit(
        _ id: SectionID, _ change: (inout ProjectSection) throws -> EditMap?
    ) throws -> EditMap? {
        guard var section = sections[id] else { throw EditError.noSuchSection }
        let map = try change(&section)
        sections[id] = section
        if let map { follow(map) }
        return map
    }

    private mutating func follow(_ map: EditMap) {
        for index in decisions.indices where !decisions[index].passages.isEmpty {
            decisions[index].passages = decisions[index].passages.map { map.moved($0) }
        }
    }

    /// Typing, deleting and dictation. Continues the marks of the character before.
    public mutating func type(
        _ text: String, replacing range: Range<Int>, in id: SectionID, ids: inout IdentityMaker
    ) throws {
        let context = EditContext(language: language), isScript = ProjectForm.named(form).isScript
        let range = isScript && text.isEmpty ? sections[id]?.leavingHeading(range) ?? range : range
        // The first letter in an empty line above a heading makes it a line of the scene before.
        let isStructural = isScript && (text.isEmpty || text.contains("\n") || emptyLine(at: range.lowerBound, in: id) != nil)
        try edit(id) { $0.type(text, replacing: range, in: context, ids: &ids) }
        if isStructural { try beginScenes(in: id, ids: &ids) }
    }

    /// The Return key. After a heading or a cue it moves on to what the form says comes next.
    /// - Returns: where the caret goes.
    @discardableResult
    public mutating func splitBlock(at position: Int, in id: SectionID, ids: inout IdentityMaker) throws -> Int {
        let rules = ProjectForm.named(form)
        var caret = position + 1
        if let block = emptyLine(at: position, in: id), let kind = rules.element(block.kind)?.emptied {
            try setElement(rules.element(kind) ?? rules.usualElement, position..<position, in: id, ids: &ids)
            caret = position
        } else {
            try edit(id) { $0.splitBlock(at: position, form: rules, ids: &ids) }
            try beginScenes(in: id, ids: &ids)
        }
        return caret
    }

    public mutating func mark(
        _ range: Range<Int>, in id: SectionID, _ change: (inout Marks) -> Void
    ) throws {
        try edit(id) { section in
            section.mark(range, change)
            return nil
        }
    }

    /// Changes a paragraph's kind, level or language.
    public mutating func updateBlock(
        _ block: BlockID, in id: SectionID, _ change: (inout BlockHeader) -> Void
    ) throws {
        try edit(id) { section in
            section.updateBlock(block, change)
            return nil
        }
    }

    /// Makes every paragraph a range touches one of the form's elements. What is said below a name goes along
    /// (`Script.swift`).
    public mutating func setElement(
        _ element: ProjectForm.TextElement, _ range: Range<Int>, in id: SectionID, ids: inout IdentityMaker
    ) throws {
        let rules = ProjectForm.named(form), before = sections[id]
        try edit(id) { section in
            section.updateBlocks(touching: range) { header in
                header.kind = element.kind
                header.level = element.level
            }
            return nil
        }
        if let before { try linesFollow(from: before, range, in: id, rules, ids: &ids) }
    }

    /// Says which language the words in a range are in. Nothing is stored where that is already so.
    public mutating func setLanguage(_ language: LanguageTag, _ range: Range<Int>, in id: SectionID) throws {
        let own = self.language(of: id)
        try edit(id) { section in
            for (block, part) in section.blocks(touching: range) {
                let isUsual = language == block.header.language ?? own
                section.mark(part) { $0.language = isUsual ? nil : language }
            }
            return nil
        }
    }

    public func copy(_ range: Range<Int>, in id: SectionID) throws -> Fragment {
        guard let section = sections[id] else { throw EditError.noSuchSection }
        var fragment = section.copy(range, origin: self.id, language: language)
        fragment.describeLabels(from: self)
        return fragment
    }

    public mutating func cut(_ range: Range<Int>, in id: SectionID, ids: inout IdentityMaker) throws -> Fragment {
        guard let before = sections[id] else { throw EditError.noSuchSection }
        var taken = Fragment.nothing
        let origin = self.id
        let context = EditContext(language: language)
        let passages = passages(in: range, of: before, cutAs: before.copy(range))
        try edit(id) { section in
            let result = section.cut(range, origin: origin, in: context, ids: &ids)
            taken = result.fragment
            return result.map
        }
        taken.describeLabels(from: self)
        taken.passages = passages
        return taken
    }

    /// Pastes a fragment. What was cut comes back as itself. What was copied, or came from another
    /// project, gets new identities.
    public mutating func paste(
        _ fragment: Fragment, replacing range: Range<Int>, in id: SectionID, ids: inout IdentityMaker
    ) throws {
        guard sections[id] != nil else { throw EditError.noSuchSection }
        let fragment = fragment.origin == self.id ? fragment : takeLabels(of: fragment, ids: &ids)
        let context = EditContext(
            elsewhere: fragment.bringsIdentities ? Set(collectIdentities(excluding: id)) : [],
            trusted: fragment.origin == self.id,
            language: language
        )
        var map: EditMap?
        try edit(id) { section in
            map = section.replace(range, with: fragment, in: context, ids: &ids)
            return map
        }
        if let map, fragment.origin == self.id { bringBack(fragment.passages, pastedWith: map) }
        try beginScenes(in: id, ids: &ids)
    }

    /// Replaces a section's content with what was read back from a view.
    public mutating func setSection(_ section: ProjectSection) throws {
        guard sections[section.id] != nil else { throw EditError.noSuchSection }
        sections[section.id] = section
    }

    public struct TextReplacement: Hashable, Sendable {
        public var section: SectionID
        public var range: Range<Int>
        public var text: String

        public init(section: SectionID, range: Range<Int>, text: String) {
            self.section = section
            self.range = range
            self.text = text
        }
    }

    /// Replaces many separate passages as one change, such as find and replace. Ranges must not overlap.
    public mutating func replaceAll(_ replacements: [TextReplacement], ids: inout IdentityMaker) throws {
        var copy = self
        for replacement in replacements.sorted(by: { $0.range.lowerBound > $1.range.lowerBound }) {
            try copy.type(replacement.text, replacing: replacement.range, in: replacement.section, ids: &ids)
        }
        self = copy
    }
}

// MARK: - Scenes across sections

extension Project {
    /// Where a scene is now. A scene that was joined into another leads to the one that kept its record.
    public enum SceneHome: Hashable, Sendable {
        case scene(SceneID, in: SectionID)
        case opening(of: SectionID)
    }

    public func home(of id: SceneID) -> SceneHome? {
        for section in sections.values {
            if section.header.absorbedScenes.contains(where: { $0.id == id }) { return .opening(of: section.id) }
            for scene in section.scenes where scene.header.allRecords.contains(where: { $0.id == id }) {
                return .scene(scene.id, in: section.id)
            }
        }
        return nil
    }

    /// Where a section is now, if it is still here or was joined into another.
    public func home(of id: SectionID) -> SectionID? {
        if sections[id] != nil { return id }
        return sections.values.first { $0.header.absorbedSections.contains { $0.id == id } }?.id
    }

    func sectionHolding(_ id: SceneID) -> SectionID? {
        sections.values.first { $0.scenes.contains { $0.id == id } }?.id
    }

    /// Moves a scene, with everything it is, to a position counted without the scene itself.
    public mutating func moveScene(
        _ id: SceneID, to target: SectionID, at index: Int, ids: inout IdentityMaker
    ) throws {
        guard let source = sectionHolding(id) else { throw EditError.noSuchScene }
        guard sections[target] != nil else { throw EditError.noSuchSection }
        guard let scene = sections[source]?.removeScene(id, ids: &ids) else { throw EditError.noSuchScene }
        let from = language(of: source), to = language(of: target)
        sections[target]?.insertScene(from == to ? scene : scene.speaking(from), at: index)
    }

    /// Changes a scene's title or note.
    public mutating func updateScene(_ id: SceneID, _ change: (inout SceneRecord) -> Void) throws {
        guard let home = sectionHolding(id) else { throw EditError.noSuchScene }
        sections[home]?.updateScene(id, change)
    }

    /// Puts a scene break at a position and returns the scene that is new.
    @discardableResult
    public mutating func splitScene(
        at position: Int, in id: SectionID, ids: inout IdentityMaker
    ) throws -> SceneID {
        var new: SceneID?
        try edit(id) { section in
            let split = section.splitScene(at: position, ids: &ids)
            new = split.new
            return split.map
        }
        guard let new else { throw EditError.noSuchScene }
        return new
    }

    /// Removes the break above a scene.
    public mutating func joinSceneToPrevious(_ id: SceneID) throws {
        guard let home = sectionHolding(id) else { throw EditError.noSuchScene }
        try edit(home) { section in
            try section.joinSceneToPrevious(id)
            return nil
        }
    }

    @discardableResult
    public mutating func duplicateScene(_ id: SceneID, ids: inout IdentityMaker) throws -> SceneID {
        guard let home = sectionHolding(id), let index = sections[home]?.scenes.firstIndex(where: { $0.id == id }),
              let scene = sections[home]?.scenes[index]
        else { throw EditError.noSuchScene }
        var claims = IdentityClaims(used: [], trusted: false)
        let copy = scene.claimed(&claims, &ids)
        sections[home]?.insertScene(copy, at: index + 1)
        return copy.id
    }

    /// Deletes a scene because the author asked to delete that scene.
    @discardableResult
    public mutating func deleteScene(_ id: SceneID, ids: inout IdentityMaker) throws -> ProjectScene {
        guard let home = sectionHolding(id), let scene = sections[home]?.removeScene(id, ids: &ids) else {
            throw EditError.noSuchScene
        }
        return scene
    }
}

// MARK: - Sections

extension Project {
    @discardableResult
    public mutating func addSection(
        role: SectionRole, title: ExactString = "", in zone: OutlineZone = .body, inside parent: SectionID? = nil,
        at index: Int? = nil, ids: inout IdentityMaker
    ) throws -> SectionID {
        if let parent, outline.node(parent) == nil { throw EditError.noSuchSection }
        let rules = ProjectForm.named(form)
        var header = SectionHeader(id: ids.make(), role: role, title: title)
        let holdsOthers = role == .part
        if zone == .body, !holdsOthers, rules.memory == .perPiece {
            let world = World(id: ids.make(), name: title)
            worlds.append(world)
            header.world = world.id
        }
        let begins = rules.isScript && zone == .body && role != .part ? rules.usualElement.kind : .paragraph
        let blank = [TextBlock(id: ids.make(), kind: begins)]
        let hasScene = zone == .body && !holdsOthers && rules.usesScenes
        let section = ProjectSection(
            header: header,
            opening: hasScene ? [] : blank,
            scenes: hasScene ? [ProjectScene(id: ids.make(), blocks: blank)] : []
        )
        try place(OutlineNode(section.id), in: zone, inside: parent, at: index)
        sections[section.id] = section
        return section.id
    }

    private mutating func place(
        _ node: OutlineNode, in zone: OutlineZone, inside parent: SectionID?, at index: Int?
    ) throws {
        guard let parent else {
            var nodes = outline[zone]
            nodes.insert(node, at: min(max(index ?? nodes.count, 0), nodes.count))
            outline[zone] = nodes
            return
        }
        let found = outline.changeSiblings(of: parent) { nodes, parentIndex in
            let count = nodes[parentIndex].children.count
            nodes[parentIndex].children.insert(node, at: min(max(index ?? count, 0), count))
        }
        if !found { throw EditError.noSuchSection }
    }

    /// Changes a section's title, role, note, language or world. Its identity cannot change.
    public mutating func updateSection(_ id: SectionID, _ change: (inout SectionHeader) -> Void) throws {
        guard var section = sections[id] else { throw EditError.noSuchSection }
        let oldWorld = section.header.world
        change(&section.header)
        section.header.id = id
        if let world = section.header.world, !worlds.contains(where: { $0.id == world }) {
            section.header.world = oldWorld
        }
        sections[id] = section
    }

    /// Moves a section, with everything inside it.
    public mutating func moveSection(
        _ id: SectionID, to zone: OutlineZone, inside parent: SectionID? = nil, at index: Int? = nil
    ) throws {
        guard let node = outline.node(id) else { throw EditError.noSuchSection }
        if let parent, node.all.contains(parent) { throw EditError.wouldContainItself }
        if let parent, outline.node(parent) == nil { throw EditError.noSuchSection }
        // Its world follows it even if it was inherited from the old parent.
        let world = self.world(of: id)
        _ = outline.changeSiblings(of: id) { nodes, index in nodes.remove(at: index) }
        try place(node, in: zone, inside: parent, at: index)
        if self.world(of: id) != world { sections[id]?.header.world = world }
    }

    /// Deletes one section because the author asked to. Sections inside it move up into its place.
    @discardableResult
    public mutating func deleteSection(_ id: SectionID) throws -> ProjectSection {
        guard let section = sections[id], let node = outline.node(id) else { throw EditError.noSuchSection }
        let inherited = node.children.map { ($0.section, world(of: $0.section)) }
        _ = outline.changeSiblings(of: id) { nodes, index in
            nodes.replaceSubrange(index...index, with: node.children)
        }
        sections[id] = nil
        for (child, world) in inherited where self.world(of: child) != world { sections[child]?.header.world = world }
        return section
    }

    @discardableResult
    public mutating func duplicateSection(_ id: SectionID, ids: inout IdentityMaker) throws -> SectionID {
        guard let section = sections[id] else { throw EditError.noSuchSection }
        var claims = IdentityClaims(used: [], trusted: false)
        let copy = section.claimed(&claims, &ids)
        _ = outline.changeSiblings(of: id) { nodes, index in nodes.insert(OutlineNode(copy.id), at: index + 1) }
        sections[copy.id] = copy
        return copy.id
    }

    /// Splits a section in two. Whole scenes keep their identities; a scene cut in the middle is split
    /// by the usual rule. The section's own title and note stay with the first part.
    @discardableResult
    public mutating func splitSection(
        _ id: SectionID, at position: Int, ids: inout IdentityMaker
    ) throws -> SectionID {
        guard var section = sections[id] else { throw EditError.noSuchSection }
        let place = section.location(at: position)
        let newOpening: [TextBlock], newScenes: [ProjectScene]
        if let index = section.opening.firstIndex(where: { $0.id == place.block }) {
            // Splitting the opening makes no scene of it: the rest opens the new section.
            let old = section.opening
            var cut = index
            if place.offset == old[index].length, index + 1 < old.count || !section.scenes.isEmpty {
                cut = index + 1
            } else if place.offset > 0 || index == 0 {
                follow(section.replace(position..<position, with: .paragraphBreak, ids: &ids))
                cut = index + 1
            }
            newOpening = Array(section.opening[cut...])
            newScenes = section.scenes
            section.setContent(opening: Array(section.opening[..<cut]), scenes: [])
        } else {
            var cut = section.scenes.firstIndex { $0.blocks[0].id == place.block && place.offset == 0 }
            if cut == nil {
                let split = section.splitScene(at: position, ids: &ids)
                if let map = split.map { follow(map) }
                cut = section.scenes.firstIndex { $0.id == split.afterBreak }
            }
            let first = cut ?? section.scenes.count
            newOpening = []
            newScenes = Array(section.scenes[first...])
            let isEmptied = first == 0 && section.opening.isEmpty
            section.setContent(
                opening: isEmptied ? [TextBlock(id: ids.make())] : section.opening,
                scenes: Array(section.scenes[..<first])
            )
        }
        var header = SectionHeader(id: ids.make(), role: section.header.role)
        header.language = section.header.language
        header.world = section.header.world
        let new = ProjectSection(header: header, opening: newOpening, scenes: newScenes)
        sections[id] = section
        sections[new.id] = new
        _ = outline.changeSiblings(of: id) { nodes, index in nodes.insert(OutlineNode(new.id), at: index + 1) }
        return new.id
    }

    /// Joins a section to the one before it at the same level. Scenes move over as they are, and the
    /// joined section's title and note stay readable on the one that remains.
    public mutating func joinSectionToPrevious(_ id: SectionID, ids: inout IdentityMaker) throws {
        guard let joined = sections[id] else { throw EditError.noSuchSection }
        var previous: SectionID?
        _ = outline.changeSiblings(of: id) { nodes, index in
            previous = index > 0 ? nodes[index - 1].section : nil
        }
        guard let previous, var target = sections[previous] else { throw EditError.nothingBefore }
        guard world(of: previous) == world(of: id) else { throw EditError.differentWorlds }

        let from = language(of: id), to = language(of: previous)
        var opening = joined.opening, scenes = joined.scenes
        if from != to {
            opening = opening.map { $0.speaking(from) }
            scenes = scenes.map { $0.speaking(from) }
        }
        if target.scenes.isEmpty {
            target.setContent(opening: target.opening + opening, scenes: scenes)
        } else {
            // Text before the joined section's first scene stays apart, so no break disappears.
            // A lone empty paragraph is only a placeholder.
            let isBlank = opening.allSatisfy { $0.length == 0 } && opening.count <= 1
            let bridge = isBlank ? [] : [ProjectScene(id: ids.make(), blocks: opening)]
            target.setContent(opening: target.opening, scenes: target.scenes + bridge + scenes)
        }
        let record = SectionRecord(
            id: joined.id, title: joined.header.title, note: joined.header.note, labels: joined.header.labels,
            wordTarget: joined.header.wordTarget, extras: joined.header.extras
        )
        target.header.absorbedScenes += joined.header.absorbedScenes
        target.header.absorbedSections += [record] + joined.header.absorbedSections
        _ = outline.changeSiblings(of: id) { nodes, index in
            nodes[index - 1].children += nodes[index].children
            nodes.remove(at: index)
        }
        sections[id] = nil
        sections[previous] = target
    }
}
