import Foundation
import ProjectFile
import ProjectModel
import Synchronization

/// The only thing that writes a project's file. One save at a time, each from a copy of the project, so the
/// author can write on meanwhile.
public final class FileKeeper: Sendable {
    /// The file as the last save left it. Nil until this session has saved.
    private let latest = Mutex<ProjectPackage?>(nil)
    /// While the author goes back to the file, each copy says itself which state of the file it goes on from. One that
    /// knows an older state, such as an autosave of what the author is leaving, must not go over the newer.
    private let isGoingBack = Mutex(false)

    private let folders: WorkFolders
    /// The journal of the session that saves. What is in it is open here.
    private let journal: URL?
    /// Which file it is that is saved. Nil for a copy that nobody goes on in.
    private let book: BookFile?

    init(_ folders: WorkFolders, journal: URL? = nil, book: BookFile? = nil) {
        self.folders = folders
        self.journal = journal
        self.book = book
    }

    /// Saves a copy of the project and returns it with the state its file is now in.
    /// - Parameters:
    ///   - isNewPlace: the author chose this address, and agreed to replace what was there.
    ///   - now: only tests say another time.
    public func write(_ snapshot: ProjectPackage, to url: URL, isNewPlace: Bool, now: Date = .now) throws -> ProjectPackage {
        try latest.withLock { latest in
            var package = snapshot
            // A save that finished after this copy was made changed the file under it.
            if let latest, !isGoingBack.withLock({ $0 }) { package.adoptFile(of: latest) }
            // The Finder may have moved or renamed the file. It is still the same one.
            if !isNewPlace { package.moved(to: url) }
            let undo = snapshot.picturesInUndo, project = snapshot.project.id
            var options = SaveOptions(replacesSomethingElse: isNewPlace, safeFolder: folders.arriving) { [folders, journal] in
                guard let undo else { throw PictureDoubt.notAsked }
                var needs = try JournalClaims.pictures(of: project, besides: journal, in: folders)
                needs.own.formUnion(undo().map(\.fingerprint))
                return needs
            }
            options.now = now
            // Before the save, so there is no moment in which only the file has it. If this can't be written, the save matters
            // more: then the bar doesn't say later that it was kept.
            let kept = isNewPlace ? nil : KeptParts(project, at: url, in: folders)
            try? kept?.write(package)
            let before = FileIdentity(of: url)
            try package.save(to: url, options: options)
            book?.saved(over: before, at: url, isNewPlace: isNewPlace)
            kept?.settle(package)
            latest = package
            return package
        }
    }

    func forget() { latest.withLock { $0 = nil } }

    func goBack(_ isGoingBack: Bool) {
        latest.withLock { latest in
            self.isGoingBack.withLock { $0 = isGoingBack }
            latest = nil
        }
    }

    /// The Finder moved or renamed the file. A copy that is saved now takes its versions from there.
    func moved(to url: URL) { latest.withLock { $0?.moved(to: url) } }
}

/// The only thing that writes the journal, away from the main thread and in order.
actor JournalKeeper {
    /// Nil for a project that is only looked at, which has nothing to lose.
    private var journal: RecoveryJournal?
    private var isClosed = false
    private var newest: State?

    /// The project as it was at one moment. They can get here in another order than they were taken in.
    struct State: Sendable {
        /// Higher for each that was taken later.
        let turn: Int
        let package: ProjectPackage
        /// The project's file. Nil if it has no name yet.
        let url: URL?
    }

    init(_ journal: RecoveryJournal?) { self.journal = journal }

    /// Where a later one was here already, that one stays. An older state never lands on top of it.
    func record(_ state: State) throws {
        if isClosed { return }
        if let newest, newest.turn > state.turn { return try write(newest) }
        newest = state
        try write(state)
    }

    private func write(_ state: State) throws {
        let (package, url) = (state.package, state.url)
        // It has to say whose writing it is before there is any in it.
        if let journal, let url, !JournalClaims.isNoted(url, in: journal.folder) { try JournalClaims.note(url, in: journal.folder) }
        try journal?.record(package)
        if let journal { JournalClaims.secure(journal.folder) }
    }

    /// For tests: the project the journal would give back.
    var holds: Project? { journal?.recoverWithoutFile()?.project }

    /// See `RecoveryJournal.plan`. If it can't be written, a crash in the next moment makes a project of its own of the text.
    func plan(removing pictures: Set<AssetName>, in state: State, from before: Project, to after: Project) {
        guard !isClosed, (try? record(state)) != nil, let newest else { return }
        try? journal?.plan(removing: pictures, in: newest.package, from: before, to: after)
    }

    /// Ends the journal. It is only removed when everything in it is safe elsewhere or no longer wanted.
    /// - Parameter isLastCopy: the project's file is gone, so nothing else has what is in here.
    func close(removing: Bool, isLastCopy: Bool = false) {
        if isClosed { return }
        isClosed = true
        guard let journal else { return }
        if removing { try? self.journal?.remove() } else if isLastCopy { JournalClaims.noteLastCopy(in: journal.folder) }
        JournalClaims.release(journal.folder)
    }
}

/// What a save takes along: the project as it is now, and the journal, which has to have it first. A crash in the middle of the
/// save then finds its way back.
public struct CopyToSave: Sendable {
    public let package: ProjectPackage
    let recording: Task<Void, Never>

    /// Returns when the journal has it, or can't be written. Blocks, so this is for the thread that writes the file. It never needs
    /// the main thread, because AppKit keeps that waiting for a save while a window closes.
    public func waitForJournal() {
        let isDone = DispatchSemaphore(value: 0)
        Task.detached(priority: .userInitiated) { [recording] in
            await recording.value
            isDone.signal()
        }
        isDone.wait()
    }
}
