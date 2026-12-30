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
    /// The copy being saved, and what came of it.
    private nonisolated let leaving = Mutex<(copy: ProjectPackage, keeper: FileKeeper)?>(nil)
    private nonisolated let written = Mutex<ProjectPackage?>(nil)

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
        refreshEdited()
    }

    override func makeWindowControllers() {
        if session == nil, let opened = arrived.withLock({ opened in defer { opened = nil }; return opened }) {
            adopt(opened)
            noteOpenFile()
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
            refreshEdited()
        }
    }

    private func noteOpenFile() {
        guard let session, let fileURL, AppDelegate.shared?.isQuitting != true else { return }
        AppDelegate.shared?.openFiles.note(fileURL, project: "\(session.project.id)")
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
            let copy = await session.snapshot()
            leaving.withLock { $0 = (copy, session.file) }
            finishSaving(to: url, ofType: typeName, for: operation, completionHandler: completionHandler)
        }
    }

    private func finishSaving(
        to url: URL, ofType typeName: String, for operation: NSDocument.SaveOperationType,
        completionHandler: @escaping ((any Error)?) -> Void
    ) {
        super.save(to: url, ofType: typeName, for: operation) { [self] error in
            if error == nil, let saved = written.withLock({ saved in defer { saved = nil }; return saved }) {
                session?.saved(saved, isNamed: true)
                noteOpenFile()
                refreshEdited()
            }
            window?.saveEnded(error)
            // An autosave that fails says so in the window, where the author is. A sheet would interrupt a sentence.
            completionHandler(error)
        }
    }

    /// Runs away from the main thread. The author can write on.
    override nonisolated func writeSafely(
        to url: URL, ofType typeName: String, for operation: NSDocument.SaveOperationType
    ) throws {
        guard let leaving = leaving.withLock({ $0 }) else { throw CocoaError(.fileWriteUnknown) }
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
            written.withLock { $0 = saved }
        } catch {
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
