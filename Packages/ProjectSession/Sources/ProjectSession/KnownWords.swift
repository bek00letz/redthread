import Foundation
import ProjectModel

/// The words of this book that are spelled right whatever a dictionary says, for whoever checks spelling.
@MainActor
public final class KnownWords {
    /// The names in the book, as whoever reads it finds them. Their forms come by themselves (`OwnWords`).
    public var names: Set<String> = [] {
        didSet {
            guard names != oldValue else { return }
            all = OwnWords(names)
            observers.removeAll { $0.owner() == nil }
            for observer in observers { observer.tell() }
        }
    }

    private var all = OwnWords([])
    private var observers: [(owner: () -> AnyObject?, tell: () -> Void)] = []

    public init() {}

    public func contains(_ word: String) -> Bool { all.contains(word) }

    /// Calls back for as long as the owner lives.
    public func observe(_ owner: AnyObject, _ tell: @escaping () -> Void) {
        observers.append(({ [weak owner] in owner }, tell))
    }
}
