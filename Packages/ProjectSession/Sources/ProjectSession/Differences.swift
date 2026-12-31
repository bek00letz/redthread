import ProjectModel

/// What is different between two states of a project, section by section. It says "nothing" only if going back to the
/// older one would change nothing. What the author has said since and would stay said is no difference.
public struct ProjectDifference: Hashable, Sendable {
    public struct Section: Hashable, Sendable, Identifiable {
        public enum Change: Hashable, Sendable {
            /// Only in the newer state.
            case added
            /// Only in the older state.
            case removed
            /// In another place, or in another order among its neighbours.
            case moved
            case renamed
            /// Words, their look, or scene breaks.
            case text
            /// The author's note, or the title or note of a scene.
            case notes
            /// The mark in front of it, or of one of its scenes.
            case label
            case target
            /// Something else about it, such as its language.
            case details
            /// One of the two could not be read, so nothing can be said about its text.
            case unreadable
        }

        /// How it was called: "Chapter 3", and its title if it had one.
        public struct Label: Hashable, Sendable {
            public let name: String
            public let title: String
            /// Both in one line, with nothing said twice.
            public let full: String
        }

        public let id: SectionID
        public let before: Label?
        public let after: Label?
        public let changes: Set<Change>
    }

    /// Things that belong to the whole project.
    public enum Detail: Hashable, Sendable { case title, author, language, form, labels, targets, pages, story, other }

    /// Only the ones that differ, in reading order. One that is gone stands where it was.
    public let sections: [Section]
    public let project: Set<Detail>

    public var isEmpty: Bool { sections.isEmpty && project.isEmpty }

    public init(from old: Project, to new: Project) {
        var details: Set<Detail> = []
        if old.title != new.title { details.insert(.title) }
        if old.author != new.author { details.insert(.author) }
        if old.language != new.language { details.insert(.language) }
        if old.form != new.form { details.insert(.form) }
        if old.labels != new.labels { details.insert(.labels) }
        if old.wordTarget != new.wordTarget || old.dayTarget != new.dayTarget { details.insert(.targets) }
        if old.pages != new.pages { details.insert(.pages) }
        var back = new
        back.goBack(to: old)
        if old.items != new.items || old.kinds != new.kinds || old.kindAssignments != new.kindAssignments
            || back.decisions != new.decisions || old.findingRules != new.findingRules || old.worlds != new.worlds {
            details.insert(.story)
        }

        let names = (old: SectionNames.all(in: old), new: SectionNames.all(in: new))
        func label(_ id: SectionID, _ project: Project, _ names: [SectionID: String]) -> Section.Label {
            let name = names[id] ?? ""
            return Section.Label(
                name: name, title: SectionNames.line(project.sections[id]?.title.string ?? ""),
                full: SectionNames.full(name, id, in: project)
            )
        }
        let moved = Self.moved(from: old.outline, to: new.outline)
        let before = old.outline.all, after = new.outline.all
        let wasThere = Set(before), isThere = Set(after)
        sections = Self.merged(before, after).compactMap { id in
            var changes: Set<Section.Change> = []
            if !wasThere.contains(id) {
                changes = [.added]
            } else if !isThere.contains(id) {
                changes = [.removed]
            } else {
                if moved.contains(id) { changes.insert(.moved) }
                switch (old.sections[id], new.sections[id]) {
                case (let old?, let new?): changes.formUnion(Self.changes(from: old, to: new))
                case (nil, nil): break
                default: changes.insert(.unreadable)
                }
            }
            if changes.isEmpty { return nil }
            return Section(
                id: id, before: wasThere.contains(id) ? label(id, old, names.old) : nil,
                after: isThere.contains(id) ? label(id, new, names.new) : nil, changes: changes
            )
        }
        // Such as data only a newer version of the app understands. It must not pass for "nothing changed".
        if details.isEmpty, sections.isEmpty, back != new { details.insert(.other) }
        project = details
    }

    private static func changes(from old: ProjectSection, to new: ProjectSection) -> Set<Section.Change> {
        if old == new { return [] }
        var changes: Set<Section.Change> = []
        if old.title != new.title { changes.insert(.renamed) }
        if !TextDifference(from: old, to: new).isEmpty { changes.insert(.text) }
        // A scene that was added or taken away is a change to the text. Only the ones in both can have another label
        // or target.
        let shared = Set(old.scenes.map(\.id)).intersection(new.scenes.map(\.id))
        func scenes<Value>(_ section: ProjectSection, _ value: (SceneRecord) -> Value) -> [SceneID: Value] {
            Dictionary(section.scenes.filter { shared.contains($0.id) }.map { ($0.id, value($0.header.record)) }) { first, _ in first }
        }
        func notes(_ section: ProjectSection) -> [ExactString] {
            [section.headNote] + section.scenes.flatMap { [$0.title, $0.headNote] }
        }
        if notes(old) != notes(new) { changes.insert(.notes) }
        if old.header.labels != new.header.labels || scenes(old, \.labels) != scenes(new, \.labels) { changes.insert(.label) }
        if old.header.wordTarget != new.header.wordTarget || scenes(old, \.wordTarget) != scenes(new, \.wordTarget) { changes.insert(.target) }
        return changes.isEmpty ? [.details] : changes
    }

