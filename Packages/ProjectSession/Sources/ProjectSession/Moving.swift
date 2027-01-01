import Foundation
import ProjectModel

/// Where sections and scenes can go. Positions are counted without what is being moved.
public enum Slot: Hashable, Sendable {
    /// Among the sections of a zone, or of a part. A scene gets here only under Not placed, where it stands alone.
    case section(in: OutlineZone, inside: SectionID?, at: Int)
    case scene(in: SectionID, at: Int)
}

/// Everything about moving rows of the sidebar: what may go where, and which line of the list that is.
///
/// Several go as one block. They stay in their order, and can go where every one of them can.
///
/// Dragging, the keyboard, VoiceOver and their tests all ask this, so there is one answer.
public struct Moves {
    public let project: Project
    public let contents: Contents
    /// What is moved, in the order of the list. None of them is inside another.
    public let ids: [ContentsItem.ID]
    /// Every place they can go, in reading order.
    public let slots: [Slot]
    /// Where the first of them is now.
    public let current: Slot
    /// Nothing stands between them, so `current` is where all of them are.
    public let areTogether: Bool

    /// Every place there is, in reading order, whether they can go there or not.
    private let places: [Slot]
    /// Where the last of them is now.
    private let last: Slot
    private let sections: Set<SectionID>
    private let scenes: Set<SceneID>

    /// The row, or the first of several.
    public var id: ContentsItem.ID { ids[0] }

    /// Nil for something that can't be moved, such as a heading.
    public init?(_ id: ContentsItem.ID, in project: Project, _ contents: Contents) { self.init([id], in: project, contents) }

    /// - Parameter ids: in the order of the list, and none inside another, as `Rows` has them. Nil if one of them can't be moved.
    init?(_ ids: [ContentsItem.ID], in project: Project, _ contents: Contents) {
        (self.project, self.contents, self.ids) = (project, contents, ids)
        var sections: Set<SectionID> = [], scenes: Set<SceneID> = []
        for id in ids {
            switch id {
            case .zone: return nil
            case .section(let id): sections.insert(id)
            case .scene(let id, _): scenes.insert(id)
            }
        }
        (self.sections, self.scenes) = (sections, scenes)
        func isStaying(_ node: OutlineNode) -> Bool { !sections.contains(node.section) }
        func isStaying(_ scene: ProjectScene) -> Bool { !scenes.contains(scene.id) }

        var now: [Slot] = []
        for id in ids {
            guard let own = id.section, let section = project.sections[own], let zone = project.outline.zone(of: own) else { return nil }
            if case .scene(let scene, _) = id {
                guard let index = section.scenes.firstIndex(where: { $0.id == scene }) else { return nil }
                now.append(.scene(in: own, at: section.scenes[..<index].count(where: isStaying)))
            } else {
                let parent = project.outline.parent(of: own), siblings = project.outline.siblings(in: zone, inside: parent)
                guard let index = siblings.firstIndex(where: { $0.section == own }) else { return nil }
                now.append(.section(in: zone, inside: parent, at: siblings[..<index].count(where: isStaying)))
            }
        }
        guard let first = now.first, let last = now.last else { return nil }
        (current, self.last) = (first, last)
        areTogether = now.allSatisfy { $0 == first }

        let roles = sections.compactMap { project.sections[$0]?.header.role }
        // A scene that stands alone under Not placed can go into a chapter again.
        let allActAsScenes = sections.allSatisfy { project.sections[$0]?.looseScene != nil }
        func takesSections(_ zone: OutlineZone, _ parent: SectionID?) -> Bool {
            if !scenes.isEmpty, zone != .unplaced || parent != nil { return false }
            if roles.contains(.part), parent != nil || zone != .body && zone != .unplaced { return false }
            return parent.map { project.sections[$0]?.header.role == .part } ?? true
        }
        var places: [Slot] = [], slots: [Slot] = []
        func add(_ slot: Slot, _ isOpen: Bool) {
            places.append(slot)
            if isOpen { slots.append(slot) }
        }
        func visit(_ nodes: [OutlineNode], _ zone: OutlineZone, _ parent: SectionID?) {
            let others = nodes.filter(isStaying), takes = takesSections(zone, parent)
            for index in 0...others.count {
                add(.section(in: zone, inside: parent, at: index), takes)
                guard index < others.count else { break }
                let node = others[index]
                if let target = project.sections[node.section] {
                    let takes = allActAsScenes && Self.takesScenes(target, in: zone)
                    for index in 0...target.scenes.count(where: isStaying) { add(.scene(in: target.id, at: index), takes) }
                }
                visit(node.children, zone, node.section)
            }
        }
        for zone in OutlineZone.allCases { visit(project.outline[zone], zone, nil) }
        (self.places, self.slots) = (places, slots)
    }

