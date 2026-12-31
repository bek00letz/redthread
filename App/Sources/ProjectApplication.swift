import AppKit
import Synchronization

/// Quitting never asks anything. Every project is saved where it belongs, named or not, and is back next time.
@objc(ProjectApplication)
final class ProjectApplication: NSApplication {
    private nonisolated static let asking = Atomic(false)
    /// AppKit is looking for something to ask about before it quits. It would ask about each project without a name,
    /// and there is nothing to ask: `AppDelegate` makes sure that none of them is lost, or refuses to quit. For that
    /// moment no project says that it was edited. What is true of them stays as it is, because AppKit can also decide
    /// not to quit, for example when a sheet is open.
    nonisolated static var isLookingForQuestions: Bool { asking.load(ordering: .relaxed) }

    override func terminate(_ sender: Any?) {
        Self.asking.store(true, ordering: .relaxed)
        super.terminate(sender)
        Self.asking.store(false, ordering: .relaxed)
    }
}
