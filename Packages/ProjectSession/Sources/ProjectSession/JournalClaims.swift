import Darwin
import Foundation
import ProjectFile
import ProjectModel
import Synchronization

/// Whose writing is in a journal, and who may use it now.
///
/// A copy made in the Finder has the same identity as its original, and both can be open at once, even in two running
/// copies of the app. So every journal says which file it is for, and is locked while it is in use. The lock is the
/// system's, on the journal's folder: it ends with the app, however that ends.
enum JournalClaims {
    /// The locks this app holds, by the whole address of the folder, because a name alone could stand in another
    /// working folder too. Nil in place of a lock means that the folder is not there yet.
    private static let inUse = Mutex<[String: Int32?]>([:])

    /// As it is written. The system can shorten an address differently once there is something at it, and then the same
    /// folder would have two keys. Every one of them comes from the same `WorkFolders`, so nothing has to be put right.
    private static func key(_ folder: URL) -> String { folder.path }

    // MARK: Claiming

    /// - Returns: false if someone else is using it.
    static func claim(_ folder: URL) -> Bool {
        inUse.withLock { used in
            let address = key(folder)
            if used[address] != nil { return false }
            guard let lock = lock(address) else { return false }
            used.updateValue(lock, forKey: address)
            return true
        }
    }

    static func release(_ folder: URL) {
        inUse.withLock { used in
            if let lock = used.removeValue(forKey: key(folder)), let lock { close(lock) }
        }
    }

    /// Locks the folder of a journal that was claimed before there was one.
    static func secure(_ folder: URL) {
        inUse.withLock { used in
            let address = key(folder)
            guard let claimed = used[address], claimed == nil, let lock = lock(address) else { return }
            used.updateValue(lock, forKey: address)
        }
    }

    /// - Returns: nil if it is in use. An empty lock if there is nothing to lock, or this place has no locks.
    private static func lock(_ address: String) -> Int32?? {
        for _ in 0..<10 {
            let handle = open(address, O_RDONLY | O_CLOEXEC | O_DIRECTORY)
            if handle < 0 { return .some(nil) }
            if flock(handle, LOCK_EX | LOCK_NB) != 0 {
                let isInUse = errno == EWOULDBLOCK
                close(handle)
                return isInUse ? nil : .some(nil)
            }
            // The one who had it may have removed the folder just before.
            var held = stat(), there = stat()
            if fstat(handle, &held) == 0, lstat(address, &there) == 0, held.st_ino == there.st_ino { return .some(handle) }
            close(handle)
        }
        return .some(nil)
    }

    /// Nobody can claim it in the meantime, so asking never makes anyone else find it in use.
    private static func isInUse(_ folder: URL) -> Bool {
        inUse.withLock { used in
            if used[key(folder)] != nil { return true }
            guard let lock = lock(key(folder)) else { return true }
            if let lock { close(lock) }
            return false
        }
    }

    // MARK: Finding

    /// The folders of every journal kept for a project or a copy of it.
    private static func folders(for id: ProjectID, in folders: WorkFolders) -> [URL] {
        let first = "\(id)"
        return names(in: folders).filter { $0 == first || $0.hasPrefix("\(first)-") }
            .sorted { ($0.count, $0) < ($1.count, $1) }
            .map { folders.journals.appending(path: $0, directoryHint: .isDirectory) }
    }