    /// Scenes belong in what the story is told in, not in a dedication. Where the author already has some, more fit.
    private static func takesScenes(_ section: ProjectSection, in zone: OutlineZone) -> Bool {
        if section.header.role == .part || section.looseScene != nil { return false }
        return zone == .body || zone == .unplaced || !section.scenes.isEmpty
    }

    // MARK: One step with the keyboard

    /// The next place up or down. Nil at the ends. Front and back matter count only while something is in them. Not placed
    /// always does, as it does for a drag: past the end of the book, a row leaves it, and one step up brings it back.
    ///
    /// Several go up from where the first is, and down from where the last is, and are together from then on.
    public func step(_ change: Int) -> Slot? {
        let movesScene = self.movesScene, offered = Set(slots)
        func isStep(_ slot: Slot) -> Bool {
            guard offered.contains(slot) else { return false }
            guard case .section(let zone, _, _) = slot else { return true }
            if zone == .front || zone == .back, project.outline[zone].isEmpty { return false }
            return !movesScene || zone == .unplaced
        }
        guard let here = places.firstIndex(of: change < 0 ? current : last) else { return nil }
        let next = change < 0 ? places[..<here].last(where: isStep) : places[(here + 1)...].first(where: isStep)
        // At the end of the list those that are apart can still come together.
        return next ?? (!areTogether && isStep(places[here]) ? places[here] : nil)
    }

    /// The end of Not placed, as long as one of them is still in the book.
    public var aside: Slot? {
        if ids.allSatisfy({ $0.section.flatMap(project.outline.zone) == .unplaced }) { return nil }
        return .section(in: .unplaced, inside: nil, at: project.outline[.unplaced].count { !sections.contains($0.section) })
    }

    /// Whether they can go somewhere inside a row, which is a reason to open one that is closed.
    public func fits(inside row: ContentsItem.ID) -> Bool {
        func inside(_ item: ContentsItem) -> Set<ContentsItem.ID> {
            item.children.reduce(into: [item.id]) { $0.formUnion(inside($1)) }
        }
        guard !ids.contains(row), let rows = contents.item(row).map(inside) else { return false }
        return slots.contains { rows.contains(line(of: $0).row) }
    }

    /// What is on its way, whichever section holds it.
    var moved: [ProjectSession.Run.Moved] {
        ids.compactMap { id in
            if case .scene(let scene, _) = id { return .scene(scene) }
            guard let section = id.section else { return nil }
            return project.sections[section]?.looseScene.map { .scene($0.id) } ?? .section(section)
        }
    }

    /// What Undo calls them.
    var name: String { Rows.name(ids.compactMap(contents.item), in: project) }

    // MARK: Lines of the list

    /// The place a drop means.
    /// - Parameters:
    ///   - row: the row the pointer is on, or whose children it is between.
    ///   - index: the child it is above, counted with the moved rows themselves. Nil on the row.
    /// - Returns: nil where they can't go, and where they already are.
    public func slot(on row: ContentsItem.ID, at index: Int?) -> Slot? {
        guard let slot = proposal(on: row, at: index), !isWhereTheyAre(slot), slots.contains(slot) else { return nil }
        return slot
    }

    /// Going there would change nothing.
    public func isWhereTheyAre(_ slot: Slot) -> Bool { areTogether && slot == current }

    /// Also true of a scene that stands alone under Not placed.
    private var movesScene: Bool { slots.contains { if case .scene = $0 { true } else { false } } }

