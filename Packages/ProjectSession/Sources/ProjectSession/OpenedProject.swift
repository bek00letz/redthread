import Foundation
import ProjectFile
import ProjectModel
import Synchronization

/// A project read from disk with everything its journal had to say, before anyone sees it.
/// Reading can take a moment, so this can be made away from the main thread.
public struct OpenedProject: Sendable {
    /// What a crash left behind.
    public enum Recovery: Sendable {
        case nothing
        /// The latest writing was put back. This is the project as the file has it.
        case broughtBack(saved: Project)
        /// The file was changed elsewhere since. The writing from this Mac is now a project of its own.
        case keptApart(ProjectID)
    }

    let package: ProjectPackage
    let journal: RecoveryJournal
    public let recovery: Recovery
    let memory: WindowMemory
    let folders: WorkFolders
    /// True until the author gives the project a name and place.
    let isUnnamed: Bool
    /// Made just now, so there is nothing in it to lose.
    var isNew = false

    /// Opens a project's file, in the order docs/FORMAT.md gives: the journal first, then recovery.
    public static func open(_ url: URL, folders: WorkFolders) throws -> OpenedProject {
        try open(url, folders: folders, isUnnamed: false)
    }

    private static func open(_ url: URL, folders: WorkFolders, isUnnamed: Bool) throws -> OpenedProject {
        var package = try ProjectPackage.open(url)
        var journal = try JournalClaims.journal(for: package, in: folders)
        var recovery = Recovery.nothing
        if package.access == .editable {
            switch journal.recover(for: package) {
            case .nothing: break
            case .unsavedChanges(let recovered):
                recovery = .broughtBack(saved: package.project)
                package = recovered
            case .separateCopy(var copy):
                // Safe on disk under its own name first. Only then may the journal be used for anything else.
                var ids = IdentityMaker()
                copy.project = copy.project.duplicated(ids: &ids)
                let file = folders.draftFile(copy.project.id)
                try FileManager.default.createDirectory(
                    at: file.deletingLastPathComponent(), withIntermediateDirectories: true
                )
                try copy.save(to: file)
                recovery = .keptApart(copy.project.id)
            }
            try journal.reset(to: package)
        }
        if !isUnnamed {
            JournalClaims.note(url, in: journal.folder)
            // The file is here and complete, so a copy that was on its way is no longer needed.
            ProjectPackage.forgetInterruptedSave(of: package.project.id, in: folders.arriving)
        }
        let memory = WindowMemory.read(folders.place(package.project.id)) ?? WindowMemory()
        return OpenedProject(
            package: package, journal: journal, recovery: recovery, memory: memory, folders: folders,
            isUnnamed: isUnnamed
        )
    }

    /// Opens a project that was never given a name. Nil if nothing was ever written in it.
    public static func openUnnamed(_ id: ProjectID, folders: WorkFolders) throws -> OpenedProject? {
        let file = folders.draftFile(id)
        if FileManager.default.fileExists(atPath: file.path) {
            return try open(file, folders: folders, isUnnamed: true)
        }
        // The app was gone before the first save. The journal alone has it.
        var journal = try JournalClaims.journal(named: id, in: folders)
        guard let package = journal.recoverWithoutFile() else {
            JournalClaims.release(journal.folder)
            try? FileManager.default.removeItem(at: journal.folder)
            try? FileManager.default.removeItem(at: folders.draftFolder(id))
            return nil
        }
        try journal.reset(to: package)
        return OpenedProject(
            package: package, journal: journal, recovery: .nothing,
            memory: WindowMemory.read(folders.place(id)) ?? WindowMemory(), folders: folders, isUnnamed: true
        )
    }

    /// Brings back a project whose file is not where it was: from a save that was stopped on its way, or from
    /// the journal. It has no name until the author chooses a place for it. Nil if this Mac holds nothing of it.
    public static func openMissing(_ id: ProjectID, folders: WorkFolders) throws -> OpenedProject? {
        if let copy = ProjectPackage.interruptedSave(of: id, in: folders.arriving) {
            let file = folders.draftFile(id)
            if !FileManager.default.fileExists(atPath: file.path) {
                try FileManager.default.createDirectory(at: folders.draftFolder(id), withIntermediateDirectories: true)
                try FileManager.default.moveItem(at: copy, to: file)
            }
        }
        return try openUnnamed(id, folders: folders)
    }

    /// A project that was just made from something else, such as a Word file. It is saved among the app's own files
    /// first, pictures and all, so from the moment the author sees it nothing of it can be lost.
    public static func keep(_ package: ProjectPackage, folders: WorkFolders) throws -> OpenedProject {
        var package = package
        let id = package.project.id, file = folders.draftFile(id)
        do {
            try FileManager.default.createDirectory(at: folders.draftFolder(id), withIntermediateDirectories: true)
            try package.save(to: file)
            guard let opened = try openUnnamed(id, folders: folders) else { throw PackageError.fileIsGone }
            return opened
        } catch {
            try? FileManager.default.removeItem(at: folders.draftFolder(id))
            throw error
        }
    }

