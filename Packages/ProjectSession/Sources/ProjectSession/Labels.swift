import Foundation
import ProjectModel

// MARK: - Showing only some rows

extension Contents {
    /// Only what has a label, and what it is inside of.
    public func only(_ label: LabelID) -> [ContentsItem] {
        func matching(_ items: [ContentsItem]) -> [ContentsItem] {
            items.compactMap { item in
                var item = item
                item.children = matching(item.children)
                return item.labels.contains { $0.id == label } || !item.children.isEmpty ? item : nil
            }
        }
        return matching(zones)
    }

    /// How many rows have a label.
    public func count(of label: LabelID) -> Int {
        func count(_ items: [ContentsItem]) -> Int {
            items.reduce(0) { $0 + ($1.labels.contains { $0.id == label } ? 1 : 0) + count($1.children) }
        }
        return count(zones)
    }
}

// MARK: - Giving and editing labels

extension ProjectSession {
    /// What choosing a label in the menu of some rows does, as one undo. A storyline is beside the other label, so choosing it
    /// again takes it off. If only some of them are on it, the others come along.
    public func chooseLabel(_ label: LabelID?, of items: [ContentsItem.ID], at place: Place? = nil) throws {
        if let label, project.isStoryline(label), case let subjects = items.compactMap(\.subject), !subjects.isEmpty, subjects.allSatisfy({ project.isIn(label, $0) }) {
            return try setStoryline(label, false, of: items, at: place)
        }
        try setLabel(label, of: items, at: place)
    }

    /// Gives a row a label instead of the one it had, or none.
    public func setLabel(_ label: LabelID?, of item: ContentsItem.ID, at place: Place? = nil) throws {
        try setLabel(label, of: [item], at: place)
    }

    /// The same for several, as one undo.
    public func setLabel(_ label: LabelID?, of items: [ContentsItem.ID], at place: Place? = nil) throws {
        let name = label == nil ? "Remove label" : "Label"
        try change(items.count > 1 && label == nil ? "Remove labels" : name, at: place) { project, _ in
            for item in items {
                switch item {
                case .zone: break
                case .section(let id):
                    try project.setLabel(label, of: .section(id))
                    // The row of a scene without a home shows the label of either, so both have to say the same.
                    if let scene = project.sections[id]?.looseScene { try project.setLabel(label, of: .scene(scene.id)) }
                case .scene(let id, _): try project.setLabel(label, of: .scene(id))
                }
            }
            return place
        }
    }

    @discardableResult
    public func addLabel(named name: String, _ color: KindColor) throws -> LabelID? {
        var new: LabelID?
        try change("New label") { project, ids in
            new = project.addLabel(name: ExactString(name), color: color, ids: &ids)
            return nil
        }
        return new
    }

    /// A label always has a name, because its colour alone says nothing to someone who can't see it.
    /// - Returns: false if there was nothing in the new name.
    @discardableResult
    public func renameLabel(_ id: LabelID, to name: String) throws -> Bool {
        let name = SectionNames.line(name)
        guard !name.isEmpty else { return false }
        try change("Rename label") { project, _ in
            try project.updateLabel(id) { $0.name = ExactString(name) }
            return nil
        }
        return true
    }

    /// Trying one colour after another is one undo.
    public func colorLabel(_ id: LabelID, _ color: KindColor) throws {
        try change("Change label", run: Run(.coloring(id), in: nil, from: 0, to: 0)) { project, _ in
            try project.updateLabel(id) { $0.color = color }
            return nil
        }
    }

    /// - Parameter index: counted without the label itself.
    public func moveLabel(_ id: LabelID, to index: Int) throws {
        try change("Move label") { project, _ in
            try project.moveLabel(id, to: index)
            return nil
        }
    }

    /// Takes it off everything that had it.
    public func removeLabel(_ id: LabelID) throws {
        try change("Delete label") { project, _ in
            try project.removeLabel(id)
            return nil
        }
    }
}
