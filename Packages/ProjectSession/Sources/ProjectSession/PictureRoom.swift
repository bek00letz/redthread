import Foundation
import ProjectFile
import ProjectModel

/// Where a picture is shown.
public struct PictureUse: Hashable, Sendable {
    public let timesInBook: Int
    public let versions: Int
}

/// Taking pictures out of the file for good, because the author chose to. Which may go is decided by the save itself
/// (`ProjectPackage.removePictures`). What nothing uses any more goes there too, without anyone asking.
extension ProjectSession {
    /// The pictures in the file that the book does not show, largest first.
    public func sparePictures() async throws(VersionFailure) -> [SparePicture] {
        let journal = journalFolder
        return try await look { [folders] package in
            try package.sparePictures(needs: JournalClaims.pictures(of: package.project.id, besides: journal, in: folders))
        }
    }

    public func use(of picture: AssetName) async throws(VersionFailure) -> PictureUse {
        try await look { package in
            PictureUse(timesInBook: package.project.count(of: picture), versions: try package.versions(showing: picture).count)
        }
    }

    private func look<Found: Sendable>(
        _ body: @escaping @Sendable (ProjectPackage) throws -> Found
    ) async throws(VersionFailure) -> Found {
        let package = self.package
        let result = await Background.run { Result { try body(package) } }
        do { return try result.get() } catch { throw VersionFailure(error, file: package.location) }
    }

    /// Takes pictures out of the book and out of every version, and saves. When this returns, they are gone from the file.
    /// Undo then brings back their places and captions, not the pictures. If it throws, all of them are still there.
    /// - Parameter fromBook: false if the author was only asked about older versions. A picture the book shows again by
    ///   then is refused, and none goes.
    public func removePictures(_ names: Set<AssetName>, fromBook: Bool) async throws(VersionFailure) {
        guard isEditable else { throw .readOnly }
        finishComposing()
        let before = project
        var step: UUID?
        if fromBook, !names.isDisjoint(with: before.pictures) {
            endRun()
            do {
                try change(names.count == 1 ? "Remove picture" : "Remove pictures") { project, ids in
                    for name in names { try project.removePicture(name, ids: &ids) }
                    return nil
                }
            } catch { throw VersionFailure(error, file: package.location) }
            step = history.past.last?.id
        }
        var copy = await snapshot()
        copy.removePictures(names)
        do { try await save(copy) } catch {
            takeBack(to: before, ifLatest: step)
            throw VersionFailure(error, file: package.location)
        }
    }
}

// MARK: - Words

extension PictureUse {
    /// What is asked before a picture is removed everywhere.
    public var question: Explanation {
        var words: [String] = []
        if timesInBook > 1 { words.append("It’s in the book \(timesInBook) times, and goes from all of these places.") }
        let older = switch versions {
        case 0: "No older version has it."
        case 1: "One older version has it too. That version keeps the caption and shows a note in its place."
        default: "\(versions) older versions have it too. They keep the caption and show a note in its place."
        }
        words.append(older)
        words.append("This can’t be undone.")
        return Explanation("Remove this picture from all versions?", words.joined(separator: " "))
    }
}

extension SparePicture {
    private var names: [String] { versions.map { SavedVersion(version: $0, words: nil).shownName } }

    /// Which versions show it, short enough for one line.
    public var versionWords: String {
        switch names.count {
        case 0: "In no older version"
        case 1, 2: names.formatted(.list(type: .and))
        default: "\(names[0]) and \(names.count - 1) more"
        }
    }

    /// All of them, with their days.
    public func allVersions(now: Date = .now) -> String {
        zip(names, versions).map { "\($0) · \(LibraryProject.words(for: $1.created, now: now))" }.joined(separator: "\n")
    }
}

extension [SparePicture] {
    public var bytes: Int { reduce(0) { $0 + $1.bytes } }

    /// Says it plainly when there is nothing to gain.
    public static var nothing: Explanation {
        Explanation("There is no space to free up", "Every picture in the project’s file is in the book as it is now.")
    }
}
