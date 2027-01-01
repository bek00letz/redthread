import Foundation
import ProjectModel
import Synchronization

/// Which file of a project is open. A copy made in the Finder has the project's identity too, so where it matters which of
/// them is meant, such as for a yes to sending a book, `id` is asked and not the project.
///
/// It is the same one again only if that is certain: the file was moved or renamed, or this app saved it. A copy, "Save as",
/// a backup, a file that something else replaced and a whole version that was brought back are others. On a drive that uses
/// its numbers again nobody can tell after the file was closed, so there it is another one each time.
public final class BookFile: Sendable {
    private struct State {
        var mark = UUID()
        /// Nil if the drive can't say which file it is.
        var identity: FileIdentity?
        /// It is remembered on this Mac after the project is closed.
        var isKept = false
        var isUnnamed: Bool
    }

    private let state: Mutex<State>
    private let project: ProjectID
    private let marks: FileMarks

    init(_ project: ProjectID, at url: URL?, isUnnamed: Bool, in folders: WorkFolders) {
        (self.project, marks) = (project, FileMarks(place: folders.files(project)))
        state = Mutex(State(isUnnamed: isUnnamed))
        look(at: url)
    }

    /// The project and which file of it. It can become another one while the project is open.
    public var id: String { state.withLock { "\(project) \($0.mark)" } }

    /// From now on it is known again after it was closed. Nobody needs that before something depends on it.
    public func keep() {
        state.withLock { state in
            state.isKept = true
            if let identity = state.identity { marks.set(state.mark, for: identity) }
        }
    }

    /// The file may be another one than before.
    func look(at url: URL?) {
        let identity = url.flatMap(FileIdentity.init)
        state.withLock { state in
            // The very same, and still open.
            if let identity, identity == state.identity { return }
            let known = identity.flatMap(marks.mark)
            (state.mark, state.identity, state.isKept) = (known ?? UUID(), identity, known != nil)
        }
    }

    /// It is no longer the text the author knew.
    func renew() {
        state.withLock { state in
            (state.mark, state.isKept) = (UUID(), false)
            if let identity = state.identity { marks.forget(identity) }
        }
    }

    /// A save puts a new file in the place of the old one.
    /// - Parameter before: which one stood there right before the save.
    func saved(over before: FileIdentity?, at url: URL, isNewPlace: Bool) {
        let identity = FileIdentity(of: url)
        state.withLock { state in
            // A project gets its first name, and what the app kept of it among its own files goes.
            let isNamed = isNewPlace && state.isUnnamed
            if isNewPlace { state.isUnnamed = false }
            let old = state.identity
            state.identity = identity
            guard isNamed || !isNewPlace && before == old else {
                (state.mark, state.isKept) = (UUID(), false)
                return
            }
            if state.isKept, let identity { marks.set(state.mark, for: identity, insteadOf: old) }
        }
    }
}

/// What this Mac remembers of the files of one project: which numbers of drives stand for which of them.
private struct FileMarks {
    private struct Entry: Codable, Equatable {
        var file: String
        var mark: UUID
    }

    private static let writing = Mutex(())
    /// Far more copies than anybody keeps of one book. The oldest go first, and are asked about again.
    private static let most = 100

    let place: URL

    private var entries: [Entry] { (try? Data(contentsOf: place)).flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? [] }

    func mark(_ file: FileIdentity) -> UUID? {
        guard file.isForGood else { return nil }
        return entries.last { $0.file == file.description }?.mark
    }

    /// If it can't be written, the file isn't known the next time.
    func set(_ mark: UUID, for file: FileIdentity, insteadOf old: FileIdentity? = nil) {
        guard file.isForGood else { return }
        change { all in
            all.removeAll { $0.file == file.description || $0.file == old?.description }
            all.append(Entry(file: file.description, mark: mark))
        }
    }

    func forget(_ file: FileIdentity) { change { all in all.removeAll { $0.file == file.description } } }

    private func change(_ body: (inout [Entry]) -> Void) {
        Self.writing.withLock { _ in
            let old = entries
            var all = old
            body(&all)
            guard all != old else { return }
            try? FileManager.default.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
            // What can't be written must not stay as it was either, or a file would be taken for the one from before.
            do { try JSONEncoder().encode(all.suffix(Self.most)).write(to: place, options: .atomic) } catch { try? FileManager.default.removeItem(at: place) }
        }
    }
}
