import Foundation
import ProjectModel

/// Where a section or scene can go. Positions are counted without the thing being moved.
public enum Slot: Hashable, Sendable {
    /// Among the sections of a zone, or of a part. A scene gets here only under Not placed, where it stands alone.
    case section(in: OutlineZone, inside: SectionID?, at: Int)
    case scene(in: SectionID, at: Int)
}

/// Everything about moving rows of the sidebar: what may go where, and which line of the list that is.
///
/// Dragging, the keyboard, VoiceOver and their tests all ask this, so there is one answer.
public struct Moves {
    public let project: Project
    public let contents: Contents
    public let id: ContentsItem.ID
    /// Every place it can go, in reading order. The one where it is now is among them.
    public let slots: [Slot]
    /// Where it is now.
    public let current: Slot

    /// Nil for something that can't be moved, such as a heading.
    public init?(_ id: ContentsItem.ID, in project: Project, _ contents: Contents) {
        self.project = project
        self.contents = contents
        self.id = id
        guard let own = id.section, let section = project.sections[own], let zone = project.outline.zone(of: own) else { return nil }
        switch id {
        case .zone: return nil
        case .section:
            let parent = project.outline.parent(of: own)
            let siblings = parent.flatMap { project.outline.node($0)?.children } ?? project.outline[zone]
            guard let index = siblings.firstIndex(where: { $0.section == own }) else { return nil }
            current = .section(in: zone, inside: parent, at: index)
        case .scene(let scene, _):
            guard let index = section.scenes.firstIndex(where: { $0.id == scene }) else { return nil }
            current = .scene(in: own, at: index)
        }

        let role = section.header.role
        let isScene = if case .scene = id { true } else { false }
        // A scene that stands alone under Not placed can go into a chapter again.
        let actsAsScene = isScene || section.looseScene != nil
        var slots: [Slot] = []
        func takesSections(_ zone: OutlineZone, _ parent: SectionID?) -> Bool {
            if isScene { return zone == .unplaced && parent == nil }
            if role == .part { return parent == nil && (zone == .body || zone == .unplaced) }
            return parent.map { project.sections[$0]?.header.role == .part } ?? true
        }
        func visit(_ nodes: [OutlineNode], _ zone: OutlineZone, _ parent: SectionID?) {
            let others = nodes.filter { isScene || $0.section != own }
            for index in 0...others.count {
                if takesSections(zone, parent) { slots.append(.section(in: zone, inside: parent, at: index)) }
                guard index < others.count else { break }
                let node = others[index]
                if actsAsScene, let target = project.sections[node.section], Self.takesScenes(target, in: zone) {
                    let count = target.scenes.count - (isScene && target.id == own ? 1 : 0)
                    slots += (0...count).map { .scene(in: target.id, at: $0) }
                }
                visit(node.children, zone, node.section)
            }
        }
        for zone in OutlineZone.allCases { visit(project.outline[zone], zone, nil) }
        self.slots = slots
    }

    /// Scenes belong in what the story is told in, not in a dedication. Where the author already has some, more fit.
    private static func takesScenes(_ section: ProjectSection, in zone: OutlineZone) -> Bool {
        if section.header.role == .part || section.looseScene != nil { return false }
        return zone == .body || zone == .unplaced || !section.scenes.isEmpty
    }

    // MARK: One step with the keyboard

    /// The next place up or down that the list shows. Nil at the ends.
    public func step(_ change: Int) -> Slot? {
        let steps = slots.filter { slot in
            guard case .section(let zone, _, _) = slot else { return true }
            if zone != .body, project.outline[zone].isEmpty { return false }
            return !movesScene || zone == .unplaced
        }
        guard let index = steps.firstIndex(of: current), steps.indices.contains(index + change) else { return nil }
        return steps[index + change]
    }

    /// The end of Not placed, for something that is still in the book.
    public var aside: Slot? {
        if let own = id.section, project.outline.zone(of: own) == .unplaced { return nil }
        return .section(in: .unplaced, inside: nil, at: project.outline[.unplaced].count)
    }

    /// Whether it can go somewhere inside a row, which is a reason to open one that is closed.
    public func fits(inside row: ContentsItem.ID) -> Bool {
        func inside(_ item: ContentsItem) -> Set<ContentsItem.ID> {
            item.children.reduce(into: [item.id]) { $0.formUnion(inside($1)) }
        }
        guard row != id, let rows = contents.item(row).map(inside) else { return false }
        return slots.contains { rows.contains(line(of: $0).row) }
    }

    /// What is on its way, whichever section holds it.
    var moved: ProjectSession.Run.Moved? {
        if case .scene(let scene, _) = id { return .scene(scene) }
        guard let section = id.section else { return nil }
        return project.sections[section]?.looseScene.map { .scene($0.id) } ?? .section(section)
    }

    // MARK: Lines of the list

    /// The place a drop means.
    /// - Parameters:
    ///   - row: the row the pointer is on, or whose children it is between.
    ///   - index: the child it is above, counted with the moved row itself. Nil on the row.
    /// - Returns: nil where it can't go, and where it already is.
    public func slot(on row: ContentsItem.ID, at index: Int?) -> Slot? {
        guard let slot = proposal(on: row, at: index), slot != current, slots.contains(slot) else { return nil }
        return slot
    }

