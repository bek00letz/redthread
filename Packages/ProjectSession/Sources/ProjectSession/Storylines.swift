import Foundation
import ProjectModel

extension ContentsItem.ID {
    /// What a label of this row is kept on.
    public var subject: Subject? {
        switch self {
        case .zone: nil
        case .section(let id): .section(id)
        case .scene(let id, _): .scene(id)
        }
    }
}

// MARK: - Storylines

/// Each of these is one undo.
extension ProjectSession {
    /// Puts a scene on a storyline or takes it off, and leaves its other labels alone.
    public func setStoryline(_ storyline: LabelID, _ isOn: Bool, of items: [ContentsItem.ID], at place: Place? = nil) throws {
        guard items.contains(where: { $0.subject != nil }) else { return }
        try change(isOn ? "Add to storyline" : "Take off storyline", at: place) { project, _ in
            for item in items {
                guard let subject = item.subject else { continue }
                try project.setStoryline(storyline, isOn, of: subject)
                // The row of a scene without a home shows the label of either, so both have to say the same.
                if let scene = Self.loose(item, in: project) { try project.setStoryline(storyline, isOn, of: scene) }
            }
            return place
        }
    }

    /// Says where a storyline comes out. Nil says that it is open.
    public func setEnd(of storyline: LabelID, _ item: ContentsItem.ID?) throws {
        try change(item == nil ? "Still open" : "It comes out here") { project, _ in
            let scene = item.flatMap { Self.loose($0, in: project) }
            if let scene, let item, let holder = item.subject, scene != holder { try project.setStoryline(storyline, true, of: holder) }
            try project.setEnd(of: storyline, scene ?? item?.subject)
            return nil
        }
    }

    /// - Returns: nil if there was nothing in the name. A label with this name that is there already becomes the storyline.
    @discardableResult
    public func addStoryline(named name: String, _ color: KindColor) throws -> LabelID? {
        let name = ExactString(SectionNames.line(name))
        guard !name.isEmpty else { return nil }
        var storyline: LabelID?
        try change("New storyline") { project, ids in
            let id = project.labels.first { $0.name == name }?.id ?? project.addLabel(name: name, color: color, ids: &ids)
            try project.updateLabel(id) { $0.isStoryline = true }
            storyline = id
            return nil
        }
        return storyline
    }

    /// Whether a label is a storyline at all. Its scenes keep it either way.
    public func setIsStoryline(_ label: LabelID, _ isOne: Bool) throws {
        try change(isOne ? "Show as storyline" : "Not a storyline") { project, _ in
            try project.updateLabel(label) { $0.isStoryline = isOne }
            return nil
        }
    }

    private static func loose(_ item: ContentsItem.ID, in project: Project) -> Subject? {
        guard case .section(let id) = item else { return nil }
        return project.sections[id]?.looseScene.map { .scene($0.id) }
    }
}
