import Foundation
import ProjectFile
import ProjectModel

/// Finds and reads the files of the library. All of it can wait for a drive, so none of it runs on the main thread,
/// and none of it changes a project's file.
enum LibraryLook {
    typealias State = LibraryProject.State

    /// An entry brought up to date, and what became of its file.
    struct Found: Sendable {
        var entry: LibraryEntry
        var state: State
    }

    // MARK: Finding

    /// Permission to open the file again after the next launch. It also finds a file that was moved or renamed.
    static func bookmark(_ url: URL) -> Data? {
        try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    /// Where the file is now. Never asks for a drive to be connected.
    static func find(_ entry: LibraryEntry) -> URL? {
        var isStale = false
        return try? URL(
            resolvingBookmarkData: entry.bookmark, options: [.withSecurityScope, .withoutUI, .withoutMounting],
            relativeTo: nil, bookmarkDataIsStale: &isStale
        )
    }

    static func path(_ url: URL) -> String { url.resolvingSymlinksInPath().path }

    static func isInTrash(_ url: URL) -> Bool {
        url.pathComponents.contains { $0 == ".Trash" || $0 == ".Trashes" }
    }

    /// Which entry a file already has. An entry whose own file is gone is taken over by the same project
    /// somewhere else: that is where it went. A drive that is away still has its file.
    static func entry(for url: URL, among entries: [UUID: LibraryEntry]) -> UUID? {
        let path = path(url)
        var gone: [(id: UUID, entry: LibraryEntry)] = []
        for (id, entry) in entries {
            if entry.path == path || find(entry).map(Self.path) == path { return id }
            if entry.project.isEmpty { continue }
            switch look(at: entry).state {
            case .missing(.gone), .missing(.inTrash), .missing(.replaced): gone.append((id, entry))
            default: break
            }
        }
        return gone.max { ($0.entry.opened ?? .distantPast, $0.id.uuidString) < ($1.entry.opened ?? .distantPast, $1.id.uuidString) }?.id
    }

    // MARK: Reading

    static func look(at entry: LibraryEntry) -> Found {
        guard let url = find(entry) else {
            return Found(entry: entry, state: .missing(Drive.isAway(entry.url) ? .driveIsAway : .gone))
        }
        if isInTrash(url) { return Found(entry: entry, state: .missing(.inTrash)) }
        let isAllowed = url.startAccessingSecurityScopedResource()
        defer { if isAllowed { url.stopAccessingSecurityScopedResource() } }

        var entry = entry
        let state: State
        do {
            if let glance = try ProjectGlance.look(at: url, unless: entry.details?.stamp) {
                if let project = glance.identity?.description {
                    // Only the address is the same. What is there now is some other project.
                    if !entry.project.isEmpty, entry.project != project { return Found(entry: entry, state: .missing(.replaced)) }
                    entry.project = project
                }
                state = Self.state(of: glance)
                if glance.hasDetails { entry.details = details(of: glance, isSettled: state == .here) }
                entry.isChangedElsewhere = !entry.noted.isEmpty && entry.noted != glance.stamp
            } else {
                state = .here
                entry.isChangedElsewhere = !entry.noted.isEmpty && entry.noted != entry.details?.stamp
            }
        } catch {
            return Found(entry: entry, state: Self.state(of: error, at: url))
        }
        // It is certainly this file, so the way to it can be renewed.
        let place = path(url)
        if place != entry.path {
            if !entry.path.isEmpty { entry.movedFrom = entry.movedFrom ?? entry.path }
            entry.path = place
            if let bookmark = bookmark(url) { entry.bookmark = bookmark }
        }
        return Found(entry: entry, state: state)
    }

    private static func state(of glance: ProjectGlance) -> State {
        switch glance.access {
        case .readOnly(.newerFormat(let format)): .newer(format)
        case .readOnly: .damaged(.readOnly)
        case .editable: glance.unreadable.isEmpty ? .here : .damaged(.parts(glance.unreadable.count))
        }
    }

    static func state(of error: any Error, at url: URL) -> State {
        switch error as? ProjectGlance.Failure {
        case .nothingThere?: .missing(Drive.isAway(url) ? .driveIsAway : .gone)
        case .notDownloaded?: .notDownloaded
        case .notAProject?: .damaged(.everything)
        case .keepsChanging?: .notReadable
        case nil: Drive.isRefused(error) ? .missing(.notAllowed) : .notReadable
        }
    }

    /// - Parameter isSettled: whether the next look may trust the stamp. Trouble is looked at again every time.
    private static func details(of glance: ProjectGlance, isSettled: Bool) -> LibraryEntry.Details {
        LibraryEntry.Details(
            title: glance.project.title.string, author: glance.project.author.string, form: glance.project.form.name.string,
            words: glance.project.wordCount, changed: glance.changed, sections: names(in: glance.project), stamp: isSettled ? glance.stamp : ""
        )
    }

    /// The author's own title, or what stands in for it.
    private static func names(in project: Project) -> [String: String] {
        SectionNames.all(in: project).reduce(into: [:]) { names, item in
            let title = SectionNames.line(project.sections[item.key]?.title.string ?? "")
            names["\(item.key)"] = title.isEmpty ? item.value : title
        }
    }

    /// Makes the system bring every file of a project to this Mac. Reading the first byte of a file fetches all of it.
    /// - Returns: what went wrong, if anything did.
    static func fetchAll(_ url: URL) -> String? {
        do {
            for path in try FileManager.default.subpathsOfDirectory(atPath: url.path) {
                let file = url.appending(path: path)
                guard try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { continue }
                let handle = try FileHandle(forReadingFrom: file)
                defer { try? handle.close() }
                _ = try handle.read(upToCount: 1)
            }
            return nil
        } catch {
            return String(describing: error)
        }
    }

    /// Where the author was, as this Mac remembers it for a project.
    static func place(in project: String, _ folders: WorkFolders) -> String? {
        ProjectID(project).flatMap { WindowMemory.read(folders.place($0))?.place?.section }
    }

    /// The projects without a name. The journal is written before the file, so if there is one it knows best.
    static func unnamed(in folders: WorkFolders) -> [LibraryProject] {
        folders.unnamedProjects().compactMap { id in
            let journals = JournalClaims.unnamed(id, in: folders).filter {
                FileManager.default.fileExists(atPath: $0.appending(path: "journal").path)
            }
            let read = journals.lazy.compactMap { folder in
                (try? RecoveryJournal(folder: folder))?.recoverWithoutFile(fallbackID: id).map { (folder, $0.project) }
            }.first
            let journal = read?.0 ?? journals.first ?? folders.journals.appending(path: "\(id)", directoryHint: .isDirectory)
            let written = read?.1
            let file = folders.draftFile(id)
            let look = Result { try ProjectGlance.look(at: file) }
            let glance = try? look.get()
            var state = State.unnamed
            if written == nil {
                switch look {
                case .success(let glance?): if Self.state(of: glance) != .here { state = Self.state(of: glance) }
                case .success(nil): break
                // An empty folder, left by a project nobody wrote in.
                case .failure(ProjectGlance.Failure.nothingThere) where journals.isEmpty: return nil
                // There is something, and none of it can be read.
                case .failure(ProjectGlance.Failure.nothingThere): state = .damaged(.everything)
                case .failure(let error): state = Self.state(of: error, at: file)
                }
            }
            let project = written ?? glance?.project
            let time = try? FileManager.default.attributesOfItem(atPath: journal.appending(path: "journal").path)[.modificationDate]
            return LibraryProject(
                id: .unnamed(id), project: id, title: project?.title.string ?? "", author: project?.author.string ?? "",
                form: project?.form, words: project?.wordCount, changed: time as? Date ?? glance?.changed,
                lastSection: project.flatMap { project in place(in: "\(id)", folders).flatMap { names(in: project)[$0] } },
                opened: nil, url: nil, movedFrom: nil, state: state
            )
        }
    }
}

/// The entries on disk, one file each, so a damaged one never costs the others. One change at a time, in order.
actor LibraryShelf {
    private let folder: URL

    init(_ folder: URL) { self.folder = folder }

    func load() -> [UUID: LibraryEntry] { Self.read(folder) }

    /// The entries as they are on disk right now, also for those who can't wait for the shelf.
    static func read(_ folder: URL) -> [UUID: LibraryEntry] {
        var entries: [UUID: LibraryEntry] = [:]
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where name.hasSuffix(".json") {
            guard let id = UUID(uuidString: String(name.dropLast(5))),
                  let entry = RememberedFile.read(LibraryEntry.self, from: folder.appending(path: name)), !entry.bookmark.isEmpty
            else { continue }
            entries[id] = entry
        }
        return entries
    }

    /// - Returns: false if it could not be written. The list then still works until the app quits.
    func write(_ entry: LibraryEntry?, _ id: UUID) -> Bool {
        do {
            if let entry {
                try RememberedFile.write(entry, to: file(id))
            } else if FileManager.default.fileExists(atPath: file(id).path) {
                try FileManager.default.removeItem(at: file(id))
            }
            return true
        } catch {
            return false
        }
    }

    private func file(_ id: UUID) -> URL { folder.appending(path: "\(id.uuidString).json") }
}