    private var isScene: Bool { if case .scene = id { true } else { false } }
    /// Also true of a scene that stands alone under Not placed.
    private var movesScene: Bool { slots.contains { if case .scene = $0 { true } else { false } } }

    private func proposal(on row: ContentsItem.ID, at index: Int?) -> Slot? {
        let outline = project.outline
        switch row {
        case .zone(let zone):
            let nodes = outline[zone], index = min(index ?? nodes.count, nodes.count)
            if isScene, zone != .unplaced {
                // Between two chapters is the end of the one above.
                return end(of: nodes[..<index].flatMap { [$0.section] + $0.children.map(\.section) })
            }
            return section(in: zone, inside: nil, above: index)
        case .section(let target):
            let scenes = sceneRows(target), isPart = project.sections[target]?.header.role == .part
            let children = outline.node(target)?.children ?? []
            if isScene, isPart, let index {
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
        let siblings = parent.flatMap { outline.node($0)?.children } ?? outline[zone]
        guard let index = siblings.firstIndex(where: { $0.section == target }) else { return nil }
        let slot = section(in: zone, inside: parent, above: index + 1)
        return slots.contains(slot) ? slot : parent.flatMap(after)
    }

    private func section(in zone: OutlineZone, inside parent: SectionID?, above line: Int) -> Slot {
        guard case .section(zone, parent, let own) = current, own < line else {
            return .section(in: zone, inside: parent, at: line)
        }
        return .section(in: zone, inside: parent, at: line - 1)
    }

    private func scene(in section: SectionID, above line: Int) -> Slot {
        guard case .scene(section, let own) = current, own < line else { return .scene(in: section, at: line) }
        return .scene(in: section, at: line - 1)
    }

    /// The line of the list where a place is, to draw it there. The index is nil if the row itself stands for it,
    /// because its scenes are not listed.
    public func line(of slot: Slot) -> (row: ContentsItem.ID, index: Int?) {
        switch slot {
        case .section(let zone, let parent, let index):
            var line = index
            if case .section(zone, parent, let own) = current, own < index { line += 1 }
            guard let parent else { return (.zone(zone), line) }
            return (.section(parent), line + sceneRows(parent))
        case .scene(let section, let index):
            var line = index
            if case .scene(section, let own) = current, own < index { line += 1 }
            return (.section(section), sceneRows(section) == 0 ? nil : line)
        }
    }

    /// A place in words, such as "Moved below “The crossing”".
    public func landing(at slot: Slot) -> String {
        let line = line(of: slot), group = contents.item(line.row)
        let above = (group?.children ?? []).prefix(line.index ?? 0).last { $0.id != id }
        if let above { return "Moved below \(above.shortName)" }
        let name = group.map(\.shortName) ?? SectionNames.name(of: .unplaced)
        return line.index == nil ? "Moved into \(name)" : "Moved to the top of \(name)"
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
    /// Moves a section or scene with all its text, as one undo.
    /// - Parameters:
    ///   - isStep: one step up or down. Steps of the same row, one right after the other, are one undo together.
    ///   - place: where the author is. The result is where those words are now.
    @discardableResult
    public func move(_ moves: Moves, to slot: Slot, isStep: Bool = false, at place: Place? = nil) throws -> Place? {
        guard moves.project == project, moves.slots.contains(slot) else { throw EditError.wouldContainItself }
        if slot == moves.current { return place }
        let name = moves.contents.item(moves.id).map(\.shortName) ?? ""
        let run = isStep ? moves.moved.map { Run(.moving($0), in: nil, from: 0, to: 0) } : nil
        return try change("Move \(name)", run: run, at: place) { project, ids in
            let before = project
            switch (moves.id, slot) {
            case (.zone, _): break
            case (.section(let id), .section(let zone, let parent, let index)):
                try project.moveSection(id, to: zone, inside: parent, at: index)
                // What had no home becomes part of the book.
                if zone == .body, project.sections[id]?.header.role == .loose {
                    let role = ProjectForm.named(project.form).usualSection.role
                    try project.updateSection(id) { $0.role = role }
                }
            case (.section(let id), .scene(let target, let index)):
                guard let scene = project.sections[id]?.looseScene else { throw EditError.noSuchScene }
                let title = project.sections[id]?.title ?? ""
                if scene.title.isEmpty, !title.isEmpty { try project.updateScene(scene.id) { $0.title = title } }
                try project.moveScene(scene.id, to: target, at: index, ids: &ids)
                try project.deleteSection(id)
            case (.scene(let scene, _), .scene(let target, let index)):
                try project.moveScene(scene, to: target, at: index, ids: &ids)
            case (.scene(let scene, _), .section(let zone, let parent, let index)):
                let holder = try project.addSection(role: .loose, in: zone, inside: parent, at: index, ids: &ids)
                try project.moveScene(scene, to: holder, at: 0, ids: &ids)
            }
            return place.map { Self.follow($0, from: before, to: project) }
        }
    }
}
