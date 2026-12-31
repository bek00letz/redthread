import Foundation
import ProjectFile
import ProjectModel

/// The projects this Mac knows. A view of the files, never a second copy: everything it shows is read from them,
/// and losing it loses only the list. A file comes back to it when it is opened or added.
@MainActor
public final class ProjectLibrary {
    /// The last worked on first.
    public private(set) var projects: [LibraryProject] = []
    /// False while the list cannot be written to disk. It then lasts until the app quits.
    public private(set) var isKept = true

    private let folders: WorkFolders
    private let shelf: LibraryShelf
    private let trash: @Sendable (URL) throws -> Void
    private var entries: [UUID: LibraryEntry] = [:]
    private var states: [UUID: LibraryProject.State] = [:]
    private var unnamed: [LibraryProject] = []
    private var unsaved: [UnsavedWriting] = []
    private var unwritten: Set<UUID> = []
    private var loading: Task<Void, Never>?
    private var looks: [UUID: (number: Int, task: Task<Void, Never>)] = [:]
    private var notes: [ProjectID?: Task<UUID?, Never>] = [:]
    private var observers: [(owner: () -> AnyObject?, tell: () -> Void)] = []

    /// - Parameter trash: only tests replace it.
    public init(
        folders: WorkFolders,
        trash: (@Sendable (URL) throws -> Void)? = nil
    ) {
        self.folders = folders
        self.trash = trash ?? { try folders.throwAway($0) }
        shelf = LibraryShelf(folders.library)
    }

    /// Calls back whenever the list changed, for as long as the owner lives.
    public func observe(_ owner: AnyObject, _ tell: @escaping () -> Void) {
        observers.append(({ [weak owner] in owner }, tell))
    }

    // MARK: Looking

