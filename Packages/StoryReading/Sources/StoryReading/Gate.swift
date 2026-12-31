import Synchronization

/// Whether anything may still go to a model that waits for the author. A question can stand in line for minutes, so the author's
/// last word is asked for right before it goes, and not when it was put together.
final class Gate: Sendable {
    private let state: Atomic<Bool>
    init(isOpen: Bool = true) { state = Atomic(isOpen) }

    var isOpen: Bool { state.load(ordering: .acquiring) }
    func set(isOpen: Bool) { state.store(isOpen, ordering: .releasing) }
}
