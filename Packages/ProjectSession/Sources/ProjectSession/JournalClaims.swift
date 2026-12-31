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

    private static func key(_ folder: URL) -> String { folder.standardizedFileURL.path }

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

    private static func isInUse(_ folder: URL) -> Bool {
        guard claim(folder) else { return true }
        release(folder)
        return false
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
    private static func isEmpty(_ folder: URL) -> Bool {
        var info = stat()
        return lstat(folder.appending(path: "journal").path, &info) != 0 && errno == ENOENT
    }

    /// A journal that may hold writing for a file, claimed for it.
    struct Found {
        let journal: RecoveryJournal
        /// It is for this file, so what it holds may go on in it. Otherwise its own file is gone, and what it holds
        /// can only become a project of its own.
        let isOwn: Bool
    }

    /// Claims every journal that may hold writing for this very file, its own first. One that is for another file is
    /// left alone as long as that file is somewhere, or is on a drive that is away.
    /// - Parameters:
    ///   - url: the project's file. Nil if it has no name yet.
    ///   - takesOrphans: also those whose own file is gone.
    static func journals(
        for id: ProjectID, at url: URL?, takesOrphans: Bool, in folders: WorkFolders
    ) -> (journals: [Found], isUnreadable: Bool) {
        var found: [Found] = [], isUnreadable = false
        let file = url.map { (path: path($0), identity: FileIdentity(of: $0)) }
        let isUnnamedToo = FileManager.default.fileExists(atPath: folders.draftFolder(id).path)
        for folder in self.folders(for: id, in: folders) {
            let isOwn: Bool
            switch owner(of: folder) {
            case .file(let address, let identity)?:
                if let file {
                    // Which file it is counts for more than what it is called. Two copies can have swapped their names.
                    if let identity, identity == file.identity {
                        isOwn = true
                    } else if address == file.path {
                        if identity?.isSomewhere == true { continue }
                        isOwn = true
                    } else {
                        guard takesOrphans, isGone(address), identity?.isGone != false else { continue }
                        // An older version of the app didn't write down which file it was. It may have been moved here.
                        isOwn = identity == nil
                    }
                } else {
                    guard takesOrphans, isGone(address) else { continue }
                    isOwn = false
                }
            case .unknown?: isOwn = false
            // Only a project without a name leaves this out, or the app was stopped before it could be written.
            case nil:
                guard url == nil || !isUnnamedToo else { continue }
                isOwn = true
            }
            guard claim(folder) else { continue }
            do {
                found.append(Found(journal: try RecoveryJournal(folder: folder, setAside: folders.setAside), isOwn: isOwn))
            } catch {
                release(folder)
                isUnreadable = true
            }
        }
        return (found.filter(\.isOwn) + found.filter { !$0.isOwn }, isUnreadable)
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

    /// One way to write an address, wherever it came from.
    private static func path(_ url: URL) -> String { url.resolvingSymlinksInPath().standardizedFileURL.path }

    private static func owner(of folder: URL) -> Owner? {
        var info = stat()
        if lstat(noteFile(folder).path, &info) != 0, errno == ENOENT { return nil }
        guard let address = try? String(contentsOf: noteFile(folder), encoding: .utf8), !address.isEmpty else { return .unknown }
        let identity = (try? String(contentsOf: identityFile(folder), encoding: .utf8)).flatMap { FileIdentity($0) }
        return .file(path(URL(filePath: address)), identity)
    }

    /// Whether there is certainly no file at an address. On a drive that is away it is only out of sight.
    static func isGone(_ address: String) -> Bool {
        var info = stat()
        guard lstat(address, &info) != 0, errno == ENOENT || errno == ENOTDIR else { return false }
        return !Drive.isAway(URL(filePath: address))
    }

    /// Remembers which file a journal is for: where it is, and which one it is, because it can be moved while the app
    /// is not running. A save puts a new file at the address, so this is needed after every save.
    static func note(_ url: URL, in folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try Data(url.standardizedFileURL.path.utf8).write(to: noteFile(folder), options: .atomic)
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
        for file in [identityFile(folder), noteFile(folder)] { try? FileManager.default.removeItem(at: file) }
    }

    /// Makes the journals whose file is gone those of a project without a name. For when they can't be read: as such a
    /// project they are in the library, where the author can try again or throw them away.
    static func giveUpFiles(of id: ProjectID, in folders: WorkFolders) throws {
        for folder in self.folders(for: id, in: folders) {
            guard case .file(let address, let identity)? = owner(of: folder), isGone(address), identity?.isGone != false else { continue }
            try FileManager.default.createDirectory(at: folders.draftFolder(id), withIntermediateDirectories: true)
            unnote(folder)
        }
    }

    /// The journals of a project without a name that nobody is using.
    static func unnamed(_ id: ProjectID, in folders: WorkFolders) -> [URL] {
        self.folders(for: id, in: folders).filter { owner(of: $0) == nil }
    }

    /// Unsaved writing whose file is certainly gone, so that opening a file will never bring it back. What nobody can
    /// read counts too, because it may be some.
    static func stranded(in folders: WorkFolders) -> [(id: ProjectID, name: String)] {
        var found: [(id: ProjectID, name: String)] = []
        for name in names(in: folders).sorted() {
            let folder = folders.journals.appending(path: name, directoryHint: .isDirectory)
            guard let id = ProjectID(String(name.prefix(36))), !found.contains(where: { $0.id == id }),
                  case .file(let address, let identity)? = owner(of: folder), isGone(address), identity?.isGone != false,
                  !isEmpty(folder), claim(folder)
            else { continue }
            defer { release(folder) }
            let journal = try? RecoveryJournal(folder: folder, setAside: folders.setAside)
            if journal?.hasNews != false {
                found.append((id, URL(filePath: address).deletingPathExtension().lastPathComponent))
            }
        }
        return found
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

/// Which file something is, whatever it is called: its drive and its number there. It stays the same when the file is
/// moved or renamed, and a copy has another one.
struct FileIdentity: Equatable, CustomStringConvertible {
    private let drive: String
    private let number: UInt64

    init?(of url: URL) {
        guard let (drive, _) = Self.drive(of: url.path) else { return nil }
        var info = stat()
        guard stat(url.path, &info) == 0 else { return nil }
        self.drive = drive
        number = info.st_ino
    }

    init?(_ text: String) {
        let parts = text.split(separator: " ")
        guard parts.count == 2, let number = UInt64(parts[1]) else { return nil }
        drive = String(parts[0])
        self.number = number
    }

    var description: String { "\(drive) \(number)" }

    /// The file is there, under whatever name.
    var isSomewhere: Bool { find() == true }
    /// There is certainly no such file any more.
    var isGone: Bool { find() == false }

    /// The name of a drive that never changes, and the number it has until it is disconnected.
    private static func drive(of path: String) -> (name: String, device: dev_t)? {
        var info = stat()
        guard stat(path, &info) == 0,
              // A new address each time, because one remembers what it was told.
              let name = try? URL(filePath: path).resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString
        else { return nil }
        return (name, info.st_dev)
    }

    /// Nil if the drive is away. The system finds a file by its number under a path of its own.
    private func find() -> Bool? {
        // The Mac's own files are not on the drive that "/" is.
        let places = [NSTemporaryDirectory()] + (FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil) ?? []).map(\.path)
        for place in places {
            guard let found = Self.drive(of: place), found.name == drive else { continue }
            var info = stat()
            if stat("/.vol/\(found.device)/\(number)", &info) == 0 { return true }
            if errno == ENOENT { return false }
        }
        return nil
    }
}
