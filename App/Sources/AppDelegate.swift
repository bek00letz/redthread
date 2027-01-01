import AppKit
import ProjectEditor
import ProjectModel
import ProjectSession

final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var isQuitting = false
    /// Someone opened a file to start the app. That project belongs in front.
    private var wasAskedToOpen = false
    /// How many of those files are still being opened, and what waits for them.
    private var askedToOpen = 0
    private var afterwards: [() -> Void] = []
    let openFiles = OpenFiles(folder: Product.folders.root)
    let library = ProjectLibrary(folders: Product.folders)
    /// Made when it is first asked for.
    private var madeLibraryWindow: LibraryWindowController?
    var libraryWindow: LibraryWindowController {
        if let madeLibraryWindow { return madeLibraryWindow }
        let made = LibraryWindowController(library)
        madeLibraryWindow = made
        return made
    }

    static var shared: AppDelegate? { NSApp.delegate as? AppDelegate }

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        // The first one made is the one the app uses.
        _ = DocumentController()
        NSApp.mainMenu = MainMenu.make()
        #if DEBUG
        Rehearsal.prepare()
        #endif
        // Before the first file arrives, so it can clear up.
        _ = WordOpener.shared
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        MainMenu.nameRecent()
        Product.folders.tidy()
        #if DEBUG
        if Rehearsal.start() { return }
        #endif
        reopen()
    }

    // MARK: Opening

    /// Brings back every project as it was. The first launch, and any with nothing to bring back, starts a new one.
    func reopen() {
        let unnamed = Product.folders.unnamedProjects()
        // A book that was moved to another drive takes its writing with it, if it is the one being opened right now.
        whenAskedFilesAreOpen { [self] in
            for lost in Product.folders.strandedProjects() { showMissing(lost.id, name: lost.name) }
        }
        for id in unnamed { reopenUnnamed(id) }
        let files = openFiles.all
        guard !files.isEmpty else { return openNewIfNothingIsOpen() }
        let controller = NSDocumentController.shared, inFront = wasAskedToOpen ? controller.currentDocument : nil
        var remaining = files.count
        func done() {
            remaining -= 1
            guard remaining == 0 else { return }
            openNewIfNothingIsOpen()
            inFront?.showWindows()
        }
        // The last one in the list was in front, so it is opened last.
        for entry in files {
            openFiles.open(entry) { [self] problem in
                guard let problem else { return done() }
                Task {
                    // Only the list, so this is quick. The missing file can then be shown in it.
                    await library.load()
                    handleMissing(entry, problem)
                    done()
                }
            }
        }
    }

    private func whenAskedFilesAreOpen(_ body: @escaping () -> Void) {
        if askedToOpen == 0 { body() } else { afterwards.append(body) }
    }

    private func askedFileIsDone() {
        askedToOpen -= 1
        guard askedToOpen == 0 else { return }
        let waiting = afterwards
        afterwards = []
        for body in waiting { body() }
    }

    /// Brings one to the front that has no name, opening it first if it isn't.
    func openUnnamed(_ id: ProjectID, note: Message.Note? = nil) throws {
        let open = NSDocumentController.shared.documents.first {
            ($0 as? ProjectDocument)?.session.map { $0.isUnnamed && $0.project.id == id } == true
        }
        if let open { return open.showWindows() }
        do {
            guard let opened = try OpenedProject.openUnnamed(id, folders: Product.folders) else { return }
            show(opened, note: note)
            showApart(opened.setApart, from: "")
        } catch {
            throw MessageError(openingUnnamed: error)
        }
    }

    private func reopenUnnamed(_ id: ProjectID) {
        do {
            try openUnnamed(id)
        } catch where (error as? MessageError)?.isOpenElsewhere == true {
            // Another copy of the app has it. Nobody asked for it here.
        } catch {
            pointOut(id)
        }
    }

    /// The row of a project says that it can't be read. It stays there until the author decides.
    private func pointOut(_ id: ProjectID) {
        Task {
            await library.refresh()
            libraryWindow.show(pointingAt: .unnamed(id))
        }
    }

    /// Shows writing that did not fit to its file, each a project of its own by now. After the window of that file, so
    /// what needs a decision is in front.
    func showApart(_ projects: [ProjectID], from name: String) {
        guard !projects.isEmpty else { return }
        DispatchQueue.main.async { [self] in
            for id in projects {
                // If it can't be opened now, it is in the library.
                if let opened = try? OpenedProject.openUnnamed(id, folders: Product.folders) { show(opened, note: .keptApart(name)) }
            }
        }
    }

    private func handleMissing(_ entry: OpenFiles.Entry, _ problem: any Error) {
        // Its file is gone, but this Mac may still hold writing that never reached it.
        let isMissing = (problem as? MessageError)?.isMissing == true, id = ProjectID(entry.project)
        if isMissing, let id {
            switch showMissing(id, name: entry.name) {
            case .shown, .failed: return openFiles.forget(entry)
            case .nothingThere: break
            }
        }
        let rows = library.projects.filter { $0.project != nil && $0.project == id }
        let isOpen = NSDocumentController.shared.documents.contains {
            ($0 as? ProjectDocument)?.session.map { $0.project.id == id } == true
        }
        if isMissing, isOpen, !rows.contains(where: { $0.url?.path == entry.path }) {
            // It was moved, and is open from its new place.
        } else if isMissing, let row = rows.first(where: { $0.url?.path == entry.path }) ?? rows.first {
            // Its row says what became of it, and offers to find it.
            libraryWindow.show(pointingAt: row.id)
        } else {
            present(problem)
        }
        openFiles.forget(entry)
    }

    private enum Missing { case shown, failed, nothingThere }

    /// Shows what this Mac still holds of a project whose file is gone.
    @discardableResult
    private func showMissing(_ id: ProjectID, name: String) -> Missing {
        do {
            guard let opened = try OpenedProject.openMissing(id, folders: Product.folders) else { return .nothingThere }
            show(opened, note: .fileMissing(name))
            showApart(opened.setApart, from: name)
            return .shown
        } catch OpeningFailure.isOpen {
            // Here a moment ago, or in another copy of the app.
            return .shown
        } catch {
            // It is in the library now, among those without a name.
            pointOut(id)
            return .failed
        }
    }

    private func openNewIfNothingIsOpen() {
        guard NSDocumentController.shared.documents.isEmpty, !isLibraryShown else { return }
        // A file from another app is on its way to become a book. An empty one beside it would only be in the way.
        if WordOpener.shared.isBusy { return WordOpener.shared.afterwards { [weak self] in self?.openNewIfNothingIsOpen() } }
        newProject(nil)
    }

    private var isLibraryShown: Bool { madeLibraryWindow?.window?.isVisible == true }

    private var madeSettings: SettingsWindowController?
    private var settings: SettingsWindowController {
        let window = madeSettings ?? SettingsWindowController()
        madeSettings = window
        return window
    }
    @objc func showSettings(_ sender: Any?) { settings.showWindow(sender) }
    func showModels() { settings.show(.models) }

    @objc func showLibrary(_ sender: Any?) { libraryWindow.show() }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        menu.addItem(withTitle: "New project", action: #selector(newProject(_:)), keyEquivalent: "")
        menu.addItem(withTitle: "Library", action: #selector(showLibrary(_:)), keyEquivalent: "")
        return menu
    }

    @objc func newProject(_ sender: Any?) {
        var ids = IdentityMaker()
        let language = LanguageTag(name: ExactString(Locale.preferredLanguages.first ?? "en"))
        do {
            show(try OpenedProject.new(folders: Product.folders, language: language, ids: &ids))
        } catch {
            present(error)
        }
    }

    @discardableResult
    func show(_ opened: OpenedProject, note: Message.Note? = nil) -> ProjectDocument {
        let document = ProjectDocument()
        document.fileType = Product.projectType
        document.adopt(opened, note: note)
        NSDocumentController.shared.addDocument(document)
        document.makeWindowControllers()
        document.showWindows()
        return document
    }

    func present(_ error: any Error) { NSApp.presentError(error) }

    func application(_ application: NSApplication, open urls: [URL]) {
        wasAskedToOpen = true
        askedToOpen += urls.count
        for url in urls {
            NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { [weak self] _, _, error in
                if let error { NSApp.presentError(error) }
                self?.askedFileIsDone()
            }
        }
    }

    // The app decides itself what to open, in `reopen`.
    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { false }
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        guard !hasVisibleWindows, NSDocumentController.shared.documents.isEmpty else { return true }
        // Everything was closed, so this is the moment to choose. With nothing to choose from, a new project it is.
        Task {
            await library.load()
            if library.projects.isEmpty { newProject(nil) } else { libraryWindow.show() }
        }
        return false
    }

    // MARK: Quitting

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if isQuitting { return .terminateLater }
        isQuitting = true
        let documents = NSDocumentController.shared.documents.compactMap { $0 as? ProjectDocument }
        openFiles.note(documentsBackToFront(documents))
        let books = documents.compactMap(\.book)
        Task {
            // Windows that were closed a moment ago.
            for closing in closings { await closing.value }
            closings = []
            // First everything is made safe, and only if all of it is does anything close.
            let unsafe = await Departure.prepare(books)
            let isSafe = unsafe.isEmpty && WordOpener.shared.keepForQuitting()
            if isSafe {
                for document in documents { await document.finishNoting() }
                await Departure.close(books)
                await WordOpener.shared.stopForQuitting()
            } else {
                Departure.stay(books)
                isQuitting = false
                for document in documents { document.refreshEdited() }
                // The window that keeps the app open says why.
                documents.first { document in unsafe.contains { $0 === document.session } }?.showWindows()
            }
            NSApp.reply(toApplicationShouldTerminate: isSafe)
        }
        return .terminateLater
    }

    private var closings: [Task<Void, Never>] = []
    /// Quitting waits for windows that are still putting their writing away.
    func isClosing(_ closing: Task<Void, Never>) { closings.append(closing) }

    private func documentsBackToFront(_ documents: [ProjectDocument]) -> [ProjectDocument] {
        let order = NSApp.orderedWindows.reversed().compactMap { $0.windowController?.document as? ProjectDocument }
        return order + documents.filter { document in !order.contains { $0 === document } }
    }

    // MARK: Text size

    /// One size for the whole app, remembered.
    var textSize: CGFloat {
        get {
            let saved = UserDefaults.standard.double(forKey: "TextSize")
            return PageLook.sizes.contains(CGFloat(saved)) ? CGFloat(saved) : PageLook.usualSize
        }
        set {
            UserDefaults.standard.set(Double(newValue), forKey: "TextSize")
            for document in NSDocumentController.shared.documents {
                for case let window as ProjectWindowController in document.windowControllers { window.applyTextSize() }
            }
            madeLibraryWindow?.applyTextSize()
            madeSettings?.applyTextSize()
        }
    }

    /// The menu that this is chosen from has brought everything back already.
    @objc func toggleOnlyPage(_ sender: Any?) { PageAlone.isWanted.toggle() }

    @objc func makeTextBigger(_ sender: Any?) { step(1) }
    @objc func makeTextSmaller(_ sender: Any?) { step(-1) }
    @objc func makeTextUsual(_ sender: Any?) { textSize = PageLook.usualSize }

    private func step(_ change: Int) {
        guard let index = PageLook.sizes.firstIndex(of: textSize), PageLook.sizes.indices.contains(index + change) else { return }
        textSize = PageLook.sizes[index + change]
    }
}

extension AppDelegate: NSMenuItemValidation {
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        // Pages are as large as there is room for them, and the size of their letters is that of the printed book.
        let isReading = ProjectSplitController.inFront?.reading.isOpen == true
        switch item.action {
        case #selector(makeTextBigger(_:)), #selector(makeTextSmaller(_:)), #selector(makeTextUsual(_:)): if isReading { return false }
        default: break
        }
        switch item.action {
        case #selector(makeTextBigger(_:)): return textSize != PageLook.sizes.last
        case #selector(makeTextSmaller(_:)): return textSize != PageLook.sizes.first
        case #selector(makeTextUsual(_:)): return textSize != PageLook.usualSize
        case #selector(toggleOnlyPage(_:)): item.state = PageAlone.isWanted ? .on : .off
        default: break
        }
        return true
    }
}
