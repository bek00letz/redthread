/// Whose note the author is writing: that of a scene, or of a section where it has text outside every scene, such as an
/// essay or a dedication.
public enum NoteOwner: Hashable, Sendable {
    case scene(SceneID)
    case section(SectionID)
}

// "In my head" is one text for the author, whatever the file keeps. Scenes and sections can be joined, and what was in the
// joined ones stays with them in the file (docs/FORMAT.md). It is shown below the own note, and becomes part of it with the
// first change. So nothing the author wrote is ever out of sight.
//
// Whoever shows or writes out such a note asks here. `note` of a scene or header is only the part the file keeps there.

extension ProjectScene {
    /// Everything the author wrote about this scene, with the notes of the scenes that were joined into it.
    public var headNote: ExactString { .together(headNotes) }
    fileprivate var headNotes: [ExactString] { header.allRecords.map(\.note) }
}

extension ProjectSection {
    /// Whose note belongs to the text of a scene, or to the text before the first one.
    public func noteOwner(at scene: SceneID?) -> NoteOwner? {
        if let scene { return scenes.contains { $0.id == scene } ? .scene(scene) : nil }
        return opening.isEmpty ? nil : .section(id)
    }

    /// What the author wrote for a scene, or for the section's own text. Nil if it isn't in this section.
    public func note(of owner: NoteOwner) -> ExactString? {
        switch owner {
        case .section(let id): id == self.id && !opening.isEmpty ? headNote : nil
        case .scene(let id):
            scenes.first { $0.id == id }.map { scene in
                .together((takesOwnNotes(id) ? headNotes : []) + scene.headNotes)
            }
        }
    }

    /// Everything the author wrote about the section itself, with the notes of what was joined into it. The notes of its
    /// scenes are not in it.
    public var headNote: ExactString { .together(headNotes) }
    private var headNotes: [ExactString] {
        [header.note] + header.absorbedScenes.map(\.note) + header.absorbedSections.map(\.note)
    }

    /// Without text of its own a section has no place where its note could be seen, so its first scene shows it. That is
    /// also the rule for the holder of a scene without a home.
    private func takesOwnNotes(_ id: SceneID) -> Bool { opening.isEmpty && scenes.first?.id == id }

    fileprivate mutating func setNote(_ note: ExactString, of owner: NoteOwner) -> Bool {
        guard self.note(of: owner) != nil else { return false }
        func clearOwn() {
            header.note = ""
            for index in header.absorbedScenes.indices { header.absorbedScenes[index].note = "" }
            for index in header.absorbedSections.indices { header.absorbedSections[index].note = "" }
        }
        switch owner {
        case .section:
            clearOwn()
            header.note = note
        case .scene(let id):
            if takesOwnNotes(id) { clearOwn() }
            changeSceneHeader(id) { header in
                for index in header.absorbed.indices { header.absorbed[index].note = "" }
                header.record.note = note
            }
        }
        return true
    }
}

extension ExactString {
    /// One text, with an empty line between the notes and none of them twice.
    fileprivate static func together(_ notes: [ExactString]) -> ExactString {
        var kept: [ExactString] = []
        for note in notes where !note.isEmpty && !kept.contains(note) { kept.append(note) }
        return kept.count == 1 ? kept[0] : ExactString(kept.map(\.string).joined(separator: "\n\n"))
    }
}

extension Project {
    /// The section somebody's note is in now.
    public func section(of owner: NoteOwner) -> SectionID? {
        switch owner {
        case .section(let id): sections[id] == nil ? nil : id
        case .scene(let id): sectionHolding(id)
        }
    }

    public func note(of owner: NoteOwner) -> ExactString? {
        section(of: owner).flatMap { sections[$0]?.note(of: owner) }
    }

    /// Changes what the author wrote for a scene or section. The new text stands for everything that was shown.
    public mutating func setNote(_ note: ExactString, of owner: NoteOwner) throws {
        guard let id = section(of: owner), sections[id]?.setNote(note, of: owner) == true else { throw EditError.noSuchNote }
    }
}
