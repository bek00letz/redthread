import Foundation
import ProjectFile
import ProjectModel

extension VersionFailure {
    /// What was being done when it went wrong.
    public enum Attempt: Hashable, Sendable {
        case saving, looking
        /// A chapter by its name, or nil for the whole project.
        case bringingBack(String?)
        /// Words that were found.
        case replacing, removing
        /// Somebody or somewhere, everywhere.
        case renaming
        /// The chapters and scenes, as they were arranged on a copy.
        case arranging
        /// Pictures that only the file still has.
        case lookingAtPictures, removingPictures(Int)
        /// What is here, instead of waiting for a newer part.
        case keeping
    }

    /// Whatever was about to change did not change, and the words say so wherever the author could wonder.
    public func words(_ attempt: Attempt, app: String) -> Explanation {
        let title = switch attempt {
        case .saving: "The version wasn’t saved"
        case .looking: "The versions can’t be shown"
        case .bringingBack(let name?): "\(Quoted.name(name)) wasn’t brought back"
        case .bringingBack(nil): "The version wasn’t brought back"
        case .replacing: "The words weren’t replaced"
        case .renaming: "The name wasn’t changed"
        case .removing: "The words weren’t removed"
        case .arranging: "The chapters and scenes weren’t changed"
        case .lookingAtPictures: "The pictures in the file can’t be looked at"
        case .removingPictures(1): "The picture wasn’t removed"
        case .removingPictures: "The pictures weren’t removed"
        case .keeping: "The project couldn’t be saved"
        }
        // Bringing back starts with a version of what is there now. That is usually what failed.
        let calm = switch attempt {
        case .saving: "Your writing is safe in \(app)."
        case .looking: "Nothing is lost. Your writing is still here."
        case .bringingBack: "Nothing was changed."
        case .replacing, .renaming, .removing, .lookingAtPictures, .removingPictures, .keeping: "Nothing was changed."
        case .arranging: "Your book is as it was."
        }
        let advice = switch self {
        case .readOnly: "This project can only be read here. The bar above the page says why."
        case .fileIsGone: "The project’s file isn’t where it was. Put it back, or save the project again, and try once more."
        case .driveIsAway: "The drive with the project isn’t connected. Connect it and try again."
        case .changedElsewhere: "Another Mac or app changed the file in the meantime. Save a copy of the project first, then try again."
        case .diskIsFull: "The disk is full. Make some room and try again."
        case .notAllowed: "The Mac doesn’t allow changes to the file. Check in the Finder that it isn’t locked."
        case .keptChanging where attempt == .arranging: "The text changed in the meantime. Look it over again to change them."
        case .keptChanging: "The text kept changing while it was being saved. Pause for a moment, then try again."
        case .textChanged: "The text changed in the meantime. Look at what is found now, then try again."
        case .notSaved: "The file couldn’t be written. Try again in a moment, or save the project somewhere else."
        case .damaged(let parts):
            parts.count == 1
                ? "One chapter of this version can’t be read, and it would be lost. You can bring back the others one by one."
                : parts.isEmpty
                    ? "Part of this version can’t be read, and it would be lost. You can bring back its chapters one by one."
                    : "\(parts.count) chapters of this version can’t be read, and they would be lost. You can bring back the others one by one."
        case .noSuchSection: "It isn’t in this version, or it can’t be read there."
        case .pictures(let doubt): doubt.advice
        case .cancelled: "It was stopped before anything changed."
        }
        return Explanation(title, "\(calm) \(advice)")
    }
}

extension PictureDoubt {
    fileprivate var advice: String {
        switch self {
        case .heldUp: "The project can’t be saved right now, because a newer one of a part may be on its way. Choose “Keep what is here” above the page, then try again."
        case .unreadable: "Something in the file can’t be read, and it may use the picture. So every picture stays."
        case .inConflict: "iCloud has two versions of this file. Choose the one to keep in the Finder, then try again."
        case .newerFormat: "A newer version of the app saved this file, and it may use the picture. Update the app on this Mac, then try again."
        case .isShown: "The book still shows the picture."
        case .isWaitedFor: "Unsaved writing that waits on this Mac still needs the picture. Open it from the library first."
        case .notAsked: "It isn’t certain that nothing else needs the picture. Try again in a moment."
        }
    }
}

extension SavedVersion {
    /// A version always has something to be called by.
    public var shownName: String {
        let name = SectionNames.line(name)
        if !name.isEmpty { return name }
        return switch reason {
        case .author: "Saved version"
        case .beforeRestore: "Before bringing something back"
        case .beforeChange: "Before a large change"
        case .replaced: "What was in the file before"
        default: "Version"
        }
    }

    /// The day, the time and the words. Nothing is made up when a part cannot be read.
    public func facts(now: Date = .now) -> String {
        let when = LibraryProject.words(for: date, now: now)
        guard let words else { return "\(when) · Part of it can’t be read" }
        return "\(when) · \(words == 1 ? "1 word" : "\(words.formatted()) words")"
    }
}

extension ProjectDifference.Section {
    /// What to call it in a list of chapters.
    public var name: String { (after ?? before)?.full ?? "" }

    /// Everything that changed since the older state, in one line. The most telling comes first.
    public var words: String {
        let parts = Change.allInOrder.filter(changes.contains).map { change -> String in
            switch change {
            case .added: "written since"
            case .removed: "not in the project any more"
            case .unreadable: "can’t be compared, because one of the two can’t be read"
            case .text: "the text changed"
            case .renamed:
                if let before, !before.title.isEmpty { "was called \(Quoted.name(before.title))" } else { "had no title" }
            case .moved:
                if let before, before.name != after?.name { "moved, was \(before.name)" } else { "moved" }
            case .notes: "other notes"
            case .label: "another label"
            case .target: "another word target"
            case .details: "other details"
            }
        }
        let line = parts.joined(separator: ", ")
        return line.prefix(1).uppercased() + line.dropFirst()
    }
}

extension ProjectDifference.Section.Change {
    static let allInOrder: [Self] = [.added, .removed, .unreadable, .text, .renamed, .moved, .notes, .label, .target, .details]
}

extension ProjectDifference {
    /// What changed about the whole project, or nil if nothing did.
    public var projectWords: String? {
        let parts = Detail.allInOrder.filter(project.contains).map { detail in
            switch detail {
            case .title: "the title"
            case .author: "the author’s name"
            case .language: "the language"
            case .form: "the kind of book"
            case .labels: "the list of labels"
            case .targets: "the word targets"
            case .pages: "the pages for printing"
            case .story: "the notes about the story"
            case .other: "other details"
            }
        }
        return parts.isEmpty ? nil : "Also different: \(parts.formatted(.list(type: .and)))."
    }
}

extension ProjectDifference.Detail {
    static let allInOrder: [Self] = [.title, .author, .form, .language, .labels, .targets, .pages, .story, .other]
}

extension MarkedSection.Mark {
    /// For VoiceOver, and wherever colour alone would have to say it.
    public var word: String {
        switch self {
        case .cut: "cut"
        case .added: "added"
        }
    }
}
