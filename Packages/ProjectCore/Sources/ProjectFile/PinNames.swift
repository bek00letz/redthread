import ProjectModel

extension ProjectPackage {
    /// The project after a change, where whoever is gone since has left the last name on their card on the pinboard.
    ///
    /// Not where another board is still to come. The author did nothing to the one here, so that must not make them decide
    /// between the two.
    public func namingGone(in changed: Project, since previous: Project) -> Project {
        var named = changed
        named.keepNamesOfGone(since: previous)
        return named.board == changed.board || awaited.contains(PartPath.board) ? changed : named
    }
}
