/// Whose note the author is writing: that of a scene, or of a section where it has text outside every scene, such as an
/// essay or a dedication.
public enum NoteOwner: Hashable, Sendable {
    case scene(SceneID)
    case section(SectionID)
}

// "In my head" is one text for the author, whatever the file keeps. Scenes and sections can be joined, and what was in the
// joined ones stays with them in the file (docs/FORMAT.md). It is shown below the own note, and becomes part of it with the
// first change. So nothing the author wrote is ever out of sight.

extension ProjectSection {
    /// Whose note belongs to the text of a scene, or to the text before the first one.
    public func noteOwner(at scene: SceneID?) -> NoteOwner? {
        if let scene { return scenes.contains { $0.id == scene } ? .scene(scene) : nil }
        return opening.isEmpty ? nil : .section(id)
    }

    /// What the author wrote for a scene, or for the section's own text. Nil if it isn't in this section.
    public func note(of owner: NoteOwner) -> ExactString? {
        switch owner {
        case .section(let id): id == self.id && !opening.isEmpty ? Self.together(ownNotes) : nil
        case .scene(let id):
            scenes.first { $0.id == id }.map { scene in
                Self.together((takesOwnNotes(id) ? ownNotes : []) + scene.header.allRecords.map(\.note))
            }
        }
    }

    /// The notes about the section itself, and those of what was joined into it.
    private var ownNotes: [ExactString] {
        [header.note] + header.absorbedScenes.map(\.note) + header.absorbedSections.map(\.note)
    }

    /// Without text of its own a section has no place where its note could be seen, so its first scene shows it. That is
    /// also the rule for the holder of a scene without a home.
    private func takesOwnNotes(_ id: SceneID) -> Bool { opening.isEmpty && scenes.first?.id == id }

    private static func together(_ notes: [ExactString]) -> ExactString {
        var kept: [ExactString] = []
        for note in notes where !note.isEmpty && !kept.contains(note) { kept.append(note) }
        return kept.count == 1 ? kept[0] : ExactString(kept.map(\.string).joined(separator: "\n\n"))
    }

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
