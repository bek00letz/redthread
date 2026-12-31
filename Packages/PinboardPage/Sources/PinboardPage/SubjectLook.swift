import AppKit
import ProjectEditor
import ProjectModel
import ProjectSession

extension Contents {
    /// What the author means by the text of a scene, or by what stands outside every scene. A chapter whose only scene the
    /// sidebar doesn't list is meant as a whole.
    public func subject(of owner: NoteOwner, in project: Project) -> Subject {
        switch owner {
        case .section(let id): return .section(id)
        case .scene(let id):
            guard let section = project.section(of: owner), item(.scene(id, in: section)) == nil else { return .scene(id) }
            return .section(section)
        }
    }
}

/// What a person, a place, a scene or a chapter is called and looks like now, wherever it is shown on or around the
/// pinboard. The same in all of them, and never kept.
public struct SubjectLook: Equatable {
    public let name: String
    /// The first name of a person, if the book calls them by it.
    public var firstName: String?
    /// "Person", or whatever the author calls that kind. For a scene, "Scene".
    public let kind: String
    /// Below the name, such as the chapter of a scene.
    public let line: String
    public let icon: String
    public let color: NSColor

    public init(name: String, kind: String, line: String = "", icon: String, color: NSColor) {
        (self.name, self.kind, self.line, self.icon, self.color) = (name, kind, line, icon, color)
    }

    /// Somebody the reading found, whom the book doesn't have yet. They look as they will once it has them.
    public init(found name: String, _ subject: Subject, _ finding: Finding, in project: Project) {
        let kind = project.kind(of: subject, finding: finding)
        self.init(name: name, kind: kind?.name.string ?? "", icon: kind?.icon.name.string ?? "tag", color: kind?.color.chosen ?? Self.sceneColor)
    }

    /// Text of the book isn't a kind of its own, so it has the quietest of the colours.
    static let sceneIcon = "text.alignleft", chapterIcon = "book.closed"
    static var sceneColor: NSColor { Pastel.sand.choice.chosen }

    /// Nil for what isn't in the book.
    /// - Parameter contents: what the sidebar calls everything.
    public init?(_ subject: Subject, in project: Project, _ contents: Contents) {
        switch subject.form {
        case .item:
            guard let item = project.item(ItemID(subject.uuid)) else { return nil }
            let kind = project.kind(of: subject)
            self.init(name: item.name.string, kind: kind?.name.string ?? "", icon: kind?.icon.name.string ?? "tag", color: kind?.color.chosen ?? Self.sceneColor)
        case .scene:
            let owner = NoteOwner.scene(SceneID(subject.uuid))
            guard project.section(of: owner) != nil else { return nil }
            let name = contents.placeName(of: owner, in: project)
            self.init(name: name.title, kind: "Scene", line: name.chapter ?? "", icon: Self.sceneIcon, color: Self.sceneColor)
        case .section:
            let id = SectionID(subject.uuid)
            guard project.sections[id] != nil, let row = contents.item(.section(id)) else { return nil }
            self.init(name: row.title, kind: row.name == row.title ? "" : row.name, icon: Self.chapterIcon, color: Self.sceneColor)
        default: return nil
        }
    }
}
