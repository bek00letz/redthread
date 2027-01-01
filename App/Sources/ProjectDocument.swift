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
    /// The same for a project that is open already. Its journal is in use, so only the file is read.
    private nonisolated let fresh = Mutex<ProjectPackage?>(nil)
    private nonisolated let isOpen = Atomic(false)
    /// A copy on its way to the file. AppKit writes them one after the other, in the order they were handed over.
    private nonisolated struct Leaving {
        let number: Int
        let copy: ProjectPackage
        let keeper: FileKeeper
        /// The journal first. A crash in the middle of the save then finds its way back.
        let waitForJournal: @Sendable () -> Void
    }

    private nonisolated let leaving = Mutex<[Leaving]>([])
    /// What came of each, until its save ends. The error is the one `FileKeeper` threw.
    private nonisolated let written = Mutex<[Int: Result<ProjectPackage, any Error>]>([:])
    private var saves = 0
    private var isSavingCopy = false
    /// Telling the library, which has to be done before the app quits.
    private var noting: Task<Void, Never>?
    private var notedURL: URL?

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

    /// A book made from a file has its title before it has a file.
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
            if isOpen.load(ordering: .relaxed) {
                let package = try ProjectPackage.open(url)
                fresh.withLock { $0 = package }
            } else {
                let opened = try OpenedProject.open(url, folders: Product.folders)
                arrived.withLock { $0 = opened }
            }
        } catch {
            throw MessageError(opening: error, name: url.deletingPathExtension().lastPathComponent)
        }
    }

    func adopt(_ opened: OpenedProject, note: Message.Note? = nil) {
        self.note = note
        let session = ProjectSession(opened)
        self.session = session
        isOpen.store(true, ordering: .relaxed)
        session.observe(self) { [weak self] _ in self?.refreshEdited() }
        session.onTrouble { [weak self] in
            self?.refreshEdited()
            self?.window?.refreshMessages()
        }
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
            AppDelegate.shared?.showApart(opened.setApart, from: displayName ?? "")
        }
        guard let session else { return }
        // A new window asks once, and would say "Edited" from then on. See `windowControllers`.
        updateChangeCount(.changeCleared)
        addWindowController(ProjectWindowController(session, note: note))
        refreshEdited()
    }

    /// The file was changed by something else. If nothing here waits to be saved, this is simply how the project is now.
    /// Otherwise the author has just chosen the file, and what is here is kept in it as a version first.
    override func revert(toContentsOf url: URL, ofType typeName: String) throws {
        guard let session else { return try super.revert(toContentsOf: url, ofType: typeName) }
        if session.hasUnsavedChanges { return try goBack(to: url, session) }
        try super.revert(toContentsOf: url, ofType: typeName)
        // Nothing can be typed between the question above and this.
        guard let package = fresh.withLock({ fresh in defer { fresh = nil }; return fresh }) else { return }
        // A part the author had stopped waiting for came after all, and what they kept has to be a version first.
        if session.hasToBeKept(before: package) { return goBack(to: package, session, keeping: "Before the newer part") }
        session.reload(package)
        noteOpenFile()
        refreshEdited()
        window?.refreshMessages()
    }

    private func goBack(to url: URL, _ session: ProjectSession) throws {
        let name = url.deletingPathExtension().lastPathComponent, package: ProjectPackage
        do { package = try ProjectPackage.open(url) } catch { throw MessageError(opening: error, name: name) }
        // AppKit compares this before it saves. It is the file as it was just read.
        fileModificationDate = try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
        goBack(to: package, session, keeping: "Before going back to the file")
    }

    private func goBack(to package: ProjectPackage, _ session: ProjectSession, keeping name: String) {
        Task {
            do throws(VersionFailure) {
                try await session.goBack(to: package, keeping: name)
                window?.saveEnded(nil)
            } catch {
                if let window = windowForSheet { error.words(.bringingBack(nil), app: Product.name).show(on: window) }
            }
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
                window?.refreshMessages()
            }
        }
    }

    /// - Parameter opened: set when the author chose to work on this file just now.
    private func noteOpenFile(opened: Date? = nil) {
        guard let session, let fileURL, let app = AppDelegate.shared else { return }
        let earlier = noting, project = session.project.id, notedURL = notedURL
        self.notedURL = fileURL
        noting = Task {
            await earlier?.value
            await app.library.note(fileURL, project: project, opened: opened)
        }
        if !app.isQuitting { app.openFiles.note(fileURL, project: "\(project)", earlier: notedURL) }
    }

    /// The title says whether there is something to save, and AppKit decides from it when to save and what to ask.
    func refreshEdited() {
        guard let session, AppDelegate.shared?.isQuitting != true else { return }
        let isEdited = session.isUnnamed ? !session.isBlank : session.needsSaving
        if isEdited {
            // Told each time, because every change has to be saved, not only the first.
            updateChangeCount(.changeDone)
        } else if isDocumentEdited {
            updateChangeCount(.changeCleared)
        }
    }

    /// While AppKit notes a change, it tells every window, only for "Edited" under the title. That word would come and go
    /// while someone writes, and the title would shrink and move for it each time. A save that fails has a message. So
    /// there is no window to tell. The document itself knows all of it, and saves and asks as always.
    private var isNoting = false
    override var windowControllers: [NSWindowController] { isNoting ? [] : super.windowControllers }

    override func updateChangeCount(_ change: NSDocument.ChangeType) {
        isNoting = true
        defer { isNoting = false }
        super.updateChangeCount(change)
    }

    override func updateChangeCount(withToken token: Any, for operation: NSDocument.SaveOperationType) {
        isNoting = true
        defer { isNoting = false }
        super.updateChangeCount(withToken: token, for: operation)
    }

    // While AppKit looks for something to ask before quitting. See `ProjectApplication`.
    override var isDocumentEdited: Bool { !ProjectApplication.isLookingForQuestions && super.isDocumentEdited }
    override var hasUnautosavedChanges: Bool { !ProjectApplication.isLookingForQuestions && super.hasUnautosavedChanges }

    // MARK: Saving

    /// For when the file can't take what is here. A copy goes beside it, under a name that says so.
    func saveCopy() {
        isSavingCopy = true
        if session?.isEditable == false {
            // The damaged file stays as it is, and the copy opens in a window of its own.
            runModalSavePanel(for: .saveToOperation, delegate: nil, didSave: nil, contextInfo: nil)
        } else {
            saveAs(nil)
        }
    }

    /// For parts that something may still be to come for. If the save fails, everything is as it was, and the bar stays.
    func keepWhatIsHere() {
        guard let session else { return }
        Task {
            do throws(VersionFailure) {
                try await session.keepWhatIsHere(naming: ProjectSession.keptName)
                window?.saveEnded(nil)
            } catch {
                if let window = windowForSheet { error.words(.keeping, app: Product.name).show(on: window) }
            }
            refreshEdited()
        }
    }

    override func prepareSavePanel(_ savePanel: NSSavePanel) -> Bool {
        if isSavingCopy, let name = fileURL?.deletingPathExtension().lastPathComponent {
            savePanel.nameFieldStringValue = "\(name) copy"
        }
        isSavingCopy = false
        return super.prepareSavePanel(savePanel)
    }

    override func save(
        to url: URL, ofType typeName: String, for operation: NSDocument.SaveOperationType,
        completionHandler: @escaping ((any Error)?) -> Void
    ) {
        guard let session else { return completionHandler(CocoaError(.fileWriteUnknown)) }
        // Nothing may be waited for here. AppKit takes a save only within the call that asks for it, and one that came back later
        // would wait for itself. Closing the window would then stop the app for good.
        let copy = session.copyToSave()
        write(copy.package, to: url, ofType: typeName, for: operation, after: copy.waitForJournal) { [self] error, _ in
            window?.saveEnded(error)
            // An autosave that fails says so in the window, where the author is. A sheet would interrupt a sentence.
            completionHandler(error)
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

    /// - Parameters:
    ///   - waiting: what has to be done before the file is written. Runs away from the main thread and must not need it.
    ///   - then: told what AppKit says went wrong, and the original error.
    private func write(
        _ copy: ProjectPackage, to url: URL, ofType typeName: String, for operation: NSDocument.SaveOperationType,
        after waiting: @escaping @Sendable () -> Void = {}, then: @escaping ((any Error)?, (any Error)?) -> Void
    ) {
        guard let session else { return then(CocoaError(.fileWriteUnknown), nil) }
        saves += 1
        let number = saves
        let keeper = operation == .saveToOperation ? session.fileForCopy() : session.file
        leaving.withLock { $0.append(Leaving(number: number, copy: copy, keeper: keeper, waitForJournal: waiting)) }
        super.save(to: url, ofType: typeName, for: operation) { [self] error in
            // Still there if AppKit gave up before writing.
            leaving.withLock { $0.removeAll { $0.number == number } }
            let result = written.withLock { $0.removeValue(forKey: number) }
            var original: (any Error)?
            switch result {
            case .success? where error == nil && operation == .saveToOperation:
                NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
                    if let error { NSApp.presentError(error) }
                }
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
        leaving.waitForJournal()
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
        guard let writing = session.startSavingUnnamed() else { return completionHandler(nil) }
        nonisolated(unsafe) let completionHandler = completionHandler
        Task.detached { [self] in
            let result = await writing.result
            // Not the main actor: while AppKit waits for this save on the main thread, only this gets through.
            continueAsynchronousWorkOnMainThread { MainActor.assumeIsolated { self.autosaved(result, completionHandler) } }
        }
    }

    private func autosaved(_ result: Result<ProjectPackage, any Error>, _ completionHandler: ((any Error)?) -> Void) {
        switch result {
        case .success(let copy):
            session?.savedUnnamed(copy)
            updateChangeCount(.changeAutosaved)
            // Written on meanwhile, so there is something to save again.
            if session?.hasUnsavedChanges == true { updateChangeCount(.changeDone) }
            window?.saveEnded(nil)
            completionHandler(nil)
        case .failure(let error):
            let problem = MessageError(saving: error, name: displayName ?? "")
            window?.saveEnded(problem)
            completionHandler(problem)
        }
    }

    // MARK: Closing

    /// How this project is saved before the app quits. Its journal is enough if that fails.
    var book: Departure.Book? {
        guard let session else { return nil }
        window?.rememberPlace()
        return Departure.Book(session) { [self] in
            if session.isUnnamed { return try await session.saveUnnamed() }
            guard let fileURL, let fileType else { throw PackageError.fileIsGone }
            try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
                save(to: fileURL, ofType: fileType, for: .autosaveInPlaceOperation) { error in
                    if let error { done.resume(throwing: error) } else { done.resume() }
                }
            }
        }
    }

    func finishNoting() async { await noting?.value }

    /// Whoever asked whether the window may close, until they have the answer.
    private struct Asking {
        let delegate: NSObject
        let answer: Selector
        let context: UnsafeMutableRawPointer?
        /// The author was asked whether to keep a project without a name.
        let isQuestion: Bool
    }

    private var asking: [Asking] = []
    /// They said no.
    private var isUnwanted = false

    /// AppKit asks the author, saves, and says what came of it. Only then is it known whether closing would lose
    /// anything, and only then is "Delete" really what they chose.
    override func canClose(withDelegate delegate: Any, shouldClose: Selector?, contextInfo: UnsafeMutableRawPointer?) {
        refreshEdited()
        guard let delegate = delegate as? NSObject, let shouldClose, let session else {
            return super.canClose(withDelegate: delegate, shouldClose: shouldClose, contextInfo: contextInfo)
        }
        asking.append(Asking(
            delegate: delegate, answer: shouldClose, context: contextInfo, isQuestion: session.isUnnamed && isDocumentEdited
        ))
        super.canClose(withDelegate: self, shouldClose: #selector(document(_:shouldClose:contextInfo:)), contextInfo: nil)
    }

    @objc private func document(_ document: NSDocument, shouldClose: Bool, contextInfo: UnsafeMutableRawPointer?) {
        guard !asking.isEmpty else { return }
        let asked = asking.removeFirst()
        guard shouldClose, let session else { return answer(asked, shouldClose) }
        // With a name by now, they chose to save it.
        let isUnwanted = asked.isQuestion && session.isUnnamed
        Task {
            let mayClose = await Departure.mayClose(session, isUnwanted: isUnwanted)
            self.isUnwanted = isUnwanted
            answer(asked, mayClose)
            self.isUnwanted = false
            if !mayClose { window?.refreshMessages() }
        }
    }

    private func answer(_ asked: Asking, _ shouldClose: Bool) {
        typealias Answer = @convention(c) (NSObject, Selector, NSDocument, Bool, UnsafeMutableRawPointer?) -> Void
        let answer = unsafeBitCast(asked.delegate.method(for: asked.answer), to: Answer.self)
        answer(asked.delegate, asked.answer, self, shouldClose, asked.context)
    }

    override func close() {
        super.close()
        guard let session, let app = AppDelegate.shared, !app.isQuitting else { return }
        app.openFiles.forget("\(session.project.id)", at: notedURL)
        self.session = nil
        // Only what the author said they don't want goes to the Trash. Everything else is there again next time.
        let isUnwanted = isUnwanted
        app.isClosing(Task {
            // Its file is gone, so what was not saved is a project without a name now.
            if await session.close(discarding: isUnwanted) != nil { await app.library.refresh() }
        })
    }
}
