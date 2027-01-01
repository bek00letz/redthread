import Foundation
import ProjectFile
import ProjectModel
import Synchronization

/// Why a version could not be saved, read or brought back. Whatever was about to change did not change.
public enum VersionFailure: Error, Hashable, Sendable {
    /// The project can only be read: a newer version made it, or it is damaged.
    case readOnly
    case fileIsGone
    case driveIsAway
    /// Another Mac or app saved the file meanwhile.
    case changedElsewhere
    case diskIsFull
    case notAllowed
    /// The author kept writing while the version was being saved, so it never held what was there.
    case keptChanging
    /// The words that were to change read otherwise by now.
    case textChanged
    case notSaved(String)
    /// Parts of the version are damaged. Bringing it back whole would lose what is in them.
    case damaged([SectionID])
    /// The section is not in this version, or cannot be read there.
    case noSuchSection
    /// It isn't certain that nothing else needs a picture.
    case pictures(PictureDoubt)
    /// Whoever asked took it back in time. They know, so nobody has to be told.
    case cancelled

    /// The one way from any error to what the author is told.
    ///
    /// It stays a function of its own. Swift 6.4.2 crashes in an optimised build when this cast is written into the
    /// `catch` of an async closure that calls something with `throws(VersionFailure)`.
    /// - Parameter file: the project's file, if its drive could be away.
    @inline(never)
    public init(_ error: any Error, file: URL? = nil) {
        if let failure = error as? VersionFailure {
            self = failure
            return
        }
        if error is CancellationError {
            self = .cancelled
            return
        }
        if let doubt = error as? PictureDoubt {
            self = .pictures(doubt)
            return
        }
        if error as? EditError == .textChanged {
            self = .textChanged
            return
        }
        switch error as? PackageError {
        case .readOnly?: self = .readOnly
        case .fileIsGone?, .neverSaved?: self = file.map(Drive.isAway) == true ? .driveIsAway : .fileIsGone
        case .changedOnDisk?: self = .changedElsewhere
        case .some, nil:
            if Drive.isFull(error) {
                self = .diskIsFull
            } else if file.map(Drive.isAway) == true {
                self = .driveIsAway
            } else if Drive.isRefused(error) {
                self = .notAllowed
            } else {
                self = .notSaved(String(describing: error))
            }
        }
    }
}

public struct SavedVersion: Hashable, Sendable, Identifiable {
    public let version: ProjectVersion
    /// Nil if part of it cannot be read.
    public let words: Int?

    public var id: VersionID { version.id }
    public var name: String { version.name.string }
    public var date: Date { version.created }
    /// What made it: the author, or the app before a change.
    public var reason: ProjectVersion.Reason { version.reason }
}

public struct VersionList: Hashable, Sendable {
    /// Newest first.
    public let versions: [SavedVersion]
    /// Versions whose own entry is damaged, so that not even their name is known.
    public let unreadable: Int
}

/// A version as it was, only to look at.
public struct VersionContents: Sendable {
    public let version: ProjectVersion
    public let project: Project
    /// What cannot be read of it.
    public let damaged: [SectionID]
    /// False if any part is damaged. Its sections can then still be brought back one by one.
    public let isWhole: Bool
}

/// A version is saved when it can be read back from the project's own file. For a project without a name that is
/// the file among the app's own; giving it a name takes its versions along. The journal does not count, because it
/// holds no versions. If the file cannot be written, for example because its drive is away, there is no version,
/// and nothing that needs one happens.
extension ProjectSession {
    /// Saves the whole project as it is now, under a name. When this returns, the version is on disk.
    @discardableResult
    public func saveVersion(
        named name: String, reason: ProjectVersion.Reason = .author, at date: Date = .now
    ) async throws(VersionFailure) -> ProjectVersion {
        try await keepVersion(name, reason, date).version
    }

    private func keepVersion(
        _ name: String, _ reason: ProjectVersion.Reason, _ date: Date
    ) async throws(VersionFailure) -> (version: ProjectVersion, project: Project) {
        guard isEditable else { throw .readOnly }
        if Task.isCancelled { throw .cancelled }
        var copy = await snapshot(), ids = IdentityMaker()
        let version = copy.keepVersion(named: ExactString(name), reason: reason, at: date, ids: &ids)
        let wish = Wish()
        copy.isStillWanted = { wish.holds }
        // The version is only on the copy until it is saved, so a failure leaves no trace of it here. Neither does a wish
        // that ends before the new file takes the place of the old one.
        do {
            try await withTaskCancellationHandler { try await save(copy) } onCancel: { wish.end() }
        } catch { throw VersionFailure(error, file: package.location) }
        let package = self.package, kept = copy.project
        let isThere = await Background.run {
            let read = package.project(in: version)
            return read.project == kept && !read.notices.contains { $0.kind == .damaged }
        }
        guard isThere else { throw .notSaved("The version did not read back") }
        return (version, kept)
    }

