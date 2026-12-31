import Foundation

/// The author's own mark for scenes and sections, such as "Needs work". It says how the writing is going,
/// where a kind says what a card is. The colour lives here and nowhere else.
public struct SceneLabel: Hashable, Sendable, Identifiable {
    public package(set) var id: LabelID
    public var name: ExactString
    public var color: KindColor
    public var extras: JSONObject

    public init(id: LabelID, name: ExactString, color: KindColor, extras: JSONObject = JSONObject()) {
        self.id = id
        self.name = name
        self.color = color
        self.extras = extras
    }
}

/// Where a new project's labels come from. A project owns its copy from then on.
package enum StartingLabels {
    private static let rows: [(name: ExactString, color: ExactString)] = [
        ("Needs work", "butter"),
        ("Done", "pistachio"),
    ]

    /// The same every time for the same project, so opening a file from before labels existed changes nothing.
    package static func make(for project: ProjectID) -> [SceneLabel] {
        rows.enumerated().map { index, row in
            SceneLabel(id: LabelID(project.uuid.derived(UInt8(0x30 + index))), name: row.name, color: .palette(row.color))
        }
    }
}

extension Project {
    @discardableResult
    public mutating func addLabel(
        name: ExactString, color: KindColor, at index: Int? = nil, ids: inout IdentityMaker
    ) -> LabelID {
        let label = SceneLabel(id: ids.make(), name: name, color: color)
        labels.insert(label, at: min(max(index ?? labels.count, 0), labels.count))
        return label.id
    }

    /// Changes a label's name or colour, everywhere it is used at once.
    public mutating func updateLabel(_ id: LabelID, _ change: (inout SceneLabel) -> Void) throws {
        guard let index = labels.firstIndex(where: { $0.id == id }) else { throw EditError.noSuchLabel }
        change(&labels[index])
        labels[index].id = id
    }

    /// Moves a label in the project's list, to a position counted without the label itself.
    public mutating func moveLabel(_ id: LabelID, to index: Int) throws {
        guard let old = labels.firstIndex(where: { $0.id == id }) else { throw EditError.noSuchLabel }
        let label = labels.remove(at: old)
        labels.insert(label, at: min(max(index, 0), labels.count))
    }

    /// Removes a label and takes it off everything that had it.
    public mutating func removeLabel(_ id: LabelID) throws {
        guard labels.contains(where: { $0.id == id }) else { throw EditError.noSuchLabel }
        labels.removeAll { $0.id == id }
        for section in sections.keys { sections[section]?.changeLabels { $0.removeAll { $0 == id } } }
    }

    /// Whether the author has anything to do with labels: something has one, or the list isn't the one a project starts
    /// with. Until then they stay out of the way, and so they do for an author who removed them all.
    public var usesLabels: Bool {
        !labels.isEmpty && labels != StartingLabels.make(for: id) || sections.values.contains { section in
            !section.header.labels.isEmpty || section.scenes.contains { !$0.header.record.labels.isEmpty }
        }
    }

    /// The label a scene or section has. One the project does not know, from a half-synced file, is kept there
    /// but not returned.
    public func label(of subject: Subject) -> SceneLabel? {
        labelIDs(of: subject)?.lazy.compactMap { id in labels.first { $0.id == id } }.first
    }

    /// Gives a scene or section a label instead of the one it had, or none.
    ///
    /// There is one mark in front of a scene's name, so there is one label. The file holds a list, which leaves
    /// room for more: several from a newer version are kept until the author chooses again.
    public mutating func setLabel(_ id: LabelID?, of subject: Subject) throws {
        guard labelIDs(of: subject) != nil else {
            throw subject.form == .section ? EditError.noSuchSection : EditError.noSuchScene
        }
        if let id, !labels.contains(where: { $0.id == id }) { throw EditError.noSuchLabel }
        let new = id.map { [$0] } ?? []
        if subject.form == .section {
            sections[SectionID(subject.uuid)]?.header.labels = new
        } else {
            try updateScene(SceneID(subject.uuid)) { $0.labels = new }
        }
    }

    private func labelIDs(of subject: Subject) -> [LabelID]? {
        switch subject.form {
        case .section: return sections[SectionID(subject.uuid)]?.header.labels
        case .scene:
            let id = SceneID(subject.uuid)
            return sections.values.lazy.flatMap(\.scenes).first { $0.id == id }?.header.record.labels
        default: return nil
        }
    }

    /// Text from another project names that project's labels. One with the same name here takes its place,
    /// and one this project does not have is added to its list.
    package mutating func takeLabels(of fragment: Fragment, ids: inout IdentityMaker) -> Fragment {
        var known: [LabelID: LabelID] = [:]
        for label in fragment.labels {
            known[label.id] = labels.first { $0.name == label.name }?.id ?? addLabel(name: label.name, color: label.color, ids: &ids)
        }
        var result = fragment
        result.changeLabels { worn in
            var seen: Set<LabelID> = []
            worn = worn.compactMap { known[$0] }.filter { seen.insert($0).inserted }
        }
        return result
    }
}

extension SceneHeader {
    package mutating func changeLabels(_ change: (inout [LabelID]) -> Void) {
        change(&record.labels)
        for index in absorbed.indices { change(&absorbed[index].labels) }
    }
}

extension Fragment {
    /// Notes what the labels on its scenes look like, for a project that does not have them.
    package mutating func describeLabels(from project: Project) {
        var worn: Set<LabelID> = []
        changeLabels { worn.formUnion($0) }
        labels = project.labels.filter { worn.contains($0.id) }
    }
}

// MARK: - Storage

extension SceneLabel: Storable {
    public init(json: JSON, place: String) throws {
        var fields = try FieldReader(json, place: place)
        id = try fields.requiredIdentity("id")
        name = try fields.text("name") ?? ""
        color = try KindColor(json: fields.value("color") ?? .null, place: "\(place).color")
        extras = fields.rest
    }

    public var json: JSON {
        var fields = FieldWriter()
        fields.set("id", id)
        fields.set("name", text: name)
        if color != .unknown(.null) { fields.set("color", color.json) }
        return fields.finish(extras)
    }
}