    /// A new project with one empty chapter, ready to type in. Nothing is on disk until something is written.
    public static func new(
        folders: WorkFolders, form: FormID = .novel, language: LanguageTag, ids: inout IdentityMaker
    ) throws -> OpenedProject {
        var project = Project(id: ids.make(), language: language, form: form)
        try project.addSection(role: ProjectForm.named(form).bodyRoles.first ?? .chapter, ids: &ids)
        return OpenedProject(
            package: ProjectPackage(project: project),
            journal: try JournalClaims.journal(named: project.id, in: folders),
            recovery: .nothing, memory: WindowMemory(), folders: folders, isUnnamed: true, isNew: true
        )
    }
}

/// Which journal folders are in use. A copy made in the Finder has the same identity as its original, and
/// both can be open at once, so two open projects must never write into one journal.
enum JournalClaims {
    /// By their whole address, because a name alone could stand in another working folder too.
    private static let inUse = Mutex<Set<String>>([])

    private static func key(_ folder: URL) -> String { folder.standardizedFileURL.path }
    private static func isFree(_ name: String, in folders: WorkFolders) -> Bool {
        let address = key(folders.journals.appending(path: name, directoryHint: .isDirectory))
        return inUse.withLock { !$0.contains(address) }
    }

    /// Removes empty journals, which a new project leaves behind if the app is gone before anything is written.
    static func tidy(_ folders: WorkFolders) {
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folders.journals.path)) ?? [] {
            let folder = folders.journals.appending(path: name, directoryHint: .isDirectory)
            let isEmpty = !FileManager.default.fileExists(atPath: folder.appending(path: "journal").path)
            if isEmpty, isFree(name, in: folders) { try? FileManager.default.removeItem(at: folder) }
        }
    }

    static func release(_ folder: URL) {
        _ = inUse.withLock { $0.remove(key(folder)) }
    }

    static func journal(named id: ProjectID, in folders: WorkFolders) throws -> RecoveryJournal {
        try claim(["\(id)"], in: folders)
    }

    /// The journal that belongs to this very file, or else a free one.
    static func journal(for package: ProjectPackage, in folders: WorkFolders) throws -> RecoveryJournal {
        let first = "\(package.project.id)"
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: folders.journals.path)) ?? [])
            .filter { $0 == first || $0.hasPrefix("\(first)-") }.sorted()
        // Two copies can be exactly alike, and then only the address tells whose writing is whose.
        let address = package.location?.standardizedFileURL.path
        let free = names.filter { isFree($0, in: folders) }
        let likely = free.filter { notedAddress(in: folders.journals.appending(path: $0)) == address }
        let own = (likely + free).first { name in
            guard let journal = try? RecoveryJournal(folder: folders.journals.appending(path: name)) else { return false }
            if case .unsavedChanges = journal.recover(for: package) { return true }
            return false
        }
        return try claim([own, first].compactMap { $0 } + (2...).lazy.prefix(50).map { "\(first)-\($0)" }, in: folders)
    }

    private static func noteFile(_ folder: URL) -> URL { folder.appending(path: "address") }

    private static func notedAddress(in folder: URL) -> String? {
        try? String(contentsOf: noteFile(folder), encoding: .utf8)
    }

    /// Remembers which file a journal is for. Only a hint: a file can be moved while the app is not running.
    static func note(_ url: URL, in folder: URL) {
        try? Data(url.standardizedFileURL.path.utf8).write(to: noteFile(folder), options: .atomic)
    }

    /// Whether a project's file, or one that has no file yet, is open in the app right now.
    static func isOpen(_ url: URL, _ id: ProjectID?, in folders: WorkFolders) -> Bool {
        let home = key(folders.journals) + "/"
        let names = inUse.withLock { $0.filter { $0.hasPrefix(home) }.map { String($0.dropFirst(home.count)) } }
        if let id { return names.contains("\(id)") }
        let address = url.resolvingSymlinksInPath().path
        return names.compactMap { notedAddress(in: folders.journals.appending(path: $0)) }
            .contains { URL(filePath: $0).resolvingSymlinksInPath().path == address }
    }

    private static func claim(_ names: [String], in folders: WorkFolders) throws -> RecoveryJournal {
        let choices = names.map { folders.journals.appending(path: $0, directoryHint: .isDirectory) }
        let free = inUse.withLock { used -> URL? in
            let free = choices.first { !used.contains(key($0)) }
            if let free { used.insert(key(free)) }
            return free
        }
        guard let folder = free else { throw CocoaError(.fileLocking) }
        do {
            return try RecoveryJournal(folder: folder)
        } catch {
            release(folder)
            throw error
        }
    }
}