    /// The one way to change much of a project at once: a rename, an import, a replacement everywhere, a restore.
    /// The project is saved as a version first. If that fails nothing changes. The change is one undo.
    ///
    /// Whoever asks can take it back until the change is made, by cancelling the task they ask in. Then nothing changes, and
    /// this throws `VersionFailure.cancelled`. A save that is under way ends without a trace. Only a version that was in the
    /// file already stays there.
    /// - Parameters:
    ///   - name: what Undo calls it.
    ///   - version: what the version from before is called.
    @discardableResult
    public func largeChange(
        _ name: String, keeping version: String, reason: ProjectVersion.Reason = .beforeChange,
        at place: Place? = nil, _ body: (inout Project, inout IdentityMaker) throws -> Place?
    ) async throws -> ProjectVersion {
        for _ in 0..<3 {
            let kept = try await keepVersion(version, reason, .now)
            finishComposing()
            // Written while the version was being saved? Then it lacks those words, and another one is needed.
            guard kept.project == project else { continue }
            if Task.isCancelled { throw VersionFailure.cancelled }
            endRun()
            try change(name, at: place, body)
            return kept.version
        }
        throw VersionFailure.keptChanging
    }

    // MARK: Looking

    /// Every version in the file.
    public func versions() async throws(VersionFailure) -> VersionList {
        let package = try await packageOnDisk()
        return await Background.run {
            let (versions, notices) = package.versions()
            let words = package.wordCounts(in: versions)
            return VersionList(
                versions: versions.reversed().map { SavedVersion(version: $0, words: words[$0.id]) }, unreadable: notices.count
            )
        }
    }

    /// Reads a version without changing anything.
    public func contents(of version: ProjectVersion) async throws(VersionFailure) -> VersionContents {
        let package = try await packageOnDisk()
        return await Background.run {
            let (project, notices) = package.project(in: version)
            let isWhole = !notices.contains { $0.kind == .damaged }
            // A chapter that was already unreadable when the version was made is a gap, not damage to the version.
            let damaged = isWhole ? [] : project.outline.all.filter { project.sections[$0] == nil }
            return VersionContents(version: version, project: project, damaged: damaged, isWhole: isWhole)
        }
    }

    /// What has changed since a version was made.
    public func changes(since old: VersionContents) async -> ProjectDifference {
        let now = project
        return await Background.run { ProjectDifference(from: old.project, to: now) }
    }

    /// Without this a file that is away would look like one whose versions are all damaged.
    private func packageOnDisk() async throws(VersionFailure) -> ProjectPackage {
        let package = self.package
        guard let url = package.location else { return package }
        let isThere = await Background.run { FileManager.default.fileExists(atPath: url.path) }
        if !isThere { throw VersionFailure(PackageError.fileIsGone, file: url) }
        return package
    }

    // MARK: Going back

    /// Brings a whole version back. What is here now is saved as a version first, named `keeping`.
    /// - Returns: that version, or nil if the project is already exactly like the old one.
    @discardableResult
    public func restore(_ old: VersionContents, undoName: String, keeping: String) async throws -> ProjectVersion? {
        guard old.isWhole else { throw VersionFailure.damaged(old.damaged) }
        return try await goBack(undoName, keeping, isWhole: true) { project, _ in project.goBack(to: old.project, asIn: old.version) }
    }

    /// Brings one section back and leaves everything else as it is. `Project.restoreSection` says how.
    @discardableResult
    public func restore(
        _ section: SectionID, from old: VersionContents, undoName: String, keeping: String
    ) async throws -> ProjectVersion? {
        guard old.project.sections[section] != nil else { throw VersionFailure.noSuchSection }
        return try await goBack(undoName, keeping) { project, ids in
            try project.restoreSection(section, from: old.project, ids: &ids)
        }
    }

    private func goBack(
        _ name: String, _ keeping: String, isWhole: Bool = false, _ body: (inout Project, inout IdentityMaker) throws -> Void
    ) async throws -> ProjectVersion? {
        guard isEditable else { throw VersionFailure.readOnly }
        var trial = project, ids = IdentityMaker()
        try body(&trial, &ids)
        if trial == project { return nil }
        // Before a word of it is here, so that nothing of it goes anywhere on the yes for the other text.
        if isWhole { bookFile.renew() }
        var before = trial
        let kept = try await largeChange(name, keeping: keeping, reason: .beforeRestore) { project, ids in
            before = project
            try body(&project, &ids)
            return nil
        }
        keepWhatIsHere(broughtBackIn: before)
        await flush()
        return kept
    }
}

/// Whether something is still wanted. It is asked for on the main thread, and the save looks from its own.
private final class Wish: Sendable {
    private let isOver = Atomic(false)

    var holds: Bool { !isOver.load(ordering: .acquiring) }
    func end() { isOver.store(true, ordering: .releasing) }
}
