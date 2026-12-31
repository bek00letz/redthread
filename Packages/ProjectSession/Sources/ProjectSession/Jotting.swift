import ProjectModel

/// A plain text of the author's that is about the book and not in it. Wherever it is kept, it is shown and written in the
/// same way.
public enum Jotting: Hashable, Sendable {
    /// "In my head" of a scene, or of text outside every scene.
    case head(NoteOwner)
    /// What the book's file has about a person or a place.
    case item(ItemID)
    /// A note on the pinboard.
    case pin(PinID)
    /// A note that isn't there yet. Its first letter pins it, so an empty one never exists.
    case newPin(PinPlace, belongingTo: [Subject] = [])
}

extension ProjectSession {
    /// Nil if there is no such note, or no longer.
    public func words(of jotting: Jotting) -> ExactString? {
        switch jotting {
        case .head(let owner): project.note(of: owner)
        case .item(let id): project.item(id)?.note
        case .pin(let id): if case .note(let words) = project.board?.pin(id)?.shows { words } else { nil }
        case .newPin: ""
        }
    }

    /// Every letter is kept at once, and what is written in one go is one undo.
    /// - Parameters: as in `setNote`, and `prepare` as in `writePin`.
    /// - Returns: the note these words are in now. For a new one it is the one that was just pinned.
    @discardableResult
    public func write(
        _ words: String, in jotting: Jotting, _ name: String = "Note", typed: (start: Int, end: Int)? = nil, continues: Bool = false,
        isWordEnd: Bool = false, at place: Place?, after prepare: (() throws -> Void)? = nil
    ) throws -> Jotting {
        switch jotting {
        case .head(let owner):
            try setNote(words, of: owner, name, typed: typed, continues: continues, isWordEnd: isWordEnd, at: place)
        case .item(let id):
            let run = typed.map { Run(.describing(id), in: nil, from: $0.start, to: $0.end, continues: continues, isWordEnd: isWordEnd) }
            try change(name, run: run) { project, _ in
                try project.updateItem(id) { $0.note = ExactString(words) }
                return nil
            }
        case .pin(let id):
            try writePin(id, words, name, typed: typed, continues: continues, isWordEnd: isWordEnd)
        case .newPin(let at, let subjects):
            if let pin = try writePin(nil, words, newAt: at, belongingTo: subjects, name, typed: typed, continues: continues, isWordEnd: isWordEnd, after: prepare) { return .pin(pin) }
        }
        return jotting
    }
}