    private func proposal(on row: ContentsItem.ID, at index: Int?) -> Slot? {
        let outline = project.outline
        switch row {
        case .zone(let zone):
            let nodes = outline[zone], index = min(index ?? nodes.count, nodes.count)
            if movesScene, !slots.contains(.section(in: zone, inside: nil, at: 0)) {
                // Between two chapters is the end of the one above.
                return end(of: nodes[..<index].flatMap { [$0.section] + $0.children.map(\.section) })
            }
            return section(in: zone, inside: nil, above: index)
        case .section(let target):
            let scenes = sceneRows(target), isPart = project.sections[target]?.header.role == .part
            let children = outline.node(target)?.children ?? []
            if movesScene, isPart, !slots.contains(.section(in: outline.zone(of: target) ?? .body, inside: target, at: 0)), let index {
                return end(of: children.prefix(max(0, index - scenes)).map(\.section))
            }
            if movesScene, !isPart, slots.contains(.scene(in: target, at: 0)) {
                let count = project.sections[target]?.scenes.count ?? 0
                return scene(in: target, above: scenes == 0 ? count : min(index ?? count, count))
            }
            if isPart, slots.contains(.section(in: outline.zone(of: target) ?? .body, inside: target, at: 0)) {
                return section(
                    in: outline.zone(of: target) ?? .body, inside: target,
                    above: min(max(0, (index ?? .max) - (index == nil ? 0 : scenes)), children.count)
                )
            }
            return after(target)
        case .scene(let scene, let target):
            guard movesScene, let index = project.sections[target]?.scenes.firstIndex(where: { $0.id == scene })
            else { return after(target) }
            return self.scene(in: target, above: index + 1)
        }
    }

    private func sceneRows(_ section: SectionID) -> Int {
        contents.item(.section(section))?.children.count { if case .scene = $0.id { true } else { false } } ?? 0
    }

    /// The end of the last of these that takes scenes.
    private func end(of sections: [SectionID]) -> Slot? {
        sections.last { slots.contains(.scene(in: $0, at: 0)) }
            .map { scene(in: $0, above: project.sections[$0]?.scenes.count ?? 0) }
    }

    /// Below a section, at the nearest level where the moved one can stand.
    private func after(_ target: SectionID) -> Slot? {
        let outline = project.outline
        guard let zone = outline.zone(of: target) else { return nil }
        let parent = outline.parent(of: target)
        guard let index = outline.siblings(in: zone, inside: parent).firstIndex(where: { $0.section == target }) else { return nil }
        let slot = section(in: zone, inside: parent, above: index + 1)
        return slots.contains(slot) ? slot : parent.flatMap(after)
    }

    /// Which rows of a group are on their way.
    private func areMoving(in zone: OutlineZone, inside parent: SectionID?) -> [Bool] {
        project.outline.siblings(in: zone, inside: parent).map { sections.contains($0.section) }
    }
    private func areMoving(in section: SectionID) -> [Bool] { project.sections[section]?.scenes.map { scenes.contains($0.id) } ?? [] }

    private func section(in zone: OutlineZone, inside parent: SectionID?, above line: Int) -> Slot {
        .section(in: zone, inside: parent, at: areMoving(in: zone, inside: parent).position(above: line))
    }

    private func scene(in section: SectionID, above line: Int) -> Slot {
        .scene(in: section, at: areMoving(in: section).position(above: line))
    }

    /// The line of the list where a place is, to draw it there. The index is nil if the row itself stands for it,
    /// because its scenes are not listed.
    public func line(of slot: Slot) -> (row: ContentsItem.ID, index: Int?) {
        switch slot {
        case .section(let zone, let parent, let index):
            let line = areMoving(in: zone, inside: parent).line(at: index)
            guard let parent else { return (.zone(zone), line) }
            return (.section(parent), line + sceneRows(parent))
        case .scene(let section, let index):
            return (.section(section), sceneRows(section) == 0 ? nil : areMoving(in: section).line(at: index))
        }
    }