    /// The fewest sections that have to move to get from one order to the other.
    private static func moved(from old: Outline, to new: Outline) -> Set<SectionID> {
        struct Home: Hashable { var zone: OutlineZone, parent: SectionID? }
        func homes(_ outline: Outline) -> (of: [SectionID: Home], lists: [Home: [SectionID]]) {
            var found: [SectionID: Home] = [:], lists: [Home: [SectionID]] = [:]
            func visit(_ nodes: [OutlineNode], _ home: Home) {
                for node in nodes {
                    found[node.section] = home
                    lists[home, default: []].append(node.section)
                    visit(node.children, Home(zone: home.zone, parent: node.section))
                }
            }
            for zone in OutlineZone.allCases { visit(outline[zone], Home(zone: zone, parent: nil)) }
            return (found, lists)
        }
        let old = homes(old), new = homes(new)
        var moved = Set(new.of.filter { id, home in old.of[id].map { $0 != home } ?? false }.keys)
        for (home, list) in new.lists {
            let after = list.filter { old.of[$0] == home }
            let before = (old.lists[home] ?? []).filter { new.of[$0] == home }
            for case .insert(_, let id, _) in after.difference(from: before) { moved.insert(id) }
        }
        return moved
    }

    /// The newer order, with everything that is gone after whatever it used to follow.
    static func merged(_ before: [SectionID], _ after: [SectionID]) -> [SectionID] {
        let isThere = Set(after)
        var gone: [SectionID?: [SectionID]] = [:], last: SectionID?
        for id in before {
            if isThere.contains(id) { last = id } else { gone[last, default: []].append(id) }
        }
        return (gone[nil] ?? []) + after.flatMap { [$0] + (gone[$0] ?? []) }
    }
}

/// What is different within one section, passage by passage, in reading order.
/// Leaving out what was added gives the older text, leaving out what was removed the newer one.
public struct TextDifference: Hashable, Sendable {
    public enum Passage: Hashable, Sendable {
        case sceneBreak(SceneID)
        case paragraph(TextBlock)
    }

    public enum Piece: Hashable, Sendable {
        case same(Passage)
        case added(Passage)
        case removed(Passage)
        /// The same paragraph with other words, or another look.
        case changed(from: Passage, to: Passage)

        var isSame: Bool { if case .same = self { true } else { false } }
    }

    public let pieces: [Piece]

    /// The two read the same.
    public var isEmpty: Bool { pieces.allSatisfy(\.isSame) }

    /// - Parameters: nil for a section that did not exist.
    public init(from old: ProjectSection?, to new: ProjectSection?) {
        let before = Self.passages(old), after = Self.passages(new)
        // Partners are found by identity first. Text that was pasted or restored has a new one but reads the same.
        var partner = [Int?](repeating: nil, count: before.count), isTaken = [Bool](repeating: false, count: after.count)
        let places = Dictionary(after.enumerated().map { ($1.key, $0) }, uniquingKeysWith: { first, _ in first })
        for (index, passage) in before.enumerated() {
            if let place = places[passage.key] {
                partner[index] = place
                isTaken[place] = true
            }
        }
        var free: [Passage.Content: [Int]] = [:]
        for (place, passage) in after.enumerated().reversed() where !isTaken[place] { free[passage.content, default: []].append(place) }
        if !free.isEmpty {
            for (index, passage) in before.enumerated() where partner[index] == nil {
                partner[index] = free[passage.content]?.popLast()
            }
        }

        // Numbers that are the same for partners, so the order can be compared.
        let left = partner.enumerated().map { $1 ?? -1 - $0 }, right = Array(after.indices)
        var isRemoved = Set<Int>(), isAdded = Set<Int>()
        for change in right.difference(from: left) {
            switch change {
            case .remove(let index, _, _): isRemoved.insert(index)
            case .insert(let index, _, _): isAdded.insert(index)
            }
        }
        var pieces: [Piece] = [], index = 0, place = 0
        while index < before.count || place < after.count {
            if index < before.count, isRemoved.contains(index) {
                pieces.append(.removed(before[index]))
                index += 1
            } else if place < after.count, isAdded.contains(place) {
                pieces.append(.added(after[place]))
                place += 1
            } else {
                let from = before[index], to = after[place]
                pieces.append(from == to || from.content == to.content ? .same(to) : .changed(from: from, to: to))
                index += 1
                place += 1
            }
        }
        self.pieces = pieces
    }

    private static func passages(_ section: ProjectSection?) -> [Passage] {
        guard let section else { return [] }
        return section.opening.map { .paragraph($0) }
            + section.scenes.flatMap { [.sceneBreak($0.id)] + $0.blocks.map { .paragraph($0) } }
    }
}

extension TextDifference.Passage {
    fileprivate enum Key: Hashable { case scene(SceneID), block(BlockID) }
    fileprivate enum Content: Hashable { case sceneBreak, paragraph(JSON) }

    fileprivate var key: Key {
        switch self {
        case .sceneBreak(let id): .scene(id)
        case .paragraph(let block): .block(block.id)
        }
    }

    /// Everything about it except identities.
    fileprivate var content: Content {
        func withoutIdentities(_ json: JSON) -> JSON {
            switch json {
            case .array(let values): return .array(values.map(withoutIdentities))
            case .object(let object):
                var result = JSONObject()
                for member in object.members where member.key != "id" { result[member.key] = withoutIdentities(member.value) }
                return .object(result)
            default: return json
            }
        }
        switch self {
        case .sceneBreak: return .sceneBreak
        case .paragraph(let block): return .paragraph(withoutIdentities(block.json))
        }
    }
}
