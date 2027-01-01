import Foundation
import ProjectModel

/// The project as a list of what is in it, with the names people see. The sidebar shows exactly this.
public struct ContentsItem: Hashable, Sendable, Identifiable {
    public enum ID: Hashable, Sendable {
        case zone(OutlineZone)
        case section(SectionID)
        case scene(SceneID, in: SectionID)

        public var section: SectionID? {
            switch self {
            case .zone: nil
            case .section(let id), .scene(_, in: let id): id
            }
        }
    }

    public var id: ID
    public var title: String
    /// What a section is, such as "Chapter 3". Read aloud before its title, and shown when it has none.
    public var name: String
    /// The name where it is said beside the title. Nil when the title says it already, or is nothing but the name.
    public var nameBeside: String?
    /// The title is the author's own, not something that stands in for one.
    public var hasOwnTitle: Bool
    /// A scene that is planned but not written.
    public var isUnwritten: Bool
    /// The author's labels: the one whose mark stands in front of it, then the storylines it is in.
    public var labels: [SceneLabel] = []
    public var children: [ContentsItem]

    /// Not placed with nothing in it. `Contents` never lists it; it is there while something can be dropped on it.
    public static var emptyUnplaced: ContentsItem { heading(.unplaced, []) }

    static func heading(_ zone: OutlineZone, _ children: [ContentsItem]) -> ContentsItem {
        let name = SectionNames.name(of: zone)
        return ContentsItem(id: .zone(zone), title: name, name: name, hasOwnTitle: false, isUnwritten: false, children: children)
    }

    /// The one that shows.
    public var label: SceneLabel? { labels.first }

    /// What VoiceOver calls the field its title is typed in.
    public var titleFieldName: String { SectionNames.titleField(name, isSaid: hasOwnTitle && nameBeside == nil) }
}

public struct Contents: Hashable, Sendable {
    public private(set) var zones: [ContentsItem] = []
    private var names: [SectionID: String] = [:]
    private var known: [SectionID: (section: ProjectSection, scenes: [ContentsItem])] = [:]
    private var labels: [SceneLabel] = []

    public static func == (left: Contents, right: Contents) -> Bool { left.zones == right.zones }
    public func hash(into hasher: inout Hasher) { hasher.combine(zones) }

    public init(_ project: Project) { update(project) }

    /// Brings the list up to date. Sections that did not change are not read again.
    public mutating func update(_ project: Project) {
        names = SectionNames.all(in: project)
        // A label's name and colour are the project's, so a change to them reaches every scene.
        known = project.labels == labels ? known.filter { project.sections[$0.key] != nil } : [:]
        labels = project.labels
        var zones: [ContentsItem] = []
        for zone in OutlineZone.allCases {
            let nodes = project.outline[zone]
            // Only what exists is listed. The body is always there, so the list never starts empty.
            if nodes.isEmpty, zone != .body { continue }
            zones.append(.heading(zone, items(nodes, in: project)))
        }
        self.zones = zones
    }

    /// "Chapter 3", "Prologue" or "Dedication".
    public func name(of section: SectionID) -> String { names[section] ?? "" }

    private mutating func items(_ nodes: [OutlineNode], in project: Project) -> [ContentsItem] {
        nodes.compactMap { node in
            let children = items(node.children, in: project)
            guard let section = project.sections[node.section] else {
                // Its file could not be read. The place is kept, and the author is told.
                return ContentsItem(
                    id: .section(node.section), title: "Can’t be read", name: names[node.section] ?? "",
                    nameBeside: names[node.section],
                    hasOwnTitle: false, isUnwritten: false, children: children
                )
            }
            let name = names[section.id] ?? ""
            var title = SectionNames.line(section.title.string)
            let hasOwnTitle = !title.isEmpty
            if !hasOwnTitle, let scene = section.looseScene {
                // It is only there to hold the scene, so it is called what the scene is called.
                title = SectionNames.line(scene.title.string)
                if title.isEmpty { title = SectionNames.firstWords(of: scene) }
                return ContentsItem(
                    id: .section(section.id), title: title.isEmpty ? "Empty scene" : title, name: "Scene",
                    nameBeside: "Scene", hasOwnTitle: !scene.title.isEmpty, isUnwritten: scene.isUnwritten, labels: labels(scene.header.record.labels),
                    children: children
                )
            }
            return ContentsItem(
                id: .section(section.id), title: title.isEmpty ? name : title, name: name,
                nameBeside: SectionNames.beside(name, section.id, in: project), hasOwnTitle: hasOwnTitle, isUnwritten: false, labels: labels(section.header.labels),
                children: scenes(of: section) + children
            )
        }
    }

    /// A label the project does not know, from a half-synced file, is passed over.
    private func labels(_ worn: [LabelID]) -> [SceneLabel] {
        worn.compactMap { id in labels.first { $0.id == id } }
    }

