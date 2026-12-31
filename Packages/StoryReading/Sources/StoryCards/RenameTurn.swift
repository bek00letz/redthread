import ProjectSession

/// The change a list asked for, for as long as it is being made. A version is saved first, and meanwhile the author may close
/// the list or open one for somebody else. That takes the change back, unless it is made by then.
@MainActor
public final class RenameTurn {
    public enum End {
        /// The project has the new name. A list that was opened meanwhile is about somebody else, and stays.
        case made(isListOver: Bool)
        /// Nothing changed. Nobody is told if they took it back themselves.
        case failed(VersionFailure)
    }

    private var task: Task<Void, Never>?
    public var isUnderWay: Bool { task != nil }

    public init() {}

    public func start(_ list: RenameList, in session: ProjectSession, keeping version: String, _ end: @escaping (End) -> Void) {
        guard !isUnderWay else { return }
        task = Task {
            var problem: VersionFailure?
            do { try await session.rename(list, undoName: "Rename everywhere", keeping: version) } catch { problem = VersionFailure(error) }
            // Otherwise the list is closed, or somebody else's, and so may be the next change.
            let isOurs = !Task.isCancelled
            if isOurs { task = nil }
            if let problem { if isOurs { end(.failed(problem)) } } else { end(.made(isListOver: isOurs)) }
        }
    }

    /// - Returns: false if nothing was being made.
    @discardableResult
    public func takeBack() -> Bool {
        guard let task else { return false }
        task.cancel()
        self.task = nil
        return true
    }
}
