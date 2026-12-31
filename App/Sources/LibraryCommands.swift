import AppKit
import ProjectModel
import ProjectSession
import UniformTypeIdentifiers

/// What can be done with a project in the library. Only "Move to the Trash" touches its file.
extension LibraryListController {
    // MARK: Opening

    func open(_ project: LibraryProject) {
        if project.opensCopy { return openCopy(project) }
        // It can't be read right now, so there is nothing to open. Perhaps it can by now.
        if project.isOnlyWriting { return refresh() }
        if project.isMissing { return find(project) }
        // Pressed twice, it still opens once.
        guard opening[project.id] == nil else { return }
        switch project.id {
        case .unnamed(let id):
            do {
                try AppDelegate.shared?.openUnnamed(id)
                view.window?.close()
            } catch {
                explain(error, project.shownTitle)
                refresh()
            }
        case .waiting: break
        case .file:
            let library = self.library, id = project.id
            opening[id] = Task { [weak self] in
                defer {
                    self?.opening[id] = nil
                    self?.slow.remove(id)
                }
                do {
                    let url = try await library.locate(id)
                    if project.state == .notDownloaded, try await !library.download(url) { return }
                    if Task.isCancelled { return }
                    try await Self.openDocument(url)
                    self?.view.window?.close()
                } catch {
                    self?.explain(error, project.shownTitle)
                    self?.refresh()
                }
            }
            // Most files open at once. Only a slow one says what is going on.
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(700))
                if let self, opening[id] != nil { slow.insert(id) }
            }
        }
    }

    /// The author goes on with writing whose file isn't here. That stays where it is and comes back in its own file later.
    func openCopy(_ project: LibraryProject) {
        guard let writing = project.unsaved else { return }
        Task {
            do {
                try AppDelegate.shared?.openUnnamed(try await library.copyUnsaved(writing), note: .copyOfUnsaved(project.shownTitle))
                view.window?.close()
            } catch {
                explain(error, project.shownTitle)
                refresh()
            }
        }
    }

    private static func openDocument(_ url: URL) async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
            NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
                if let error { done.resume(throwing: error) } else { done.resume() }
            }
        }
    }

    /// The button in a row that needs something.
    func help(_ project: LibraryProject) {
        if project.opensCopy { openCopy(project) } else if project.isMissing, !project.isOnlyWriting { find(project) } else { refresh() }
    }

    // MARK: Adding and finding

    @objc func addProject(_ sender: Any?) {
        let panel = panel("Add", "Choose projects for the list. Their files stay where they are. A Word, Pages or Fountain file becomes a new book.")
        panel.allowedContentTypes += OpenableFiles.texts
        panel.allowsMultipleSelection = true
        choose(with: panel) { [weak self] in self?.add($0) }
    }

    func add(_ files: [URL]) {
        for url in files where !OpenableFiles.isProject(url) { WordOpener.shared.open(url, from: view.window) }
        Task {
            for url in files where OpenableFiles.isProject(url) {
                do { mark(try await library.add(url)) } catch { explain(error, url.deletingPathExtension().lastPathComponent) }
            }
        }
    }

    func find(_ project: LibraryProject) {
        let title = project.shownTitle
        let panel = panel("Choose", "Show where \(Quoted.name(title)) is now.")
        panel.directoryURL = project.url?.deletingLastPathComponent()
        choose(with: panel) { [weak self] files in
            guard let self, let url = files.first else { return }
            Task {
                do { self.mark(try await self.library.find(project.id, at: url)) } catch { self.explain(error, title) }
            }
        }
    }

    private func panel(_ button: String, _ message: String) -> NSOpenPanel {
        let panel = NSOpenPanel()
        panel.prompt = button
        panel.message = message
        panel.canChooseDirectories = false
        if let type = UTType(Product.projectType) { panel.allowedContentTypes = [type] }
        return panel
    }

    private func choose(with panel: NSOpenPanel, _ then: @escaping ([URL]) -> Void) {
        guard let window = view.window else { return }
        panel.beginSheetModal(for: window) { if $0 == .OK { then(panel.urls) } }
    }

    // MARK: Taking away

    /// The file stays, so nothing is asked, and Undo puts the row back.
    func takeOff(_ project: LibraryProject) {
        Task {
            do {
                let row = projects.firstIndex { $0.id == project.id }
                let removed = try await library.remove(project.id)
                noteUndo(removed, project)
                say("\(project.shownTitle) is off the list. Its file is still there.")
                if let row, let next = projects.indices.contains(row) ? projects[row] : projects.last { mark(next.id) }
            } catch {
                explain(error, project.shownTitle)
            }
        }
    }

    private func noteUndo(_ removed: ProjectLibrary.Removed, _ project: LibraryProject) {
        undoer.registerUndo(withTarget: self) { list in
            MainActor.assumeIsolated {
                list.undoer.registerUndo(withTarget: list) { list in MainActor.assumeIsolated { list.takeOff(project) } }
                Task {
                    await list.library.putBack(removed)
                    list.mark(project.id)
                }
            }
        }
        undoer.setActionName("taking \(Quoted.name(project.shownTitle)) off the list")
    }

    @objc func undo(_ sender: Any?) { undoer.undo() }
    @objc func redo(_ sender: Any?) { undoer.redo() }

    func moveToTrash(_ project: LibraryProject) {
        guard !project.isMissing || project.isOnlyWriting, let window = view.window else { return NSSound.beep() }
        let alert = NSAlert(), title = Quoted.name(project.shownTitle)
        alert.messageText = "Move \(title) to the Trash?"
        if project.isOnlyWriting {
            alert.informativeText = "This is writing that is only on this Mac. Until you empty the Trash you can get it back. Its file, if there still is one, isn’t touched."
        } else if let url = project.url {
            let folder = Quoted.name(url.deletingLastPathComponent().lastPathComponent)
            alert.informativeText = "This moves its file, \(Quoted.name(url.deletingPathExtension().lastPathComponent)) in \(folder). Until you empty the Trash you can put it back."
        } else {
            alert.informativeText = "It has no name yet, so this is the only copy. Until you empty the Trash you can get it back."
        }
        alert.addButton(withTitle: "Move to the Trash").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1B}"
        alert.beginSheetModal(for: window) { [weak self] answer in
            guard answer == .alertFirstButtonReturn, let self else { return }
            Task {
                do {
                    try await self.library.moveToTrash(project.id, at: project.url)
                    self.say("\(project.shownTitle) is in the Trash.")
                } catch {
                    self.explain(error, project.shownTitle)
                    self.refresh()
                }
            }
        }
    }

    func showInFinder(_ project: LibraryProject) {
        Task {
            do { NSWorkspace.shared.activateFileViewerSelecting([try await library.locate(project.id)]) } catch {
                explain(error, project.shownTitle)
            }
        }
    }

    // MARK: What a row offers

    private struct Offer {
        let title: String
        var note: String?
        var key = ""
        let act: (LibraryListController, LibraryProject) -> Void
    }

    /// The one list of what can be done with a project, for the menu of its row and for VoiceOver.
    private func offers(_ project: LibraryProject) -> [[Offer]] {
        let hasFile = project.url != nil && !project.isOnlyWriting
        var first: [Offer] = [], second: [Offer] = []
        if project.opensCopy { first.append(Offer(title: "Open a copy", note: "The writing stays kept for its file", key: "\r") { $0.openCopy($1) }) }
        if project.isOnlyWriting {
            second.append(Offer(title: "Move to the Trash…", note: "Only the writing on this Mac") { $0.moveToTrash($1) })
            return [first, second].filter { !$0.isEmpty }
        }
        if project.isMissing {
            first.append(Offer(title: "Find it…", key: project.opensCopy ? "" : "\r") { $0.find($1) })
        } else {
            first.append(Offer(title: "Open", key: "\r") { $0.open($1) })
            if hasFile { first.append(Offer(title: "Show in Finder") { $0.showInFinder($1) }) }
        }
        if hasFile { second.append(Offer(title: "Take off the list", note: "Its file stays where it is", key: "\u{8}") { $0.takeOff($1) }) }
        if !project.isMissing { second.append(Offer(title: "Move to the Trash…", note: hasFile ? "Moves the file itself" : nil) { $0.moveToTrash($1) }) }
        return [first, second].filter { !$0.isEmpty }
    }

    func menu(for id: LibraryProject.ID) -> NSMenu {
        let menu = NSMenu()
        withProject(id) { _, project in
            for (index, group) in offers(project).enumerated() {
                if index > 0 { menu.addItem(.separator()) }
                for offer in group {
                    let item = MenuAction { [weak self] in self?.withProject(id, offer.act) }.item(offer.title, offer.key)
                    item.subtitle = offer.note
                    menu.addItem(item)
                }
            }
        }
        return menu
    }

    func spokenActions(_ id: LibraryProject.ID) -> [NSAccessibilityCustomAction] {
        guard let project = projects.first(where: { $0.id == id }) else { return [] }
        return offers(project).joined().map { offer in
            NSAccessibilityCustomAction(name: [offer.title, offer.note].compactMap { $0 }.joined(separator: ". ")) { [weak self] in
                MainActor.assumeIsolated { self?.withProject(id, offer.act) }
                return true
            }
        }
    }

    // MARK: Saying things

    private func say(_ text: String) {
        NSAccessibility.post(element: view.window ?? NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue,
        ])
    }

    private func explain(_ error: any Error, _ name: String) {
        guard let window = view.window else { return }
        if let failure = error as? LibraryFailure { return failure.words(about: name, app: Product.name).show(on: window) }
        NSAlert(error: error).beginSheetModal(for: window)
    }
}

extension LibraryListController: NSMenuDelegate, NSMenuItemValidation {
    /// The menu of the row that was clicked on with the other button.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard projects.indices.contains(table.clickedRow) else { return }
        for item in self.menu(for: projects[table.clickedRow].id).items {
            item.menu?.removeItem(item)
            menu.addItem(item)
        }
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(undo(_:)):
            item.title = undoer.canUndo ? "Undo \(undoer.undoActionName)" : "Undo"
            return undoer.canUndo
        case #selector(redo(_:)):
            item.title = undoer.canRedo ? "Redo \(undoer.redoActionName)" : "Redo"
            return undoer.canRedo
        default: return true
        }
    }
}

/// What a menu item does. The item keeps it, because a menu item does not keep its target.
private final class MenuAction: NSObject {
    private let run: () -> Void

    init(_ run: @escaping () -> Void) { self.run = run }

    func item(_ title: String, _ key: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(act), keyEquivalent: key)
        item.keyEquivalentModifierMask = []
        item.target = self
        item.representedObject = self
        return item
    }

    @objc private func act() { run() }
}
