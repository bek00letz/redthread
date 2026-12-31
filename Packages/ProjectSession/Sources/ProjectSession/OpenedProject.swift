import CryptoKit
import Darwin
import Foundation
import ProjectFile
import ProjectModel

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

    /// Writing that this Mac still holds and could not bring back this time. It is kept, and tried again next time.
    public enum Waiting: Hashable, Sendable {
        /// The Mac could not read it.
        case unreadable
        /// It has to become a project of its own, and that could not be written. The disk may be full.
        case noRoom
        /// Part of it is damaged. What can be read was brought back, and the whole of it was set aside here.
        case damaged(URL)
        /// It is for another file, which isn't here: that one was moved aside, or its drive isn't connected.
        case elsewhere(UnsavedWriting)
    }

    let package: ProjectPackage
    let journal: RecoveryJournal
    public let recovery: Recovery
    /// Writing that did not fit to the file, each now a project without a name.
    public private(set) var setApart: [ProjectID] = []
    /// Nothing waits without the author being told, so all of it is in here.
    public private(set) var waiting: [Waiting] = []
    /// The journals for this very file that could not be settled this time. They go where the file goes (`ProjectSession.note`).
    /// Otherwise they would soon be for a file that is gone, and a copy of the project could be taken for it.
    private(set) var unsettled: [URL] = []
    let memory: WindowMemory
    let folders: WorkFolders
    /// True until the author gives the project a name and place.
    let isUnnamed: Bool
    /// Made just now, so there is nothing in it to lose.
    var isNew = false
    /// The journal could not be written yet, for example because the disk is full.
    var isJournalBehind = false

    /// Opens a project's file, in the order docs/FORMAT.md gives: the journal first, then recovery. Nothing has to be
    /// written for that, so it also works with a full disk.
    public static func open(_ url: URL, folders: WorkFolders) throws -> OpenedProject {
        try open(url, folders: folders, isUnnamed: false, takesOrphans: true)
    }

    private static func open(
        _ url: URL, folders: WorkFolders, isUnnamed: Bool, takesOrphans: Bool
    ) throws -> OpenedProject {
        var package = try ProjectPackage.open(url)
        let id = package.project.id
        var memory = WindowMemory.read(folders.place(id)) ?? WindowMemory()
        if !isUnnamed {
            KeptParts(id, at: url, in: folders).bringBack(into: &package, &memory, folders: folders)
            folders.forgetNamedDraft(id, nowAt: url)
            folders.handOverPictures(from: package)
        }
        let found = JournalClaims.journals(for: id, at: isUnnamed ? nil : url, takesOrphans: takesOrphans, in: folders)
        var recovery = Recovery.nothing, spent: [RecoveryJournal] = [], apart: [ProjectID] = []
        var waiting: [Waiting] = found.unreadable.isEmpty ? [] : [.unreadable]

        var unsettled = found.unreadable.filter { $0.claim == .own }.map(\.folder)

        func setApart(_ copy: ProjectPackage, from journal: RecoveryJournal, _ claim: JournalClaims.Claim) {
            do {
                apart.append(try Self.setApart(copy, folders: folders))
                spent.append(journal)
            } catch {
                // It stays where it is, and is offered again.
                if !waiting.contains(.noRoom) { waiting.append(.noRoom) }
                JournalClaims.release(journal.folder)
                if claim == .own { unsettled.append(journal.folder) }
            }
        }
        for item in found.journals {
            let journal = item.journal
            var file = package
            if item.claim != .beside { journal.fillGaps(in: &file) }
            if item.claim == .own { package = file }
            switch journal.recover(for: file) {
            case .nothing:
                if item.claim == .own || journal.isContained(in: file) {
                    package = file
                    spent.append(journal)
                } else {
                    // It is all this Mac has of a file that is gone. The library shows it.
                    JournalClaims.release(journal.folder)
                }
            case .unsavedChanges(let recovered):
                var isFirst = true
                if case .broughtBack = recovery { isFirst = false }
                // Without a file there is no other copy it could belong to: it goes on from what was found.
                guard item.claim != .beside || isUnnamed, isFirst else {
                    // From another copy, or a second one for this file. It can only stand beside it.
                    if let copy = journal.recoverWithoutFile(fallbackID: id) { setApart(copy, from: journal, item.claim) }
                    continue
                }
                recovery = .broughtBack(saved: package.project)
                package = recovered
                spent.insert(journal, at: 0)
            case .separateCopy(let copy): setApart(copy, from: journal, item.claim)
            }
        }
        waiting += found.waiting.map { .elsewhere($0) }
        if let first = apart.first, case .nothing = recovery { recovery = .keptApart(first) }

        // Everything in these journals is in the project or a project of its own. One of them goes on, and the others
        // go once that one has it all.
        var journal = try package.access == .editable && !spent.isEmpty
            ? spent.removeFirst() : JournalClaims.fresh(id, in: folders)
        var isBehind = false
        if isUnnamed { JournalClaims.unnote(journal.folder) }
        if package.access == .editable {
            do {
                if !isUnnamed { try JournalClaims.note(url, in: journal.folder) }
                try journal.reset(to: package)
            } catch {
                journal.takeUp()
                isBehind = true
            }
        }
        if let place = journal.setAside { waiting.append(.damaged(place)) }
        for var old in spent {
            // One that can't be removed is found again, and then it is known to be in the file.
            if !isBehind { try? old.remove() }
            if let place = old.setAside { waiting.append(.damaged(place)) }
            JournalClaims.release(old.folder)
        }
        if !isUnnamed {
            for folder in unsettled { try? JournalClaims.note(url, in: folder) }
            if package.access != .editable { try? JournalClaims.note(url, in: journal.folder) }
            // The file is here and complete, so a copy that was on its way is no longer needed.
            if !package.notices.contains(where: { [.missing, .damaged, .stillOnItsWay, .notAsListed].contains($0.kind) }) {
                ProjectPackage.forgetInterruptedSave(of: id, in: folders.arriving)
            }
        }
        var opened = OpenedProject(
            package: package, journal: journal, recovery: recovery,
            memory: memory, folders: folders, isUnnamed: isUnnamed
        )
        opened.setApart = apart
        opened.unsettled = unsettled
        opened.waiting = waiting
        opened.isJournalBehind = isBehind
        return opened
    }

    /// Opens a project that was never given a name. Nil if nothing was ever written in it.
    public static func openUnnamed(_ id: ProjectID, folders: WorkFolders) throws -> OpenedProject? {
        try openUnnamed(id, folders: folders, takesOrphans: false)
    }

    private static func openUnnamed(_ id: ProjectID, folders: WorkFolders, takesOrphans: Bool) throws -> OpenedProject? {
        if JournalClaims.isOpen(folders.draftFile(id), id, in: folders) { throw OpeningFailure.isOpen }
        let file = folders.draftFile(id)
        if FileManager.default.fileExists(atPath: file.path) {
            return try open(file, folders: folders, isUnnamed: true, takesOrphans: takesOrphans)
        }
        // The app was gone before the first save. The journal alone has it.
        let found = JournalClaims.journals(for: id, at: nil, takesOrphans: takesOrphans, in: folders)
        var chosen: (journal: RecoveryJournal, package: ProjectPackage)?, others: [RecoveryJournal] = []
        for journal in found.journals.map(\.journal) {
            if chosen == nil, let package = journal.recoverWithoutFile(fallbackID: id) {
                chosen = (journal, package)
            } else {
                others.append(journal)
            }
        }
        guard case (var journal, let package)? = chosen else {
            let isDamaged = others.contains { $0.isDamaged }
            for journal in others {
                if !journal.isDamaged { try? FileManager.default.removeItem(at: journal.folder) }
                JournalClaims.release(journal.folder)
            }
            if isDamaged || !found.unreadable.isEmpty { throw OpeningFailure.unreadable }
            // Only a folder with nothing in it goes.
            rmdir(folders.draftFolder(id).path)
            return nil
        }
        // Says that this journal belongs to a project without a file.
        try? FileManager.default.createDirectory(at: folders.draftFolder(id), withIntermediateDirectories: true)
        var apart: [ProjectID] = [], waiting: [Waiting] = found.unreadable.isEmpty ? [] : [.unreadable]
        for var other in others {
            defer { JournalClaims.release(other.folder) }
            guard let copy = other.recoverWithoutFile(fallbackID: id), copy.project != package.project else { continue }
            do {
                apart.append(try setApart(copy, folders: folders))
                try other.remove()
            } catch {
                if !waiting.contains(.noRoom) { waiting.append(.noRoom) }
            }
        }
        var isBehind = false
        do {
            JournalClaims.unnote(journal.folder)
            try journal.reset(to: package)
        } catch {
            journal.takeUp()
            isBehind = true
        }
        if let place = journal.setAside { waiting.append(.damaged(place)) }
        var opened = OpenedProject(
            package: package, journal: journal, recovery: .nothing,
            memory: WindowMemory.read(folders.place(id)) ?? WindowMemory(), folders: folders, isUnnamed: true
        )
        opened.setApart = apart
        opened.waiting = waiting
        opened.unsettled = found.unreadable.filter { $0.claim == .own }.map(\.folder)
        opened.isJournalBehind = isBehind
        return opened
    }

    /// Brings back a project whose file is not where it was: from a save that was stopped on its way, or from
    /// the journal. It has no name until the author chooses a place for it. Nil if this Mac holds nothing of it.
    /// Writing for a copy of the project whose file is still there stays with that copy.
    public static func openMissing(_ id: ProjectID, folders: WorkFolders) throws -> OpenedProject? {
        if let copy = ProjectPackage.interruptedSave(of: id, in: folders.arriving) {
            let file = folders.draftFile(id)
            if !FileManager.default.fileExists(atPath: file.path) {
                try FileManager.default.createDirectory(at: folders.draftFolder(id), withIntermediateDirectories: true)
                try FileManager.default.moveItem(at: copy, to: file)
            }
        }
        do {
            return try openUnnamed(id, folders: folders, takesOrphans: true)
        } catch OpeningFailure.unreadable {
            try? JournalClaims.giveUpFiles(of: id, in: folders)
            throw OpeningFailure.unreadable
        }
    }

    /// Makes a project of its own from writing that cannot go where it came from. When this returns, all of it is on
    /// disk, and only then may the place it came from be used for anything else.
    static func setApart(_ copy: ProjectPackage, folders: WorkFolders) throws -> ProjectID {
        var copy = copy
        // The same writing always becomes the same project, so being stopped halfway never makes two.
        var ids = IdentityMaker(SameEveryTime(copy))
        copy.project = copy.project.duplicated(ids: &ids)
        let id = copy.project.id, file = folders.draftFile(id)
        if (try? ProjectPackage.open(file))?.project == copy.project { return id }
        while FileManager.default.fileExists(atPath: folders.draftFile(copy.project.id).path) {
            copy.project = copy.project.duplicated(ids: &ids)
        }
        try keepNew(copy, folders: folders)
        return copy.project.id
    }

    /// Makes a project of its own from writing that waits for a file which isn't here, so the author can go on with it now.
    /// The writing stays where it is as well: when the file is back, it is brought back there. Asked for again, it is the
    /// same copy, with whatever was written in it since.
    static func copy(_ writing: String, folders: WorkFolders) throws -> ProjectID {
        let folder = folders.journals.appending(path: writing, directoryHint: .isDirectory)
        guard JournalClaims.claim(folder) else { throw OpeningFailure.isOpen }
        defer { JournalClaims.release(folder) }
        guard let id = ProjectID(String(writing.prefix(36))),
              var copy = try? RecoveryJournal(folder: folder, setAside: folders.setAside).recoverWithoutFile(fallbackID: id)
        else { throw OpeningFailure.unreadable }
        var ids = IdentityMaker(SameEveryTime(copy))
        copy.project = copy.project.duplicated(ids: &ids)
        if !FileManager.default.fileExists(atPath: folders.draftFile(copy.project.id).path) { try keepNew(copy, folders: folders) }
        return copy.project.id
    }

    /// Puts writing that waits for a file in the Trash, as a project that can be opened. What can't be read goes there as
    /// it is.
    static func throwAway(_ writing: String, folders: WorkFolders, trash: (URL) throws -> Void) throws {
        let folder = folders.journals.appending(path: writing, directoryHint: .isDirectory)
        guard JournalClaims.claim(folder) else { throw OpeningFailure.isOpen }
        defer { JournalClaims.release(folder) }
        guard let id = ProjectID(String(writing.prefix(36))),
              var journal = try? RecoveryJournal(folder: folder, setAside: folders.setAside), !journal.isDamaged,
              var package = journal.recoverWithoutFile(fallbackID: id)
        else { return try trash(folder) }
        let aside = folders.root.appending(path: "Leaving \(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: aside) }
        try FileManager.default.createDirectory(at: aside, withIntermediateDirectories: true)
        let file = aside.appending(path: "Unsaved writing.\(folders.fileExtension)", directoryHint: .isDirectory)
        try package.save(to: file)
        try trash(file)
        try journal.remove()
    }

    /// Saves a project that has no file yet among the app's own. If that fails, only what was made for it goes.
    private static func keepNew(_ package: ProjectPackage, folders: WorkFolders) throws {
        var package = package
        let folder = folders.draftFolder(package.project.id), isNew = !FileManager.default.fileExists(atPath: folder.path)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try package.save(to: folders.draftFile(package.project.id))
            try folders.noteMissing(package.missingPictures(), in: package.project.id)
        } catch {
            if isNew { try? FileManager.default.removeItem(at: folder) }
            throw error
        }
    }

    /// Puts a project without a name in the Trash, with the newest writing in it.
    /// - Returns: whether everything of it went there. A damaged file can't take in what the journal holds.
    static func throwAway(
        _ package: ProjectPackage, _ file: FileKeeper, folders: WorkFolders, trash: (URL) throws -> Void
    ) throws -> Bool {
        let draft = folders.draftFile(package.project.id)
        if package.access == .editable {
            try FileManager.default.createDirectory(at: folders.draftFolder(package.project.id), withIntermediateDirectories: true)
            _ = try file.write(package, to: draft, isNewPlace: false)
        }
        try trash(draft)
        return package.access == .editable
    }

    /// A project that was just made from something else, such as a Word file. It is saved among the app's own files
    /// first, pictures and all, so from the moment the author sees it nothing of it can be lost.
    public static func keep(_ package: ProjectPackage, folders: WorkFolders) throws -> OpenedProject {
        try keepNew(package, folders: folders)
        guard let opened = try openUnnamed(package.project.id, folders: folders) else { throw PackageError.fileIsGone }
        return opened
    }

    /// A new project with one empty chapter, ready to type in. Nothing is on disk until something is written.
    public static func new(
        folders: WorkFolders, form: FormID = .novel, language: LanguageTag, ids: inout IdentityMaker
    ) throws -> OpenedProject {
        var project = Project(id: ids.make(), language: language, form: form)
        try project.addSection(role: ProjectForm.named(form).bodyRoles.first ?? .chapter, ids: &ids)
        return OpenedProject(
            package: ProjectPackage(project: project),
            journal: try JournalClaims.fresh(project.id, in: folders),
            recovery: .nothing, memory: WindowMemory(), folders: folders, isUnnamed: true, isNew: true
        )
    }
}

/// Why a project that has no file of its own could not be opened. Nothing of it was changed.
public enum OpeningFailure: Error, Hashable, Sendable {
    /// It is open already, perhaps in another copy of the app.
    case isOpen
    /// Its text is on this Mac and cannot be read, for now or for good.
    case unreadable
}

/// Numbers that follow from what is in a project.
private struct SameEveryTime: RandomNumberGenerator {
    private var state: UInt64

    init(_ package: ProjectPackage) {
        var hash = SHA256()
        let project = package.project
        hash.update(data: Data("\(project.id)\(project.title)".utf8))
        for id in project.outline.all { hash.update(data: Data("\(id)\(project.sections[id]?.plainText ?? "")".utf8)) }
        state = hash.finalize().prefix(8).reduce(0) { $0 << 8 | UInt64($1) }
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}
