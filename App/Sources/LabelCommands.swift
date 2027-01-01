import AppKit
import ProjectModel
import ProjectSession

/// Labels, the rows shown, and the word count. The menus and the bottom of the sidebar end here.
extension ProjectSplitController {
    // MARK: Labels

    /// Labels are in sight only in a book that has them, and as long as only the rows with one are shown.
    var usesLabels: Bool { session.project.usesLabels || sidebar.filter != nil }

    func offerLabels() { sidebar.footer.offersFilter = usesLabels }

    /// From a menu item that carries a `RowLabel`.
    @objc func setRowLabel(_ sender: Any?) {
        guard let choice = (sender as? NSMenuItem)?.representedObject as? RowLabel, let item = target(sender),
              session.canChange(item.id) else { return NSSound.beep() }
        editor?.finishTyping()
        do { try session.chooseLabel(choice.label, of: item.id, at: editor?.selection) } catch { NSSound.beep() }
    }

    @objc func editLabels(_ sender: Any?) {
        editor?.finishTyping()
        presentAsSheet(LabelEditor(session))
    }

    /// From a menu item that carries a `LabelID`.
    @objc func showOnly(_ sender: Any?) {
        guard let label = (sender as? NSMenuItem)?.representedObject as? LabelID else { return }
        if !isSidebarShown { toggleSidebar(sender) }
        show(only: label)
    }

    @objc func showEveryRow(_ sender: Any?) { show(only: nil) }

    func show(only id: LabelID?) {
        uncoverSidebar()
        // Letters just typed can still be waiting to be listed.
        contents.update(session.project)
        sidebar.show(contents, only: session.project.labels.first { $0.id == id })
        offerLabels()
        followCaret()
        guard sidebar.filter != nil else { return }
        let count = id.map(contents.count(of:)) ?? 0
        NSAccessibility.post(element: NSApp.mainWindow ?? NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: count == 1 ? "One row is shown" : "\(count) rows are shown",
            .priority: NSAccessibilityPriorityLevel.medium.rawValue,
        ])
    }

    /// Whether a command about labels can be used, and its tick.
    func isLabelAvailable(_ item: NSMenuItem) -> Bool {
        switch item.representedObject {
        case let choice as RowLabel:
            let row = target(item)
            let isOn = choice.label.map { label in row?.labels.contains { $0.id == label } == true } ?? (row?.labels.isEmpty == true)
            item.state = isOn ? .on : .off
            return row.map { session.canChange($0.id) } ?? false
        case let label as LabelID: item.state = sidebar.filter?.id == label ? .on : .off
        default: item.state = sidebar.filter == nil ? .on : .off
        }
        return true
    }

    // MARK: Words

    @objc func showWordCount(_ sender: Any?) { showWords(.counts) }
    @objc func showWritingHistory(_ sender: Any?) { showWords(.history) }

    /// - Parameter isButton: the count in the sidebar was clicked, not a command chosen.
    func showWords(_ page: WordsPanel.Page, isButton: Bool = false) {
        if isButton, words.wasClosedByThisClick { return }
        editor?.finishTyping()
        // The count is at the bottom of the sidebar, below the list of a search.
        uncoverSidebar()
        if !isSidebarShown {
            toggleSidebar(nil)
            view.layoutSubtreeIfNeeded()
        }
        showWords()
        words.toggle(page, isButton: isButton)
    }

    /// Counts again what changed, away from the main thread.
    func countWords() {
        let project = session.project
        counting?.cancel()
        counting = Task { [weak self, counter] in
            let new = await counter.count(project)
            guard let self, !Task.isCancelled else { return }
            counts = new
            showWords()
        }
    }

    /// The line at the bottom of the sidebar, and what opens from it.
    func showWords() {
        guard let counts else { return }
        let project = session.project, section = editor.flatMap { project.sections[$0.section] == nil ? nil : $0.section }
        sidebar.footer.show(WordLine(counts, in: project, at: section))
        let scene = editor?.scene.flatMap { scene in
            section.flatMap { contents.item(.scene(scene, in: $0)) == nil ? nil : scene }
        }
        words.update(counts, at: section, scene: scene)
    }
}