    private static func names(in folders: WorkFolders) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: folders.journals.path)) ?? []
    }

    /// Whether there is certainly no journal in a folder. One that cannot be looked at is not an empty one.
    static func isEmpty(_ folder: URL) -> Bool {
        var info = stat()
        return lstat(folder.appending(path: "journal").path, &info) != 0 && errno == ENOENT
    }

    /// What the writing in a journal is to the file that is being opened. See `claim`.
    enum Claim {
        /// It goes on in this file if it fits to it, and else becomes a project of its own.
        case own
        /// Its own file is gone, and this is where it went, if it fits. Else the writing becomes a project of its own.
        case heir
        /// Its own file is gone, and this is another one. It becomes a project of its own.
        case beside
        /// It stays where it is for its own file, and the author is told, because they may expect it here.
        case waits
        /// It stays where it is for its own file. The library says so.
        case others
    }

    /// The one rule for whose unsaved writing it is. Whatever is decided about a journal is decided here.
    ///
    /// | The file it was written for | The file being opened | |
    /// |---|---|---|
    /// | is this one, or this one took its place | | `own` |
    /// | is in the Trash | stands where it was | `own` |
    /// | is certainly gone | is the only one of the project that this Mac knows | `heir` |
    /// | is certainly gone | is one of several | `beside` |
    /// | is somewhere else, or nobody can say | stands where it was | `waits` |
    /// | is on a drive that is away | | `waits` |
    /// | is somewhere else, or nobody can say | is another one | `others` |
    private static func claim(
        _ folder: URL, _ address: String, _ identity: FileIdentity?, for file: (path: String, identity: FileIdentity?),
        _ id: ProjectID, in folders: WorkFolders
    ) -> Claim {
        // Which file it is counts for more than what it is called. Two copies can have swapped their names.
        if let identity, identity == file.identity, isTrue(identity, address) { return .own }
        let standsThere = address == file.path
        switch place(address, identity, of: folder, in: folders) {
        case .at(let path):
            if path == file.path || standsThere && LibraryLook.isInTrash(URL(filePath: path)) { return .own }
            return standsThere ? .waits : .others
        case .gone: return isOnlyFile(file.path, besides: folder, address, id, in: folders) ? .heir : .beside
        case .away: return .waits
        case .unsure: return standsThere ? .waits : .others
        }
    }

    /// Whether this Mac knows no other file of a project, so that this must be the one that was moved.
    private static func isOnlyFile(
        _ path: String, besides folder: URL, _ old: String, _ id: ProjectID, in folders: WorkFolders
    ) -> Bool {
        for other in self.folders(for: id, in: folders) where other != folder && !isEmpty(other) {
            guard case .file(let address, _)? = owner(of: other) else { continue }
            if address != path, address != old { return false }
        }
        let known = Set(LibraryShelf.read(folders.library).values.filter { $0.project == "\(id)" }.map { self.path($0.url) })
        return known.isSubset(of: [path, old]) && known.count < 2
    }

    /// A journal that may hold writing for a file, claimed for it.
    struct Found {
        let journal: RecoveryJournal
        let claim: Claim
    }

    /// Claims every journal with writing that this very file has to settle, its own first. The others are left alone.
    /// - Parameters:
    ///   - url: the project's file. Nil if it has no name yet.
    ///   - takesOrphans: for a project without a name, also those whose own file is gone.
    static func journals(
        for id: ProjectID, at url: URL?, takesOrphans: Bool, in folders: WorkFolders
    ) -> (journals: [Found], waiting: [UnsavedWriting], unreadable: [(folder: URL, claim: Claim)]) {
        var found: [Found] = [], waiting: [UnsavedWriting] = [], unreadable: [(folder: URL, claim: Claim)] = []
        let file = url.map { (path: path($0), identity: FileIdentity(of: $0)) }
        let isUnnamedToo = FileManager.default.fileExists(atPath: folders.draftFolder(id).path)
        for folder in self.folders(for: id, in: folders) {
            let claim: Claim
            switch owner(of: folder) {
            case .file(let address, let identity)?:
                if let file {
                    claim = self.claim(folder, address, identity, for: file, id, in: folders)
                } else {
                    guard takesOrphans, place(address, identity, of: folder, in: folders) == .gone else { continue }
                    claim = .beside
                }
            case .unknown?: claim = .beside
            // Only a project without a name leaves this out, or the app was stopped before it could be written.
            case nil:
                guard url == nil || !isUnnamedToo else { continue }
                claim = .own
            }
            switch claim {
            case .others: continue
            case .waits:
                if let writing = unsaved(in: folder, folders), writing.isNews { waiting.append(writing) }
                continue
            case .own, .heir, .beside: break
            }
            guard self.claim(folder) else { continue }
            do {
                found.append(Found(journal: try RecoveryJournal(folder: folder, setAside: folders.setAside), claim: claim))
            } catch {
                release(folder)
                unreadable.append((folder, claim))
            }
        }
        func rank(_ claim: Claim) -> Int { claim == .own ? 0 : claim == .heir ? 1 : 2 }
        let inOrder = (0...2).flatMap { wanted in found.filter { rank($0.claim) == wanted } }
        return (inOrder, waiting, unreadable)
    }

    /// A journal nobody has used. It is on disk with the first record.
    static func fresh(_ id: ProjectID, in folders: WorkFolders) throws -> RecoveryJournal {
        for name in ["\(id)"] + (2...200).map({ "\(id)-\($0)" }) {
            let folder = folders.journals.appending(path: name, directoryHint: .isDirectory)
            // Without room for it the project still opens. It is locked as soon as it is there.
            try? FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
            )
            guard claim(folder) else { continue }
            if isEmpty(folder) {
                unnote(folder)
                return try RecoveryJournal(folder: folder, setAside: folders.setAside)
            }
            release(folder)
        }
        throw CocoaError(.fileLocking)
    }

    /// Whether somebody has a project open that has no name yet, or still has its journal in use.
    static func isUnnamedInUse(_ id: ProjectID, in folders: WorkFolders) -> Bool {
        self.folders(for: id, in: folders).contains { owner(of: $0) == nil && isInUse($0) }
    }

    /// The addresses that the journals of a project are for.
    static func addresses(of id: ProjectID, in folders: WorkFolders) -> [URL] {
        self.folders(for: id, in: folders).compactMap {
            if case .file(let address, _)? = owner(of: $0) { URL(filePath: address, directoryHint: .isDirectory) } else { nil }
        }
    }

    /// Removes empty journals, which a new project leaves behind if the app is gone before anything is written.
    static func tidy(_ folders: WorkFolders) {
        for name in names(in: folders) {
            let folder = folders.journals.appending(path: name, directoryHint: .isDirectory)
            guard isEmpty(folder), claim(folder) else { continue }
            if isEmpty(folder) { try? FileManager.default.removeItem(at: folder) }
            release(folder)
        }
    }

    // MARK: Whose it is

    private enum Owner: Equatable {
        case file(String, FileIdentity?)
        /// It says so somewhere, and that cannot be read.
        case unknown
    }

    private static func identityFile(_ folder: URL) -> URL { folder.appending(path: "file") }
    private static func noteFile(_ folder: URL) -> URL { folder.appending(path: "address") }

    /// One way to write an address, wherever it came from, and whether or not there still is something at it.
    private static func path(_ url: URL) -> String {
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        // The system leaves this out for some addresses and not for others.
        return ["/private/var/", "/private/tmp/"].contains { path.hasPrefix($0) } ? String(path.dropFirst("/private".count)) : path
    }

    private static func owner(of folder: URL) -> Owner? {
        var info = stat()
        if lstat(noteFile(folder).path, &info) != 0, errno == ENOENT { return nil }
        guard let address = try? String(contentsOf: noteFile(folder), encoding: .utf8), !address.isEmpty else { return .unknown }
        let identity = (try? String(contentsOf: identityFile(folder), encoding: .utf8)).flatMap { FileIdentity($0) }
        return .file(path(URL(filePath: identity?.current(address) ?? address)), identity)
    }

    /// Where the file is now that a journal was written for.
    enum Place: Equatable {
        /// At this address: where it was, or where it was moved. Or another one is where it was, as after a save on
        /// another Mac.
        case at(String)
        /// Its drive isn't connected.
        case away
        /// There is certainly no such file any more.
        case gone
        case unsure
    }

    /// Whether the number a drive gave a file still means that file. Some drives give the number of a deleted file to the
    /// next one, and a copy keeps the day the original was made. So once nothing is at the old address, it proves nothing.
    private static func isTrue(_ identity: FileIdentity, _ address: String) -> Bool {
        var info = stat()
        return identity.isForGood || lstat(address, &info) == 0
    }

    private static func place(_ address: String, _ identity: FileIdentity?, of folder: URL, in folders: WorkFolders) -> Place {
        switch identity?.find() {
        case .there? where identity.map({ isTrue($0, address) }) == false: break
        case .there(let found)?: return found.map { .at(path(URL(filePath: $0))) } ?? .unsure
        case .away?: return .away
        case .gone?, nil: break
        }
        var info = stat()
        if lstat(address, &info) == 0 { return .at(address) }
        let isNotThere = errno == ENOENT || errno == ENOTDIR
        if Drive.isAway(URL(filePath: address)) { return .away }
        guard isNotThere else { return .unsure }
        // Earlier builds didn't write down which file it was, so it has to be looked for.
        if identity == nil, let moved = moved(folder, from: address, in: folders) { return .at(moved) }
        return .gone
    }

    /// Where a file went that is known only by its address: where the library finds it, or under another name in the same
    /// folder. Another file of the project is not it, unless the writing goes on exactly from there.
    private static func moved(_ journal: URL, from address: String, in folders: WorkFolders) -> String? {
        guard let id = ProjectID(String(journal.lastPathComponent.prefix(36))) else { return nil }
        let known = LibraryShelf.read(folders.library).values.filter { $0.project == "\(id)" }
        if let entry = known.first(where: { path($0.url) == address }), let found = LibraryLook.find(entry).map(path),
           found != address, FileManager.default.fileExists(atPath: found) { return found }
        let others = Set(known.map { path($0.url) }), folder = URL(filePath: address).deletingLastPathComponent()
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter { ($0 as NSString).pathExtension == folders.fileExtension }.sorted()
            .map { path(folder.appending(path: $0)) }
            .first { !others.contains($0) && (try? ProjectGlance.look(at: URL(filePath: $0)))?.identity == id && fits(journal, $0, folders) }
    }

    private static func fits(_ journal: URL, _ file: String, _ folders: WorkFolders) -> Bool {
        guard let journal = try? RecoveryJournal(folder: journal, setAside: folders.setAside),
              let package = try? ProjectPackage.open(URL(filePath: file, directoryHint: .isDirectory))
        else { return false }
        if case .unsavedChanges = journal.recover(for: package) { return true }
        return journal.isContained(in: package)
    }

    /// Whether there is certainly no file at an address. On a drive that is away it is only out of sight.
    static func isGone(_ address: String) -> Bool {
        var info = stat()
        guard lstat(address, &info) != 0, errno == ENOENT || errno == ENOTDIR else { return false }
        return !Drive.isAway(URL(filePath: address))
    }

    /// Whether a project's own file is still at an address. Another project, or something that is none, can have been put
    /// there. Nil if nobody can say: the file can't be read now, or hasn't all arrived.
    static func isThere(_ id: ProjectID, at address: String) -> Bool? {
        if isGone(address) { return false }
        if let found = ProjectGlance.identity(at: URL(filePath: address, directoryHint: .isDirectory)) { return found == id }
        var info = stat()
        return stat(address, &info) == 0 && info.st_mode & S_IFMT != S_IFDIR ? false : nil
    }

    /// Remembers which file a journal is for: where it is, and which one it is, because it can be moved while the app
    /// is not running. A save puts a new file at the address, so this is needed after every save.
    static func note(_ url: URL, in folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try Data(url.standardizedFileURL.path.utf8).write(to: noteFile(folder), options: .atomic)
        try? FileManager.default.removeItem(at: lastCopyFile(folder))
        if let identity = FileIdentity(of: url) {
            try? Data(identity.description.utf8).write(to: identityFile(folder), options: .atomic)
        } else {
            try? FileManager.default.removeItem(at: identityFile(folder))
        }
    }

    /// Whether a journal says that it is for the file at an address.
    static func isNoted(_ url: URL, in folder: URL) -> Bool {
        if case .file(let address, _)? = owner(of: folder) { address == path(url) } else { false }
    }

    static func unnote(_ folder: URL) {
        for file in [identityFile(folder), noteFile(folder), lastCopyFile(folder)] { try? FileManager.default.removeItem(at: file) }
    }

    /// Makes the journals whose file is gone those of a project without a name. For when they can't be read: as such a
    /// project they are in the library, where the author can try again or throw them away.
    static func giveUpFiles(of id: ProjectID, in folders: WorkFolders) throws {
        for folder in self.folders(for: id, in: folders) {
            guard case .file(let address, let identity)? = owner(of: folder), place(address, identity, of: folder, in: folders) == .gone else { continue }
            try FileManager.default.createDirectory(at: folders.draftFolder(id), withIntermediateDirectories: true)
            unnote(folder)
        }
    }

    /// The journals of a project without a name that nobody is using.
    static func unnamed(_ id: ProjectID, in folders: WorkFolders) -> [URL] {
        self.folders(for: id, in: folders).filter { owner(of: $0) == nil }
    }

    /// Says that the file was gone when the project was closed, although everything had been saved. Then the journal is
    /// all there is, and it counts like unsaved writing.
    static func noteLastCopy(in folder: URL) { try? Data().write(to: lastCopyFile(folder)) }

    private static func lastCopyFile(_ folder: URL) -> URL { folder.appending(path: "last copy") }

    /// Unsaved writing whose file is certainly gone, so that opening a file will never bring it back. What nobody can
    /// read counts too, because it may be some.
    static func stranded(in folders: WorkFolders) -> [(id: ProjectID, name: String)] {
        var found: [(id: ProjectID, name: String)] = []
        for writing in names(in: folders).sorted().compactMap({
            unsaved(in: folders.journals.appending(path: $0, directoryHint: .isDirectory), folders, onlyGone: true)
        }) where writing.isNews && writing.hasFile {
            if !found.contains(where: { $0.id == writing.project }) { found.append((writing.project, writing.name)) }
        }
        return found
    }

    /// Everything that waits in a journal nobody is using, for the library. This is what keeps it from waiting silently:
    /// whatever `claim` leaves alone is in here.
    static func unsaved(in folders: WorkFolders) -> [UnsavedWriting] {
        names(in: folders).sorted().compactMap { unsaved(in: folders.journals.appending(path: $0, directoryHint: .isDirectory), folders) }
            // What is all in its file, and that is somewhere, is not waiting for anything.
            .filter { $0.isNews || $0.place == .gone }
    }

    /// Only reads, and claims nothing, so it is never in the way of a file that is being opened. Nil if there is nothing, or
    /// it is in use, or it belongs to a project without a name, which is in the library itself.
    /// - Parameter onlyGone: only what lost its file. The others are then not even read, because the app is starting.
    private static func unsaved(in folder: URL, _ folders: WorkFolders, onlyGone: Bool = false) -> UnsavedWriting? {
        guard let id = ProjectID(String(folder.lastPathComponent.prefix(36))), !isEmpty(folder), !isInUse(folder) else { return nil }
        let address: String?, place: UnsavedWriting.Place
        switch owner(of: folder) {
        case .file(let noted, let identity)?:
            address = noted
            place = switch self.place(noted, identity, of: folder, in: folders) {
            case .at(let path): .at(URL(filePath: path, directoryHint: .isDirectory))
            case .away: .away
            case .gone: .gone
            case .unsure: .unsure
            }
        case .unknown?: (address, place) = (nil, .unsure)
        case nil:
            if FileManager.default.fileExists(atPath: folders.draftFolder(id).path) { return nil }
            (address, place) = (nil, .gone)
        }
        if onlyGone, place != .gone { return nil }
        let journal = try? RecoveryJournal(folder: folder, setAside: folders.setAside)
        let project = journal?.recoverWithoutFile(fallbackID: id)?.project
        let time = try? FileManager.default.attributesOfItem(atPath: folder.appending(path: "journal").path)[.modificationDate]
        return UnsavedWriting(
            id: folder.lastPathComponent, project: id, address: address.map { URL(filePath: $0, directoryHint: .isDirectory) }, place: place,
            isNews: journal?.hasNews != false || address == nil || FileManager.default.fileExists(atPath: lastCopyFile(folder).path),
            isReadable: project != nil, title: project?.title.string ?? "", words: project?.wordCount, changed: time as? Date
        )
    }

    /// The pictures that journals of a project mention or hold, also the damaged ones that were set aside, whoever they
    /// are for. A name in a record that can't be read counts too.
    /// - Parameter own: the journal of whoever asks.
    /// - Throws: if any of them can't be looked at. It could need any picture then.
    static func pictures(of id: ProjectID, besides own: URL?, in folders: WorkFolders) throws -> PictureNeeds {
        func names(in folder: URL) throws -> [String] {
            var info = stat()
            if lstat(folder.path, &info) != 0, errno == ENOENT { return [] }
            return try FileManager.default.contentsOfDirectory(atPath: folder.path)
        }
        var needs = PictureNeeds()
        for draft in folders.unnamedProjects() { needs.waiting.formUnion(try folders.missingPictures(of: draft).map(\.fingerprint)) }
        for place in [folders.journals, folders.setAside] {
            for name in try names(in: place) where name == "\(id)" || name.hasPrefix("\(id)-") {
                let folder = place.appending(path: name, directoryHint: .isDirectory)
                var found = Set(try names(in: folder.appending(path: "pictures")).compactMap { AssetName($0)?.fingerprint })
                if !isEmpty(folder) { found.formUnion(PictureMentions.find(in: try Data(contentsOf: folder.appending(path: "journal")))) }
                // Damaged ones are set aside, and what can't be read in one may have named any picture.
                if place == folders.setAside, !RecoveryJournal.isWhole(in: folder) { needs.isUncertain = true }
                if own.map({ key($0) == key(folder) }) == true { needs.own.formUnion(found) } else { needs.waiting.formUnion(found) }
            }
        }
        return needs
    }

    /// Whether a project's file, or one that has no file yet, is open right now, in this app or another copy of it.
    static func isOpen(_ url: URL, _ id: ProjectID?, in folders: WorkFolders) -> Bool {
        let address = path(url)
        return names(in: folders).contains { name in
            let folder = folders.journals.appending(path: name, directoryHint: .isDirectory)
            switch owner(of: folder) {
            case .file(let noted, _)?: return id == nil && noted == address && isInUse(folder)
            case .unknown?: return false
            case nil: return id.map { name == "\($0)" || name.hasPrefix("\($0)-") } == true && isInUse(folder)
            }
        }
    }
}

