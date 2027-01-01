import Foundation
import ProjectModel

/// The words of this book that are spelled right whatever a dictionary says: its names, and what the author said to ignore.
/// The one place to ask, for every page and every note. Which forms of them are right is the rule of `OwnWords`.
@MainActor
public final class KnownWords {
    public enum Change: Sendable {
        /// The book was read again.
        case names
        /// The author said so, or took it back. They are looking at the word.
        case ignored
    }

    /// The names in the book, as whoever reads it finds them.
    public var names: Set<String> = [] {
        didSet { if names != oldValue { changed(.names) } }
    }

    /// What the book says to ignore. The book's file has it (`Project.wordsSpelledRight`), and this only follows.
    public internal(set) var ignored: Set<String> = [] {
        didSet { if ignored != oldValue { changed(.ignored) } }
    }

    private var ownNames = OwnWords([]), ownIgnored = OwnWords([])
    private var observers: [(owner: () -> AnyObject?, tell: (Change) -> Void)] = []

    public init() {}

    /// Every one of them word by word, without their forms.
    public var words: Set<String> { ownNames.words.union(ownIgnored.words) }

    public func contains(_ word: String) -> Bool { ownNames.contains(word) || ownIgnored.contains(word) }

    /// Whether a word is right only because the author said so, and would be a mistake again without that.
    public func isOnlyIgnored(_ word: String) -> Bool { ownIgnored.contains(word) && !ownNames.contains(word) }

    /// Calls back for as long as the owner lives.
    public func observe(_ owner: AnyObject, _ tell: @escaping (Change) -> Void) {
        observers.append(({ [weak owner] in owner }, tell))
    }

    private func changed(_ change: Change) {
        switch change {
        case .names: ownNames = OwnWords(names)
        case .ignored: ownIgnored = OwnWords(ignored)
        }
        observers.removeAll { $0.owner() == nil }
        for observer in observers { observer.tell(change) }
    }
}

extension ProjectSession {
    /// The author told the spelling check to ignore these words. It is kept in the book, and one undo takes it back.
    public func ignoreSpelling(of words: some Sequence<String>, at place: Place? = nil) throws {
        try change("Ignore spelling", at: place) { project, ids in
            for word in words { project.setSpelledRight(word, ids: &ids) }
            return place
        }
    }

    /// The same word, in any of its forms, is checked again like any other.
    public func stopIgnoringSpelling(of word: String, at place: Place? = nil) throws {
        try change("Stop ignoring spelling", at: place) { project, _ in
            project.takeBackSpelledRight(word)
            return place
        }
    }
}