    /// Looks at every file again. What is known already shows at once, and each project is brought up to date as soon
    /// as its file answers. Drives are looked at side by side, so a slow one delays only what is on it.
    /// Returns when all have answered; there is no need to wait for that.
    public func refresh() async {
        await load()
        let drives = Dictionary(grouping: entries.keys) { Drive.root(of: entries[$0]?.path ?? "") }
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.lookAtUnnamed() }
            for ids in drives.values {
                group.addTask { for id in ids { await self.look(at: id) } }
            }
        }
        for id in unwritten { await keep(id) }
    }

    /// Reads the list as the last launch left it. Quick, because no project's file is looked at.
    public func load() async {
        if loading == nil {
            loading = Task {
                for (id, entry) in await shelf.load() where entries[id] == nil { entries[id] = entry }
                publish()
            }
        }
        await loading?.value
    }

    /// What only the app's own folders have: projects without a name, and writing that is in no file.
    private func lookAtUnnamed() async {
        (unnamed, unsaved) = await Background.run { [folders] in (LibraryLook.unnamed(in: folders), JournalClaims.unsaved(in: folders)) }
        publish()
    }

    /// One look at a time for each file. A look that is asked for while another runs begins after it, so it sees
    /// what changed meanwhile.
    private func look(at id: UUID) async {
        let earlier = looks[id], number = (earlier?.number ?? 0) + 1
        let task = Task {
            await earlier?.task.value
            // The author opened or saved it while it was being read? Then what was read is old.
            while let entry = entries[id] {
                let isLatest = isLatest(id)
                let found = await Background.run { [folders] in
                    var found = LibraryLook.look(at: entry)
                    if isLatest, let place = LibraryLook.place(in: found.entry.project, folders) { found.entry.place = place }
                    return found
                }
                guard entries[id] == entry else { continue }
                entries[id] = found.entry
                states[id] = found.state
                if found.entry != entry { await keep(id) }
                break
            }
            publish()
        }
        looks[id] = (number, task)
        await task.value
        if looks[id]?.number == number { looks[id] = nil }
    }

    /// This Mac remembers one place for a project, however many files are that project. It is the place in the one
    /// that was opened last.
    private func isLatest(_ id: UUID) -> Bool {
        guard let entry = entries[id], let opened = entry.opened else { return false }
        return !entries.contains { $0.key != id && $0.value.project == entry.project && ($0.value.opened ?? .distantPast) > opened }
    }

    // MARK: Adding

    /// Tells the library where an open project's file is. Needed after opening it and after every save, because a save
    /// puts a new folder at the address and what was kept to find the old one no longer fits.
    /// - Parameter opened: set when the author opened it just now.
    public func note(_ url: URL, project: ProjectID, opened: Date? = nil) async {
        if let id = await note(url, project, opened, isOpen: true), states[id] == nil { await look(at: id) }
    }

    /// Adds a file the author chose, or one the system remembers from before. It is read once and not opened.
    /// Also what "Find it" needs: the project in a new place takes over the entry of the file that is missing.
    @discardableResult
    public func add(_ url: URL) async throws(LibraryFailure) -> LibraryProject.ID {
        let project = try await identify(url).project
        guard let id = await note(url, project, nil, isOpen: false) else { throw .missing(.notAllowed) }
        await look(at: id)
        return .file(id)
    }

    /// "Find it": the author shows where a missing project is. Any other project is refused, so that a slip never puts
    /// something else in its place.
    /// - Returns: the entry of the file. That is another one if the file was in the list already, or if the missing one
    ///   is only away: then there are two files.
    @discardableResult
    public func find(_ id: LibraryProject.ID, at url: URL) async throws(LibraryFailure) -> LibraryProject.ID {
        await load()
        let (file, entry) = try entry(id), chosen = try await identify(url)
        if !entry.project.isEmpty, let project = chosen.project, "\(project)" != entry.project { throw .isAnother(chosen.title) }
        let found = try await add(url)
        if found != id {
            await look(at: file)
            switch states[file] {
            case .missing(.gone), .missing(.inTrash), .missing(.replaced): await forget(file)
            default: break
            }
        }
        return found
    }

    /// Which project a file is. Something that is not a project never gets into the list.
    private func identify(_ url: URL) async throws(LibraryFailure) -> (project: ProjectID?, title: String) {
        let (project, title, state) = await Background.run { () -> (ProjectID?, String, LibraryProject.State) in
            let isAllowed = url.startAccessingSecurityScopedResource()
            defer { if isAllowed { url.stopAccessingSecurityScopedResource() } }
            do {
                let glance = try ProjectGlance.look(at: url)
                let title = glance?.project.title.string ?? ""
                return (glance?.identity, title.isEmpty ? url.deletingPathExtension().lastPathComponent : title, .here)
            } catch {
                return (nil, "", LibraryLook.state(of: error, at: url))
            }
        }
        switch state {
        case .missing(let missing): throw .missing(missing)
        case .damaged: throw .notAProject
        case .notReadable: throw .notReadable
        default: return (project, title)
        }
    }

    /// One after the other for each project, so two notes about one file never make two entries.
    private func note(_ url: URL, _ project: ProjectID?, _ opened: Date?, isOpen: Bool) async -> UUID? {
        await load()
        let earlier = notes[project]
        let task = Task { () -> UUID? in
            _ = await earlier?.value
            let candidates = entries.filter { project == nil || $0.value.project.isEmpty || $0.value.project == "\(project!)" }
            let found = await Background.run { () -> (UUID?, Data, String, String?)? in
                guard let bookmark = LibraryLook.bookmark(url) else { return nil }
                return (LibraryLook.entry(for: url, among: candidates), bookmark, LibraryLook.path(url), ProjectGlance.stamp(of: url))
            }
            guard let (known, bookmark, path, stamp) = found else { return nil }
            let id = known ?? UUID()
            var entry = entries[id] ?? LibraryEntry()
            if let project { entry.project = "\(project)" }
            entry.bookmark = bookmark
            entry.path = path
            // One that was only added was not worked on here.
            if isOpen, let stamp {
                entry.noted = stamp
                entry.isChangedElsewhere = false
            }
            if let opened {
                entry.opened = opened
                entry.movedFrom = nil
            }
            entries[id] = entry
            if let state = states[id], case .missing = state { states[id] = nil }
            await keep(id)
            publish()
            return id
        }
        notes[project] = task
        return await task.value
    }

    // MARK: Opening

    /// Where a project is now, with permission to open it. The permission lasts as long as the app runs, because an
    /// open project is saved to this address again and again. A project without a name has no address:
    /// `OpenedProject.openUnnamed` opens it.
    public func locate(_ id: LibraryProject.ID) async throws(LibraryFailure) -> URL {
        let entry = try entry(id).entry
        let (url, state) = await Background.run { () -> (URL?, LibraryProject.State) in
            // Before looking, because a look gives back the permission it used.
            let url = LibraryLook.find(entry)
            _ = url?.startAccessingSecurityScopedResource()
            let state = LibraryLook.look(at: entry).state
            if case .missing = state { url?.stopAccessingSecurityScopedResource() }
            return (url, state)
        }
        if case .missing(let missing) = state { throw .missing(missing) }
        guard let url else { throw .missing(.gone) }
        return url
    }

    /// Fetches everything of a project that is only in iCloud, so that opening it never waits for the network.
    /// Cancelling the task stops it.
    /// - Returns: false if it was cancelled.
    public func download(_ url: URL) async throws(LibraryFailure) -> Bool {
        // Only `cancel` is called from elsewhere, which is what it is for.
        nonisolated(unsafe) let coordinator = NSFileCoordinator()
        let problem = await withTaskCancellationHandler {
            await Background.run { () -> String? in
                var refused: NSError?, problem: String?
                coordinator.coordinate(readingItemAt: url, options: .withoutChanges, error: &refused) { place in
                    problem = LibraryLook.fetchAll(place)
                }
                return refused.map { String(describing: $0) } ?? problem
            }
        } onCancel: {
            coordinator.cancel()
        }
        if Task.isCancelled { return false }
        if let problem { throw .cannotDownload(problem) }
        return true
    }

    private func entry(_ id: LibraryProject.ID) throws(LibraryFailure) -> (id: UUID, entry: LibraryEntry) {
        guard case .file(let file) = id else { throw .hasNoName }
        guard let entry = entries[file] else { throw .notInTheList }
        return (file, entry)
    }

    // MARK: Taking away

    /// What was taken off the list, to put it back.
    public struct Removed: Sendable {
        fileprivate let id: UUID
        fileprivate let entry: LibraryEntry
        fileprivate let state: LibraryProject.State?
    }

    /// Takes a project off the list. Its file stays where it is, and so does writing that waits in its journal.
    @discardableResult
    public func remove(_ id: LibraryProject.ID) async throws(LibraryFailure) -> Removed {
        await load()
        let (file, entry) = try entry(id), removed = Removed(id: file, entry: entry, state: states[file])
        await forget(file)
        return removed
    }

    /// Undoes `remove`, also for a file that is missing and could not be added again.
    public func putBack(_ removed: Removed) async {
        guard entries[removed.id] == nil else { return }
        // Opened or added again meanwhile, it has an entry already.
        if entries.values.contains(where: { $0.path == removed.entry.path }) { return }
        entries[removed.id] = removed.entry
        states[removed.id] = removed.state
        publish()
        await keep(removed.id)
    }

    private func forget(_ id: UUID) async {
        entries[id] = nil
        states[id] = nil
        publish()
        await keep(id)
    }

    /// Moves a project's file to the Trash and takes it off the list.
    /// - Parameter url: the file the author was shown. If the project is somewhere else by now, nothing happens.
    ///   Nil only for a project without a name.
    public func moveToTrash(_ id: LibraryProject.ID, at url: URL?) async throws(LibraryFailure) {
        await load()
        if case .unnamed(let project) = id { return try await trashUnnamed(project) }
        if case .waiting(let writing) = id { return try await trashUnsaved(writing) }
        let (file, entry) = try entry(id)
        guard let url else { throw .notInTheList }
        let result = await Background.run { [folders, trash] () -> Result<Void, LibraryFailure> in
            if case .missing(let missing) = LibraryLook.look(at: entry).state { return .failure(.missing(missing)) }
            guard let place = LibraryLook.find(entry) else { return .failure(.missing(.gone)) }
            let path = LibraryLook.path(place)
            guard path == LibraryLook.path(url) else {
                return .failure(.isElsewhere(URL(filePath: path, directoryHint: .isDirectory)))
            }
            if JournalClaims.isOpen(place, nil, in: folders) { return .failure(.isOpen) }
            let isAllowed = place.startAccessingSecurityScopedResource()
            defer { if isAllowed { place.stopAccessingSecurityScopedResource() } }
            return Result { try trash(place) }.mapError { .cannotTrash(String(describing: $0)) }
        }
        try result.get()
        await forget(file)
        // A second copy of the same project still has a use for it.
        if let project = ProjectID(entry.project), !entries.values.contains(where: { $0.project == entry.project }) {
            Readings.forget(project, in: folders)
            try? FileManager.default.removeItem(at: folders.kept(project))
        }
    }

    /// Opens a way to writing whose file isn't here: a copy of it, as a project without a name. The writing itself stays, and
    /// comes back in its own file when that does.
    /// - Returns: the project to open.
    public func copyUnsaved(_ writing: UnsavedWriting) async throws(LibraryFailure) -> ProjectID {
        let result = await Background.run { [folders] in
            Result { try OpenedProject.copy(writing.id, folders: folders) }.mapError { LibraryFailure($0) { .cannotCopy($0) } }
        }
        await lookAtUnnamed()
        return try result.get()
    }

    private func trashUnsaved(_ writing: String) async throws(LibraryFailure) {
        let result = await Background.run { [folders, trash] in
            Result { try OpenedProject.throwAway(writing, folders: folders, trash: trash) }.mapError { LibraryFailure($0) { .cannotTrash($0) } }
        }
        await lookAtUnnamed()
        try result.get()
    }

    /// The newest writing may be only in the journal, so it goes into the file before the file goes to the Trash.
    private func trashUnnamed(_ id: ProjectID) async throws(LibraryFailure) {
        let result = await Background.run { [folders, trash] () -> Result<RecoveryJournal?, LibraryFailure> in
            guard folders.unnamedProjects().contains(id) else { return .failure(.notInTheList) }
            var claimed: RecoveryJournal?
            do {
                guard let opened = try OpenedProject.openUnnamed(id, folders: folders) else { return .success(nil) }
                claimed = opened.journal
                let file = FileKeeper(folders)
                if try OpenedProject.throwAway(opened.package, file, folders: folders, trash: trash) {
                    return .success(opened.journal)
                }
                JournalClaims.release(opened.journal.folder)
                return .success(nil)
            } catch OpeningFailure.isOpen {
                return .failure(.isOpen)
            } catch OpeningFailure.unreadable {
                // Nothing of it can be shown, and still it is the author's. It goes to the Trash as it is.
                do {
                    for journal in JournalClaims.unnamed(id, in: folders) { try trash(journal) }
                    folders.forgetUnnamed(id)
                    return .success(nil)
                } catch {
                    return .failure(.cannotTrash(String(describing: error)))
                }
            } catch {
                if let claimed { JournalClaims.release(claimed.folder) }
                return .failure(.cannotTrash(String(describing: error)))
            }
        }
        if let journal = try result.get() {
            await JournalKeeper(journal).close(removing: true)
            folders.forgetUnnamed(id)
        }
        if !folders.unnamedProjects().contains(id) { Readings.forget(id, in: folders) }
        await lookAtUnnamed()
    }

    // MARK: Keeping

    private func keep(_ id: UUID) async {
        var entry: LibraryEntry?, isWritten: Bool
        // Whichever call ends last leaves what is newest by then.
        repeat {
            entry = entries[id]
            isWritten = await shelf.write(entry, id)
        } while entries[id] != entry
        if isWritten { unwritten.remove(id) } else { unwritten.insert(id) }
        if isKept != unwritten.isEmpty {
            isKept = unwritten.isEmpty
            tell()
        }
    }

    private func publish() {
        var apart: [LibraryProject] = [], found = unnamed + entries.map { id, entry in
            let details = entry.details
            return LibraryProject(
                id: .file(id), project: ProjectID(entry.project), title: details?.title ?? "", author: details?.author ?? "",
                form: details.map { FormID(name: ExactString($0.form)) }, words: details?.words, changed: details?.changed,
                lastSection: entry.lastSection, opened: entry.opened, url: entry.url, movedFrom: entry.movedFrom.map { URL(filePath: $0, directoryHint: .isDirectory) },
                state: states[id] ?? .notCheckedYet
            )
        }
        for writing in unsaved {
            // Its row is the one of its file. Where there is none, it has one of its own, so it never waits unseen.
            if let row = found.firstIndex(where: { $0.unsaved == nil && Self.isFile($0, of: writing) }) {
                found[row].unsaved = writing
            } else {
                apart.append(LibraryProject(writing))
            }
        }
        let counts = Dictionary(grouping: found.compactMap(\.project)) { $0 }.mapValues(\.count)
        for index in found.indices { found[index].hasTwin = found[index].project.map { counts[$0, default: 0] > 1 } ?? false }
        found += apart
        func latest(_ item: LibraryProject) -> Date { item.lastWorkedOn ?? .distantPast }
        found.sort { (latest($0), "\($0.id)") > (latest($1), "\($1.id)") }
        if found == projects { return }
        projects = found
        tell()
    }

    private static func isFile(_ row: LibraryProject, of writing: UnsavedWriting) -> Bool {
        guard case .file = row.id, let url = row.url.map(LibraryLook.path) else { return false }
        if case .at(let place) = writing.place, !LibraryLook.isInTrash(place) { return url == LibraryLook.path(place) }
        return url == writing.address.map(LibraryLook.path) && row.state != .here
    }

    private func tell() {
        observers.removeAll { $0.owner() == nil }
        for observer in observers { observer.tell() }
    }
}

extension LibraryFailure {
    fileprivate init(_ error: any Error, _ other: (String) -> LibraryFailure) {
        switch error {
        case OpeningFailure.isOpen: self = .isOpen
        case OpeningFailure.unreadable: self = .notReadable
        default: self = other(String(describing: error))
        }
    }
}