/// Which file something is, whatever it is called: its drive, its number there and when it was made. It stays the same
/// when the file is moved or renamed, and a copy has another one.
struct FileIdentity: Equatable, CustomStringConvertible {
    private let drive: String
    private let number: UInt64
    private let made: String
    /// The drive never gives the number to another file.
    let isForGood: Bool

    /// Nil also on a drive that doesn't know when a file was made.
    init?(of url: URL) {
        guard let (drive, _) = Self.drive(of: url.path) else { return nil }
        var info = stat()
        guard stat(url.path, &info) == 0, let made = Self.made(info) else { return nil }
        self.drive = drive
        self.made = made
        number = info.st_ino
        isForGood = (try? url.resourceValues(forKeys: [.volumeSupportsPersistentIDsKey]).volumeSupportsPersistentIDs) == true
    }

    init?(_ text: String) {
        let parts = text.split(separator: " ")
        guard parts.count == 4, let number = UInt64(parts[1]) else { return nil }
        drive = String(parts[0])
        made = String(parts[2])
        isForGood = parts[3] == "kept"
        self.number = number
    }

    var description: String { "\(drive) \(number) \(made) \(isForGood ? "kept" : "reused")" }

    /// An address on this drive, with the name the drive has now. It can have got another one on another computer.
    func current(_ address: String) -> String {
        let root = Drive.root(of: address)
        guard root != "/", Self.drive(of: root)?.name != drive else { return address }
        let mounted = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil) ?? []
        guard let now = mounted.first(where: { Drive.root(of: $0.path) != "/" && Self.drive(of: $0.path)?.name == drive }) else { return address }
        return now.path + address.dropFirst(root.count)
    }

    private static func made(_ info: stat) -> String? {
        info.st_birthtimespec.tv_sec > 0 ? "\(info.st_birthtimespec.tv_sec).\(info.st_birthtimespec.tv_nsec)" : nil
    }

    /// The name of a drive that never changes, and the number it has until it is disconnected.
    private static func drive(of path: String) -> (name: String, device: dev_t)? {
        var info = stat()
        guard stat(path, &info) == 0,
              // A new address each time, because one remembers what it was told.
              let name = try? URL(filePath: path).resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString
        else { return nil }
        return (name, info.st_dev)
    }

    enum Whereabouts: Equatable {
        /// Under whatever name. Nil if the system doesn't say which.
        case there(String?)
        case gone
        case away
    }

    /// The system finds a file by its number under a path of its own.
    func find() -> Whereabouts {
        // The Mac's own files are not on the drive that "/" is.
        let places = [NSTemporaryDirectory()] + (FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil) ?? []).map(\.path)
        for place in places {
            guard let found = Self.drive(of: place), found.name == drive else { continue }
            let path = "/.vol/\(found.device)/\(number)"
            var info = stat()
            if stat(path, &info) == 0 { return Self.made(info) == made ? .there(Self.address(of: path)) : .gone }
            return errno == ENOENT ? .gone : .there(nil)
        }
        return .away
    }

    private static func address(of path: String) -> String? {
        let handle = open(path, O_EVTONLY | O_CLOEXEC)
        guard handle >= 0 else { return nil }
        defer { close(handle) }
        return withUnsafeTemporaryAllocation(of: CChar.self, capacity: Int(MAXPATHLEN)) { buffer in
            guard let start = buffer.baseAddress, fcntl(handle, F_GETPATH, start) == 0 else { return nil }
            return String(cString: start)
        }
    }
}
