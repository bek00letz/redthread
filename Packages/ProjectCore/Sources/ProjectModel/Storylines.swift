import Foundation

/// A storyline is a label the author follows through the book. All there is to it: which scenes have the label, its name and
/// colour, and where it comes out. Nothing here knows how it is drawn.
///
/// A scene can be in several. A label on a chapter or a part counts for everything in it.
extension Project {
    /// The labels that are storylines, in the order of the list: those the author made one, and those they have in use and said
    /// nothing about. The labels every project starts with say how the writing is going, so they wait until they are asked for.
    public var storylines: [SceneLabel] {
        let started = Dictionary(uniqueKeysWithValues: StartingLabels.make(for: id).map { ($0.id, $0.name) })
        var used: Set<LabelID>?
        return labels.filter { label in
            if let answer = label.isStoryline { return answer }
            if started[label.id] == label.name { return false }
            if used == nil { used = labelsInUse }
            return used?.contains(label.id) == true
        }
    }

    private var labelsInUse: Set<LabelID> {
        sections.values.reduce(into: []) { used, section in
            used.formUnion(section.header.labels)
            for scene in section.scenes { used.formUnion(scene.header.record.labels) }
        }
    }

    /// Whether the author made this label a storyline, by saying so or by using it as one.
    public func isStoryline(_ id: LabelID) -> Bool { labels.contains { $0.id == id && $0.isStoryline == true } }

    /// Whether a scene or section has a label, itself or through what it is inside of.
    public func isIn(_ storyline: LabelID, _ subject: Subject) -> Bool {
        around(subject).contains { labelIDs(of: $0)?.contains(storyline) == true }
    }

    /// Puts a scene or section on a storyline or takes it off. Its other labels stay, and so does the mark it shows.
    ///
    /// Taking one scene out of a chapter that has the label leaves the label on the other scenes of it.
    public mutating func setStoryline(_ id: LabelID, _ isOn: Bool, of subject: Subject) throws {
        let around = around(subject)
        guard !around.isEmpty else { throw subject.form == .section ? EditError.noSuchSection : EditError.noSuchScene }
        try updateLabel(id) { $0.isStoryline = true }
        if isOn {
            if !isIn(id, subject) { changeLabels(of: subject) { $0.append(id) } }
            return
        }
        // From the outside in. What has it hands it to everything in it but the one on the way to here.
        var hasIt = false
        for (index, holder) in around.enumerated() {
            hasIt = hasIt || labelIDs(of: holder)?.contains(id) == true
            changeLabels(of: holder) { $0.removeAll { $0 == id } }
            guard hasIt, index + 1 < around.count else { continue }
            for inner in inside(holder) where inner != around[index + 1] {
                changeLabels(of: inner) { if !$0.contains(id) { $0.append(id) } }
            }
        }
        if subject.form == .section {
            // Off means off for all of it.
            for inner in everything(in: subject) { changeLabels(of: inner) { $0.removeAll { $0 == id } } }
        }
        closeEnds(at: subject, of: id)
    }

    /// Says where a storyline comes out, or that it is open. Where it comes out it also is.
    public mutating func setEnd(of id: LabelID, _ subject: Subject?) throws {
        if let subject { try setStoryline(id, true, of: subject) }
        try updateLabel(id) { label in
            label.isStoryline = true
            label.comesOut = subject
        }
    }

    /// Where a storyline comes out now. A scene that was joined into another leads to that one, and one that is gone leaves the
    /// storyline open. What the author said stays in the file, so the scene coming back brings it back.
    public func end(of id: LabelID) -> Subject? {
        guard let subject = labels.first(where: { $0.id == id })?.comesOut else { return nil }
        switch subject.form {
        case .section: return home(of: SectionID(subject.uuid)).map(Subject.section)
        case .scene:
            switch home(of: SceneID(subject.uuid)) {
            case .scene(let id, _): return .scene(id)
            case .opening(let section): return .section(section)
            case nil: return nil
            }
        default: return nil
        }
    }

    /// A storyline can't come out where it isn't.
    mutating func closeEnds(at subject: Subject, of only: LabelID? = nil) {
        for index in labels.indices where only == nil || labels[index].id == only {
            guard let end = end(of: labels[index].id), around(end).contains(subject), !isIn(labels[index].id, end) else { continue }
            labels[index].comesOut = nil
        }
    }

    // MARK: What is inside of what

    /// The part, the chapter and the scene, from the outside in, ending with the subject itself. Empty when it isn't here.
    private func around(_ subject: Subject) -> [Subject] {
        let section: SectionID
        switch subject.form {
        case .section: section = SectionID(subject.uuid)
        case .scene:
            guard let home = sectionHolding(SceneID(subject.uuid)) else { return [] }
            section = home
        default: return []
        }
        guard sections[section] != nil else { return [] }
        func path(_ nodes: [OutlineNode]) -> [SectionID]? {
            for node in nodes {
                if node.section == section { return [section] }
                if let rest = path(node.children) { return [node.section] + rest }
            }
            return nil
        }
        let sections = OutlineZone.allCases.lazy.compactMap { path(outline[$0]) }.first ?? [section]
        return sections.map(Subject.section) + (subject.form == .scene ? [subject] : [])
    }

    private func inside(_ subject: Subject) -> [Subject] {
        guard subject.form == .section else { return [] }
        let id = SectionID(subject.uuid)
        return (sections[id]?.scenes ?? []).map { .scene($0.id) } + (outline.node(id)?.children ?? []).map { .section($0.section) }
    }

    private func everything(in subject: Subject) -> [Subject] { inside(subject).flatMap { [$0] + everything(in: $0) } }
}
