import Foundation

/// The names in this book, for whoever checks spelling. Nobody marks them as wrong.
@MainActor
public final class KnownNames {
    /// Every way a name is written, with its possessives, as whoever reads the book finds them.
    public var words: Set<String> = [] {
        didSet {
            guard words != oldValue else { return }
            // Spelling is checked word by word.
            single = words.reduce(into: words) { all, name in all.formUnion(name.split(whereSeparator: \.isWhitespace).map(String.init)) }
            observers.removeAll { $0.owner() == nil }
            for observer in observers { observer.tell() }
        }
    }

    private var single: Set<String> = []
    private var observers: [(owner: () -> AnyObject?, tell: () -> Void)] = []

    public init() {}

    public func contains(_ word: String) -> Bool { single.contains(word) }

    /// Calls back for as long as the owner lives.
    public func observe(_ owner: AnyObject, _ tell: @escaping () -> Void) {
        observers.append(({ [weak owner] in owner }, tell))
    }
}