    /// A place in words, such as "Moved below “The crossing”".
    public func landing(at slot: Slot) -> String {
        let line = line(of: slot), group = contents.item(line.row)
        let above = (group?.children ?? []).prefix(line.index ?? 0).last { !ids.contains($0.id) }
        if let above { return "Moved below \(above.shortName)" }
        let name = group.map(\.shortName) ?? SectionNames.name(of: .unplaced)
        return line.index == nil ? "Moved into \(name)" : "Moved to the top of \(name)"
    }
}

/// A group of rows, each either on its way or not.
private extension [Bool] {
    /// The position above a line of the list, counted without what is on its way.
    func position(above line: Int) -> Int { Swift.max(0, line - prefix(line).count { $0 }) }

    /// The first line of the list at a position that is counted without what is on its way.
    func line(at position: Int) -> Int {
        var left = position, line = 0
        while left > 0, line < count {
            if !self[line] { left -= 1 }
            line += 1
        }
        return line + left
    }
}

private extension Outline {
    /// The sections of a zone, or of a part in it.
    func siblings(in zone: OutlineZone, inside parent: SectionID?) -> [OutlineNode] {
        parent.flatMap { node($0)?.children } ?? self[zone]
    }
}

extension Contents {
    public func item(_ id: ContentsItem.ID) -> ContentsItem? {
        func search(_ items: [ContentsItem]) -> ContentsItem? {
            for item in items {
                if item.id == id { return item }
                if let found = search(item.children) { return found }
            }
            return nil
        }
        return search(zones)
    }
}

extension ProjectSession {
    /// Moves sections and scenes with all their text, as one undo. They stay in their order.
    /// - Parameters:
    ///   - isStep: one step up or down. Steps of the same rows, one right after the other, are one undo together.
    ///   - place: where the author is. The result is where those words are now.
    @discardableResult
    public func move(_ moves: Moves, to slot: Slot, isStep: Bool = false, at place: Place? = nil) throws -> Place? {
        guard moves.project == project, moves.slots.contains(slot) else { throw EditError.wouldContainItself }
        if moves.isWhereTheyAre(slot) { return place }
        let run = isStep ? Run(.moving(moves.moved), in: nil, from: 0, to: 0) : nil
        return try change("Move \(moves.name)", run: run, at: place) { project, ids in
            let before = project
            // Each goes right above what stands below the place, so the next one comes after it.
            switch slot {
            case .section(let zone, let parent, let index):
                let others = project.outline.siblings(in: zone, inside: parent).map(\.section).filter { !moves.ids.contains(.section($0)) }
                let next = others.indices.contains(index) ? others[index] : nil
                for row in moves.ids {
                    let siblings = project.outline.siblings(in: zone, inside: parent).map(\.section).filter { .section($0) != row }
                    let index = next.flatMap(siblings.firstIndex) ?? siblings.count
                    switch row {
                    case .zone: break
                    case .section(let id):
                        try project.moveSection(id, to: zone, inside: parent, at: index)
                        // What had no home becomes part of the book.
                        if zone == .body, project.sections[id]?.header.role == .loose {
                            let role = ProjectForm.named(project.form).usualSection.role
                            try project.updateSection(id) { $0.role = role }
                        }
                    case .scene(let id, _): try project.setAside(id, in: zone, inside: parent, at: index, ids: &ids)
                    }
                }
            case .scene(let target, let index):
                func scenes() -> [SceneID] { project.sections[target]?.scenes.map(\.id) ?? [] }
                let others = scenes().filter { !moves.ids.contains(.scene($0, in: target)) }
                let next = others.indices.contains(index) ? others[index] : nil
                for row in moves.ids {
                    let siblings = scenes().filter { .scene($0, in: target) != row }
                    let index = next.flatMap(siblings.firstIndex) ?? siblings.count
                    switch row {
                    case .zone: break
                    case .section(let id): try project.moveLooseScene(from: id, to: target, at: index, ids: &ids)
                    case .scene(let id, _): try project.moveScene(id, to: target, at: index, ids: &ids)
                    }
                }
            }
            return place.map { Self.follow($0, from: before, to: project) }
        }
    }
}