    private mutating func scenes(of section: ProjectSection) -> [ContentsItem] {
        if let known = known[section.id], known.section == section { return known.scenes }
        var items: [ContentsItem] = []
        // One scene without a title is the chapter itself. Listing it would only repeat the row above, unless it has
        // a label of its own, which would otherwise be there and never show.
        let own = labels(section.header.labels)
        if section.scenes.count > 1 || section.scenes.contains(where: {
            !$0.title.isEmpty || labels($0.header.record.labels).contains { !own.contains($0) }
        }) {
            items = section.scenes.enumerated().map { index, scene in
                let title = SectionNames.line(scene.title.string)
                let words = title.isEmpty ? SectionNames.firstWords(of: scene) : title
                return ContentsItem(
                    id: .scene(scene.id, in: section.id), title: words.isEmpty ? "Empty scene" : words,
                    name: "Scene \(index + 1)", nameBeside: "Scene \(index + 1)", hasOwnTitle: !title.isEmpty, isUnwritten: scene.isUnwritten,
                    labels: labels(scene.header.record.labels), children: []
                )
            }
        }
        known[section.id] = (section, items)
        return items
    }
}

/// What the parts of a project are called when the author has not named them.
public enum SectionNames {
    public static func name(of zone: OutlineZone) -> String {
        switch zone {
        case .front: "Front matter"
        case .body: "Manuscript"
        case .back: "Back matter"
        case .unplaced: "Not placed"
        }
    }

    public static func name(of role: SectionRole) -> String {
        if role == .loose { return "Untitled" }
        // "title-page" reads "Title page". A role from a newer version is shown by its own name.
        let words = role.name.string.replacingOccurrences(of: "-", with: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    /// "chapters", "acts".
    public static func many(_ role: SectionRole) -> String {
        let name = name(of: role).lowercased()
        if name.hasSuffix("s") { return name }
        return name.hasSuffix("y") ? name.dropLast() + "ies" : name + "s"
    }

    /// "1 chapter", "41 chapters".
    public static func counted(_ count: Int, _ role: SectionRole) -> String {
        count == 1 ? "1 \(name(of: role).lowercased())" : "\(count.formatted()) \(many(role))"
    }

    /// Whether a project is a novel, a screenplay or a play, as a menu calls it.
    public static let kindOfProject = "Kind of project"
    public static func name(of form: FormID) -> String {
        let words = form.name.string.replacingOccurrences(of: "-", with: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    static func all(in project: Project) -> [SectionID: String] {
        let numbers = project.sectionNumbers, scripts = project.sections.values.count { $0.header.role == .script }
        return project.sections.reduce(into: [:]) { names, entry in
            let name = name(of: entry.value.header.role)
            // A film is one script. Only a series has a first one.
            if entry.value.header.role == .script, scripts == 1 { return names[entry.key] = name }
            names[entry.key] = numbers[entry.key].map { "\(name) \($0)" } ?? name
        }
    }

    /// The name as it stands beside a section's title, or nil where it does not.
    ///
    /// Most books come with titles such as "Chapter 1: The lamp". A second "Chapter 1" above that looks like a mistake,
    /// and where the two numbers differ, the author's is the right one. Only what is shown depends on this.
    public static func beside(_ name: String, _ id: SectionID, in project: Project) -> String? {
        guard !name.isEmpty, let section = project.sections[id] else { return nil }
        let title = line(section.title.string)
        if title.isEmpty || HeadingWords.isSaid(in: title, as: section.header.role, language: project.language(of: id)) { return nil }
        return name
    }

    /// A section in a list of chapters: "Chapter 3 · The ledger", or only the half that says it all.
    public static func full(_ name: String, _ id: SectionID, in project: Project) -> String {
        let title = line(project.sections[id]?.title.string ?? "")
        if title.isEmpty { return name }
        return beside(name, id, in: project).map { "\($0) · \(title)" } ?? title
    }

    /// What VoiceOver calls the field a title is typed in.
    /// - Parameter isSaid: the title in it says the number itself, and may give another one.
    public static func titleField(_ name: String, isSaid: Bool) -> String {
        isSaid || name.isEmpty ? "Title" : "Title of \(name)"
    }

    /// Text on one line, for a title that may hold breaks.
    static func line(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// What a scene is called in a list: its title, or how it begins.
    public static func name(of scene: ProjectScene) -> String {
        let title = line(scene.title.string)
        return title.isEmpty ? firstWords(of: scene) : title
    }

    /// Enough of a scene's beginning to recognise it.
    static func firstWords(of scene: ProjectScene) -> String {
        for block in scene.blocks where block.length > 0 {
            var words = ""
            for inline in block.inlines {
                if case .text(let text, _) = inline { words += text.string.prefix(120) }
                if words.count >= 120 { break }
            }
            let line = Self.line(words)
            if line.count >= 80, let end = line.prefix(80).lastIndex(of: " ") { return line[..<end] + "…" }
            if !line.isEmpty { return String(line.prefix(80)) }
        }
        return ""
    }
}
