import Foundation
import ProjectFile
import ProjectModel

/// An older version beside what is there now, ready to be looked at chapter by chapter.
public struct ComparedVersion: Sendable {
    public struct Chapter: Hashable, Sendable, Identifiable {
        public let id: SectionID
        /// "Chapter 3 · Low water", as it is called now, or as it was called if it is gone.
        public let name: String
        /// What changed since, in words. Nil if nothing did.
        public let changes: String?
        /// The version has it, it can be read there, and it differs from what is here now.
        public let canBeBroughtBack: Bool
    }

    public let contents: VersionContents
    /// What it was compared with.
    public let now: Project
    public let difference: ProjectDifference
    /// In reading order. A chapter that is only in one of the two is there as well.
    public let chapters: [Chapter]

    init(_ contents: VersionContents, now: Project) {
        self.contents = contents
        self.now = now
        let old = contents.project, difference = ProjectDifference(from: old, to: now)
        self.difference = difference
        let changed = Dictionary(uniqueKeysWithValues: difference.sections.map { ($0.id, $0) })
        let newNames = SectionNames.all(in: now), oldNames = SectionNames.all(in: old)
        chapters = ProjectDifference.merged(old.outline.all, now.outline.all).map { id in
            let title = SectionNames.line((now.sections[id] ?? old.sections[id])?.title.string ?? "")
            let name = newNames[id] ?? oldNames[id] ?? "Can’t be read"
            return Chapter(
                id: id, name: title.isEmpty ? name : "\(name) · \(title)", changes: changed[id]?.words,
                canBeBroughtBack: old.sections[id] != nil && changed[id] != nil
            )
        }
    }

    public func chapter(_ id: SectionID) -> Chapter? { chapters.first { $0.id == id } }

    /// The chapter with every change in it. Nil if neither state can be read.
    public func marked(_ id: SectionID) async -> MarkedSection? {
        let old = contents.project.sections[id], new = now.sections[id]
        let before = contents.project, now = self.now
        return await Background.run {
            MarkedSection(from: old, to: new, notesBefore: (before.noteCount(before: id), now.noteCount(before: id)))
        }
    }
}

extension Project {
    /// How many footnotes the book has before a section, in the order it is read.
    func noteCount(before id: SectionID) -> Int {
        outline.all.prefix { $0 != id }.reduce(0) { $0 + (sections[$1]?.noteCount ?? 0) }
    }
}

extension ProjectSession {
    /// Reads a version and compares it with what is here now. Changes nothing.
    public func compare(with version: ProjectVersion) async throws(VersionFailure) -> ComparedVersion {
        let contents = try await contents(of: version)
        return await compare(with: contents)
    }

    /// The same version again, after something here changed.
    public func compare(with contents: VersionContents) async -> ComparedVersion {
        let now = project
        return await Background.run { ComparedVersion(contents, now: now) }
    }
}
