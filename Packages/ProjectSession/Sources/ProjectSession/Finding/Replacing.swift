import Foundation
import ProjectFile
import ProjectModel

extension ProjectSession {
    /// Replaces everything in a plan as one undo, after saving a version. Nothing changes if any of the paragraphs in it
    /// reads otherwise by then: the author would get something the list never showed.
    /// - Parameters:
    ///   - name: what Undo calls it.
    ///   - version: what the version from before is called.
    /// - Returns: nil if there was nothing to replace.
    @discardableResult
    public func replaceAll(_ plan: ReplacePlan, undoName name: String, keeping version: String) async throws -> ProjectVersion? {
        guard isEditable else { throw VersionFailure.readOnly }
        let changes = plan.changes
        if changes.isEmpty { return nil }
        // A version for something that can't be done would only be in the way.
        var trial = project
        try trial.rename(changes)
        let kept = try await largeChange(name, keeping: version) { project, _ in
            try project.rename(changes)
            return nil
        }
        await flush()
        return kept
    }

    /// Replaces one place with what the plan says, the way typing over it would.
    public func replace(_ match: FindMatch, in plan: ReplacePlan, undoName name: String, at place: Place? = nil) throws {
        guard isEditable else { throw VersionFailure.readOnly }
        let part = Project.NameChange.Part(match.range, ExactString(plan.newWords(for: match)))
        endRun()
        try change(name, at: place) { project, _ in
            try project.rename([.init(match.text.place, was: match.text.text, parts: [part])])
            guard let place, case .block(let block) = match.text.place, match.text.kind == .words,
                  let start = project.sections[place.section]?.position(of: block) else { return place }
            let low = start + match.range.lowerBound
            return Place(section: place.section, range: low..<(low + part.new.string.utf16.count))
        }
    }
}
