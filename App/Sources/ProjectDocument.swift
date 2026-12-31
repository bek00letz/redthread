import AppKit
import ProjectFile
import ProjectModel
import ProjectSession
import Synchronization

/// A project's file, as the Mac sees it: the title in the window, renaming, moving, Open recent and the save panel.
/// What is in it, and everything about keeping it safe, belongs to the session.
@objc(ProjectDocument)
final class ProjectDocument: NSDocument {
    private(set) var session: ProjectSession?
    /// Why this window opened, if that needs explaining.
    private(set) var note: Message.Note?

    /// What `read` found, until the window or a reload takes it. Read on the main thread, because AppKit makes a
    /// document wherever it reads it. Even a long book takes less time than two frames.
    private nonisolated let arrived = Mutex<OpenedProject?>(nil)
    /// A copy on its way to the file. AppKit writes them one after the other, in the order they were handed over.
    private nonisolated struct Leaving {
        let number: Int
        let copy: ProjectPackage
        let keeper: FileKeeper
    }

    private nonisolated let leaving = Mutex<[Leaving]>([])
    /// What came of each, until its save ends. The error is the one `FileKeeper` threw.
    private nonisolated let written = Mutex<[Int: Result<ProjectPackage, any Error>]>([:])
    private var saves = 0
    /// Telling the library, which has to be done before the app quits.
    private var noting: Task<Void, Never>?

    private var window: ProjectWindowController? { windowControllers.first as? ProjectWindowController }

    override init() {
        super.init()
        // Undo belongs to the project.
        hasUndoManager = false
    }

    // AppKit asks these from whichever thread it is on, also while saving.
    override nonisolated class var autosavesInPlace: Bool { true }
    // The project keeps its own versions. The system's would copy the whole folder again at every save.
    override nonisolated class var preservesVersions: Bool { false }
    override nonisolated func canAsynchronouslyWrite(
        to url: URL, ofType typeName: String, for operation: NSDocument.SaveOperationType
    ) -> Bool { true }

    /// A book made from a Word file has its title before it has a file.
    override var displayName: String! {
        get {
            guard fileURL == nil, let title = session?.project.title.string, !title.isEmpty else { return super.displayName }
            return title
        }
        set { super.displayName = newValue }
    }

    // MARK: Opening

    override nonisolated func read(from url: URL, ofType typeName: String) throws {
        do {
            let opened = try OpenedProject.open(url, folders: Product.folders)
            arrived.withLock { $0 = opened }
        } catch {
            throw MessageError(opening: error, name: url.deletingPathExtension().lastPathComponent)
        }
    }

    func adopt(_ opened: OpenedProject, note: Message.Note? = nil) {
        self.note = note
        let session = ProjectSession(opened)
        self.session = session
        session.observe(self) { [weak self] _ in self?.refreshEdited() }
        session.onTrouble { [weak self] in self?.window?.refreshMessages() }
        session.saveFile = { [weak self] copy in
            guard let self else { throw PackageError.fileIsGone }
            try await save(exactly: copy)
        }
        refreshEdited()
    }

    override func makeWindowControllers() {
        if session == nil, let opened = arrived.withLock({ opened in defer { opened = nil }; return opened }) {
            adopt(opened)
            noteOpenFile(opened: .now)
            if case .keptApart(let id) = opened.recovery, let copy = try? OpenedProject.openUnnamed(id, folders: Product.folders) {
                // After this window, so the writing that needs a decision is in front.
                let name = displayName ?? ""
                DispatchQueue.main.async { AppDelegate.shared?.show(copy, note: .keptApart(name)) }
            }
        }
        guard let session else { return }
        addWindowController(ProjectWindowController(session, note: note))
    }

    /// The file was changed by something else, and nothing here was waiting to be saved.
    override func revert(toContentsOf url: URL, ofType typeName: String) throws {
        try super.revert(toContentsOf: url, ofType: typeName)
        guard let session, let opened = arrived.withLock({ opened in defer { opened = nil }; return opened }) else { return }
        Task {
            await session.reload(opened)
            noteOpenFile()
            refreshEdited()
        }
    }

    /// The Finder, or the title of the window, moved or renamed the file. AppKit may say so while it is saving, and
    /// then the save has the last word.
    override nonisolated var fileURL: URL? {
        didSet {
            guard let fileURL, fileURL != oldValue else { return }
            Task { @MainActor in
                guard let session, !session.isUnnamed, self.fileURL == fileURL else { return }
                session.fileMoved(to: fileURL)
                noteOpenFile()
            }
        }
    }

    /// - Parameter opened: set when the author chose to work on this file just now.
    private func noteOpenFile(opened: Date? = nil) {
        guard let session, let fileURL, let app = AppDelegate.shared else { return }
        let earlier = noting, project = session.project.id
        noting = Task {
            await earlier?.value
            await app.library.note(fileURL, project: project, opened: opened)
        }
        if !app.isQuitting { app.openFiles.note(fileURL, project: "\(project)") }
    }

    /// The title says whether there is something to save, and AppKit decides from it when to save and what to ask.
    private func refreshEdited() {
        guard let session, AppDelegate.shared?.isQuitting != true else { return }
        let isEdited = session.isUnnamed ? !session.isBlank : session.hasUnsavedChanges
        if isEdited {
            // Told each time, because every change has to be saved, not only the first.
            updateChangeCount(.changeDone)
        } else if isDocumentEdited {
            updateChangeCount(.changeCleared)
        }
    }

