import AppKit
import ProjectEditor
import ProjectModel
import ProjectSession

final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var isQuitting = false
    /// Someone opened a file to start the app. That project belongs in front.
    private var wasAskedToOpen = false
    let openFiles = OpenFiles(folder: Product.folders.root)

    static var shared: AppDelegate? { NSApp.delegate as? AppDelegate }

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        NSApp.mainMenu = MainMenu.make()
        #if DEBUG
        Rehearsal.prepare()
        #endif
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Product.folders.tidy()
        #if DEBUG
        if Rehearsal.start() { return }
        #endif
        reopen()
    }

    // MARK: Opening

    /// Brings back every project as it was. The first launch, and any with nothing to bring back, starts a new one.
    private func reopen() {
        for id in Product.folders.unnamedProjects() { openUnnamed(id) }
        let files = openFiles.all
        guard !files.isEmpty else { return openNewIfNothingIsOpen() }
        let controller = NSDocumentController.shared, inFront = wasAskedToOpen ? controller.currentDocument : nil
        var remaining = files.count
        // The last one in the list was in front, so it is opened last.
        for entry in files {
            openFiles.open(entry) { [self] problem in
                if let problem { handleMissing(entry, problem) }
                remaining -= 1
                if remaining == 0 {
                    openNewIfNothingIsOpen()
                    inFront?.showWindows()
                }
            }
        }
    }

    private func openUnnamed(_ id: ProjectID) {
        do {
            if let opened = try OpenedProject.openUnnamed(id, folders: Product.folders) { show(opened) }
        } catch {
            present(error)
        }
    }

    private func handleMissing(_ entry: OpenFiles.Entry, _ problem: any Error) {
        // Its file is gone, but this Mac may still hold writing that never reached it.
        let isMissing = (problem as? MessageError)?.isMissing == true
        if isMissing, let id = ProjectID(entry.project), let opened = try? OpenedProject.openMissing(id, folders: Product.folders) {
            show(opened, note: .fileMissing(entry.name))
        } else {
            present(problem)
        }
        openFiles.forget(entry.project)
    }

    private func openNewIfNothingIsOpen() {
        if NSDocumentController.shared.documents.isEmpty { newProject(nil) }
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
        for url in urls {
            NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
                if let error { NSApp.presentError(error) }
            }
        }
    }

    // The app decides itself what to open, in `reopen`.
    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { false }
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows, NSDocumentController.shared.documents.isEmpty { newProject(nil) }
        return true
    }

    // MARK: Quitting

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if isQuitting { return .terminateLater }
        isQuitting = true
        let documents = NSDocumentController.shared.documents.compactMap { $0 as? ProjectDocument }
        openFiles.note(documentsBackToFront(documents))
        Task {
            var isSafe = true
            for document in documents {
                if await document.finishForQuitting() == false { isSafe = false }
            }
            // Only if neither the file nor the journal could be written is there anything to lose.
            isQuitting = isSafe
            NSApp.reply(toApplicationShouldTerminate: isSafe)
        }
        return .terminateLater
    }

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
        }
    }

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
        switch item.action {
        case #selector(makeTextBigger(_:)): textSize != PageLook.sizes.last
        case #selector(makeTextSmaller(_:)): textSize != PageLook.sizes.first
        case #selector(makeTextUsual(_:)): textSize != PageLook.usualSize
        default: true
        }
    }
}
