import ProjectModel

extension ProjectSession {
    /// Takes over what the author arranged on a copy: one undo, a version from before, and nothing of it counts as
    /// written. The copy has every word the project had when it was made, so this may only follow if nobody wrote since.
    /// - Parameters:
    ///   - base: the project as it was when the copy was made.
    ///   - place: where the author is. Undo brings them back there.
    /// - Returns: where those words are now.
    @discardableResult
    public func adopt(
        _ arranged: Project, insteadOf base: Project, name: String, keeping version: String, at place: Place? = nil
    ) async throws -> Place? {
        guard isEditable else { throw VersionFailure.readOnly }
        guard project == base, arranged.id == base.id else { throw VersionFailure.keptChanging }
        if arranged == base { return place }
        let after = place.map { Self.follow($0, from: base, to: arranged) }
        _ = try await largeChange(name, keeping: version, at: place) { project, _ in
            // Saving the version took a moment.
            guard project == base else { throw VersionFailure.keptChanging }
            project = arranged
            return after
        }
        return after
    }
}