    // MARK: Saving

    override func save(
        to url: URL, ofType typeName: String, for operation: NSDocument.SaveOperationType,
        completionHandler: @escaping ((any Error)?) -> Void
    ) {
        guard let session else { return completionHandler(CocoaError(.fileWriteUnknown)) }
        Task {
            // The journal first. A crash in the middle of the save then finds its way back.
            write(await session.snapshot(), to: url, ofType: typeName, for: operation) { [self] error, _ in
                window?.saveEnded(error)
                // An autosave that fails says so in the window, where the author is. A sheet would interrupt a sentence.
                completionHandler(error)
            }
        }
    }

    /// For the session, when a version has to be in the file. AppKit knows of this save like of any other. What goes
    /// wrong is thrown as it was, because whoever asked for the version says it in their own words.
    private func save(exactly copy: ProjectPackage) async throws {
        guard let fileURL, let fileType else { throw PackageError.fileIsGone }
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
            performActivity(withSynchronousWaiting: false) { [self] finished in
                write(copy, to: fileURL, ofType: fileType, for: .autosaveInPlaceOperation) { [self] error, original in
                    finished()
                    if let error { return done.resume(throwing: original ?? error) }
                    window?.saveEnded(nil)
                    done.resume()
                }
            }
        }
    }

    /// - Parameter then: told what AppKit says went wrong, and the original error.
    private func write(
        _ copy: ProjectPackage, to url: URL, ofType typeName: String, for operation: NSDocument.SaveOperationType,
        then: @escaping ((any Error)?, (any Error)?) -> Void
    ) {
        guard let session else { return then(CocoaError(.fileWriteUnknown), nil) }
        saves += 1
        let number = saves
        leaving.withLock { $0.append(Leaving(number: number, copy: copy, keeper: session.file)) }
        super.save(to: url, ofType: typeName, for: operation) { [self] error in
            // Still there if AppKit gave up before writing.
            leaving.withLock { $0.removeAll { $0.number == number } }
            let result = written.withLock { $0.removeValue(forKey: number) }
            var original: (any Error)?
            switch result {
            case .success(let saved)? where error == nil:
                self.session?.saved(saved, isNamed: true)
                noteOpenFile(opened: operation == .saveAsOperation ? .now : nil)
                refreshEdited()
            case .failure(let problem)?: original = problem
            default: break
            }
            then(error, original)
        }
    }

    /// Runs away from the main thread. The author can write on.
    override nonisolated func writeSafely(
        to url: URL, ofType typeName: String, for operation: NSDocument.SaveOperationType
    ) throws {
        guard let leaving = leaving.withLock({ $0.isEmpty ? nil : $0.removeFirst() }) else { throw CocoaError(.fileWriteUnknown) }
        unblockUserInteraction()
        let isNewPlace = operation == .saveAsOperation || operation == .saveToOperation
        do {
            let saved = try leaving.keeper.write(leaving.copy, to: url, isNewPlace: isNewPlace)
            // What the save panel's "Hide extension" says. Later saves carry it along with the file's tags.
            if operation == .saveAsOperation {
                var place = url, values = URLResourceValues()
                values.hasHiddenExtension = fileNameExtensionWasHiddenInLastRunSavePanel
                try? place.setResourceValues(values)
            }
            written.withLock { $0[leaving.number] = .success(saved) }
        } catch {
            written.withLock { $0[leaving.number] = .failure(error) }
            throw MessageError(saving: error, name: url.deletingPathExtension().lastPathComponent)
        }
    }

    /// A project without a name is saved among the app's own files, so a crash loses nothing and nothing is asked.
    override func autosave(
        withImplicitCancellability isCancellable: Bool, completionHandler: @escaping ((any Error)?) -> Void
    ) {
        guard let session, session.isUnnamed else {
            return super.autosave(withImplicitCancellability: isCancellable, completionHandler: completionHandler)
        }
        Task {
            do {
                try await session.saveUnnamed()
                updateChangeCount(.changeAutosaved)
                window?.saveEnded(nil)
                completionHandler(nil)
            } catch {
                let problem = MessageError(saving: error, name: displayName ?? "")
                window?.saveEnded(problem)
                completionHandler(problem)
            }
        }
    }

    // MARK: Closing

    /// - Returns: false if some writing is only in memory and would be lost.
    func finishForQuitting() async -> Bool {
        guard let session else { return true }
        window?.rememberPlace()
        await session.flush()
        do {
            if session.isUnnamed {
                if !session.isBlank { try await session.saveUnnamed() }
            } else if session.hasUnsavedChanges, let fileURL, let fileType {
                try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
                    save(to: fileURL, ofType: fileType, for: .autosaveInPlaceOperation) { error in
                        if let error { done.resume(throwing: error) } else { done.resume() }
                    }
                }
            }
        } catch {
            // The journal has everything, and brings it back at the next launch.
            if !session.trouble.isEmpty { return false }
        }
        await noting?.value
        await session.close(discarding: session.isUnnamed && session.isBlank)
        return true
    }

    override func close() {
        super.close()
        guard let session, AppDelegate.shared?.isQuitting != true else { return }
        AppDelegate.shared?.openFiles.forget("\(session.project.id)")
        self.session = nil
        // Without a name, closing means the author was asked and chose not to keep it, or never wrote in it.
        Task { await session.close(discarding: session.isUnnamed) }
    }
}
