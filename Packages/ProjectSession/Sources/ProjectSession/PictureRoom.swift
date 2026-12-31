import Foundation
import ProjectFile
import ProjectModel
import Synchronization

/// Where a picture is shown.
public struct PictureUse: Hashable, Sendable {
    public let timesInBook: Int
    public let versions: Int
    /// Another part of the project may still arrive and show it.
    public var mayBeInLatePart = false
}

/// Taking pictures out of the file for good, because the author chose to. Which may go is decided by the save itself
/// (`ProjectPackage.removePictures`). What nothing uses any more goes there too, without anyone asking.
extension ProjectSession {
    /// The pictures in the file that the book does not show, largest first.
    public func sparePictures() async throws(VersionFailure) -> [SparePicture] {
        let journal = journalFolder
        return try await look { [folders, history] package in
            var needs = try JournalClaims.pictures(of: package.project.id, besides: journal, in: folders)
            needs.own.formUnion(history.pictures.map(\.fingerprint))
            return try package.sparePictures(needs: needs)
        }
    }

    public func use(of picture: AssetName) async throws(VersionFailure) -> PictureUse {
        try await look { package in
            let found = try package.versions(showing: picture)
            return PictureUse(
                timesInBook: package.project.count(of: picture), versions: found.versions.count, mayBeInLatePart: found.mayBeInLatePart
            )
        }
    }

    private func look<Found: Sendable>(
        _ body: @escaping @Sendable (ProjectPackage) throws -> Found
    ) async throws(VersionFailure) -> Found {
        let package = self.package
        let result = await Background.run { Result { try body(package) } }
        do { return try result.get() } catch { throw VersionFailure(error, file: package.location) }
    }

    /// Takes pictures out of the file, out of every version and out of the book. When this returns, they are gone. Undo then
    /// brings back their places and captions, not the pictures.
    ///
    /// The file comes first. The open book lets go of them only once that is saved, so if this throws, nothing was changed:
    /// not the text, whatever the author typed meanwhile, and no step of Undo or Redo.
    /// - Parameter fromBook: false if the author was only asked about older versions. A picture the book shows again by
    ///   then is refused, and none goes.
    public func removePictures(_ names: Set<AssetName>, fromBook: Bool) async throws(VersionFailure) {
        guard isEditable else { throw .readOnly }
        func remove(_ names: Set<AssetName>, from project: inout Project, _ ids: inout IdentityMaker) throws {
            for name in names.sorted(by: { $0.description < $1.description }) { try project.removePicture(name, ids: &ids) }
        }
        var copy = await snapshot(), ids = IdentityMaker()
        let before = copy.project
        copy.removePictures(names)
        // The book has to stay without them until the file does.
        let watch = watchPictures(names)
        defer { stopWatching(watch) }
        if !fromBook { copy.isShownAgain = { watch.isShown } }
        do {
            if fromBook {
                try remove(names, from: &copy.project, &ids)
                await plan(removing: names, from: before, to: copy.project)
            }
            try await save(copy)
        } catch { throw VersionFailure(error, file: package.location) }

        // One that was pasted again meanwhile is a new picture, and stays.
        let gone = names.filter { package.isRemoved($0) }
        guard fromBook, !gone.isDisjoint(with: project.pictures) else { return }
        let after = copy.project
        // If the book is just being closed this is refused. The file is right already.
        _ = try? change(gone.count == 1 ? "Remove picture" : "Remove pictures") { project, ids in
            if project == before, gone == names { project = after } else { try remove(gone, from: &project, &ids) }
            return nil
        }
    }
}

/// Pictures that are leaving the file and that the book must not show by then. The book changes on the main thread, and the
/// save looks from its own.
final class PictureWatch: Sendable {
    let names: Set<AssetName>
    private let shown = Atomic(false)

    init(_ names: Set<AssetName>) { self.names = names }

    var isShown: Bool { shown.load(ordering: .sequentiallyConsistent) }
    func look(at project: Project) { shown.store(!names.isDisjoint(with: project.pictures), ordering: .sequentiallyConsistent) }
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
        if mayBeInLatePart { words.append("If another part of the project still arrives, it shows a note in its place.") }
        words.append("This can’t be undone.")
        return Explanation("Remove this picture from all versions?", words.joined(separator: " "))
    }
}

extension SparePicture {
    private var names: [String] { versions.map { SavedVersion(version: $0, words: nil).shownName } }

    /// Which versions show it, or how long it stays without any. Short enough for two lines.
    public var versionWords: String {
        switch names.count {
        case 0:
            switch daysLeft {
            case nil where mayBeInDamaged: "In no version. It stays, because something damaged may have shown it"
            case nil where mayBeInLatePart: "In no version. It stays, because another part may still arrive"
            case nil: "In no version. Undo can still bring it back"
            case 0?: "In no version, goes by itself with the next save"
            case 1?: "In no version, goes by itself in 1 day"
            case let days?: "In no version, goes by itself in \(days) days"
            }
        case 1, 2: names.formatted(.list(type: .and))
        default: "\(names[0]) and \(names.count - 1) more"
        }
    }

    /// All of them, with their days.
    public func allVersions(now: Date = .now) -> String {
        if versions.isEmpty { return versionWords }
        return zip(names, versions).map { "\($0) · \(LibraryProject.words(for: $1.created, now: now))" }.joined(separator: "\n")
    }
}

extension [SparePicture] {
    public var bytes: Int { reduce(0) { $0 + $1.bytes } }

    /// What removing them does, before it is done.
    public var consequence: String {
        let late = contains(where: \.mayBeInLatePart) ? " If another part of the project still arrives, it shows the same note." : ""
        return "The older versions keep the captions and show a note in place of each picture.\(late) This can’t be undone."
    }

    /// Says it plainly when there is nothing to gain.
    public static var nothing: Explanation {
        Explanation("There is no space to free up", "Every picture in the project’s file is in the book as it is now.")
    }
}
