import Foundation
import ProjectModel

/// The rows of the sidebar a command is about, one or several, and what can be done with them.
///
/// The menus, the keyboard, VoiceOver and dragging all ask this, so a selection means the same for every one of them. Nothing is done to
/// only some of the rows: what can't be done to every one isn't offered.
public struct Rows {
    public let project: Project
    public let contents: Contents
    /// Each of them once, in the order of the list. Headings are not among them.
    public let all: [ContentsItem]
    /// Those that are in none of the others. What is in a row goes where the row goes, so it isn't moved once more.
    public let outermost: [ContentsItem]

    public init(_ ids: [ContentsItem.ID], in project: Project, _ contents: Contents) {
        let ids = Set(ids)
        var all: [ContentsItem] = [], outermost: [ContentsItem] = []
        func visit(_ items: [ContentsItem], isInside: Bool) {
            for item in items {
                let isOne = item.id.section != nil && ids.contains(item.id)
                if isOne { all.append(item) }
                if isOne, !isInside { outermost.append(item) }
                visit(item.children, isInside: isInside || isOne)
            }
        }
        visit(contents.zones, isInside: false)
        (self.project, self.contents, self.all, self.outermost) = (project, contents, all, outermost)
    }

    /// Which rows are meant.
    /// - Parameters:
    ///   - pointed: the row the pointer or VoiceOver is on. One of several selected stands for all of them, any other only for itself.
    ///   - selected: the rows selected in the list.
    ///   - marked: the row the author is at, for a command that comes from nowhere in the list. It counts only if none is selected.
    public static func meant(pointedAt pointed: ContentsItem.ID?, selected: [ContentsItem.ID], orAt marked: ContentsItem.ID?) -> [ContentsItem.ID] {
        if let pointed { return selected.contains(pointed) ? selected : [pointed] }
        return selected.isEmpty ? [marked].compactMap(\.self) : selected
    }

    /// The row, for what only makes sense for one, such as another name.
    public var single: ContentsItem? { all.count == 1 ? all[0] : nil }

    /// Where they can go together. Nil if one of them can't be moved.
    public var moves: Moves? { Moves(outermost.map(\.id), in: project, contents) }

    /// Those that are gone once they are deleted. A chapter takes its scenes along. A part doesn't take its chapters, so one that
    /// is selected with it goes as well, and the others stay.
    public var leaving: [ContentsItem] {
        let sections = Set(all.compactMap { if case .section(let id) = $0.id { id } else { nil } })
        return all.filter { if case .scene(_, let home) = $0.id { !sections.contains(home) } else { true } }
    }

    /// The sections, for what can only be said of those. Nil if one of them is a scene in a chapter.
    public var sections: [SectionID]? {
        let found = outermost.compactMap { if case .section(let id) = $0.id { id } else { nil } }
        return found.isEmpty || found.count < outermost.count ? nil : found
    }

    /// Whether they have this label, or none. Nil if only some of them do.
    public func wear(_ label: LabelID?) -> Bool? {
        let count = all.count { item in
            guard let label else { return item.labels.isEmpty }
            // A scene is on a storyline with its whole chapter, too.
            return item.labels.contains { $0.id == label } || project.isStoryline(label) && item.id.subject.map { project.isIn(label, $0) } == true
        }
        return count == 0 ? false : count == all.count ? true : nil
    }

    /// The same rows after they were moved. A scene is in another chapter then, or stands alone.
    public func now(in new: Project, _ contents: Contents) -> [ContentsItem.ID] {
        all.compactMap { item in
            var scene: SceneID?
            switch item.id {
            case .zone: return nil
            case .section(let id):
                if new.sections[id] != nil { return item.id }
                scene = project.sections[id]?.looseScene?.id
            case .scene(let id, _): scene = id
            }
            guard let scene, let home = new.section(of: NoteOwner.scene(scene)) else { return nil }
            let row = ContentsItem.ID.scene(scene, in: home)
            return contents.item(row) == nil ? .section(home) : row
        }
    }

    // MARK: In words

    /// What the menus and Undo call those that are deleted: “The crossing”, "3 chapters".
    public var nameOfLeaving: String { Self.name(leaving, in: project) }

    static func name(_ items: [ContentsItem], in project: Project) -> String {
        if items.count < 2 { return items.first?.shortName ?? "" }
        // Nil for what has no name of its own.
        let roles = Set(items.map { item -> SectionRole? in
            guard case .section(let id) = item.id else { return nil }
            return project.sections[id].flatMap { $0.header.role == .loose ? nil : $0.header.role }
        })
        if roles.count == 1, let role = roles.first ?? nil { return SectionNames.counted(items.count, role) }
        let areScenes = items.allSatisfy { item in
            if case .section(let id) = item.id { project.sections[id]?.looseScene != nil } else { true }
        }
        return "\(items.count.formatted()) \(areScenes ? "scenes" : "rows")"
    }
}

extension ProjectSession {
    /// Whether something can be done to all of these.
    public func canChange(_ rows: Rows) -> Bool { !rows.all.isEmpty && rows.all.allSatisfy { canChange($0.id) } }

    /// Deletes all of these with their text, as one undo.
    /// - Returns: where the words at `place` are now, or what is nearest to them.
    @discardableResult
    public func delete(_ rows: Rows, at place: Place? = nil) throws -> Place? {
        guard canChange(rows) else { throw EditError.noSuchSection }
        return try delete(rows.leaving.map(\.id), named: rows.nameOfLeaving, at: place)
    }
}
