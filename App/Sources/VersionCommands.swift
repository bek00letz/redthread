import AppKit
import ProjectModel
import ProjectSession

/// Saving a version by hand, and going to the older ones and back.
extension ProjectWindowController: NSMenuItemValidation {
    @objc func saveVersion(_ sender: Any?) {
        guard let window, window.attachedSheet == nil else { return }
        split.editor?.finishTyping()
        let alert = NSAlert()
        alert.messageText = "Save a version"
        alert.informativeText = "It keeps the whole project as it is now. You can look back at it, or bring it back, at any time."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 230, height: 24))
        field.placeholderString = "Name, such as First draft"
        field.setAccessibilityLabel("Name of the version")
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window) { [weak self] answer in
            guard answer == .alertFirstButtonReturn else { return }
            self?.saveVersion(named: field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    private func saveVersion(named name: String) {
        Task {
            do throws(VersionFailure) {
                try await session.saveVersion(named: name)
                NSAccessibility.post(element: window ?? NSApp as Any, notification: .announcementRequested, userInfo: [
                    .announcement: "Version saved", .priority: NSAccessibilityPriorityLevel.medium.rawValue,
                ])
                if let versions { versions.refreshList() } else { say(.versionSaved(name)) }
            } catch {
                if let window { error.words(.saving, app: Product.name).show(on: window) }
            }
        }
    }

    @objc func showVersions(_ sender: Any?) {
        guard isWriting, let window else { return }
        split.putAway()
        let versions = VersionsController(session, at: split.editor?.place)
        self.versions = versions
        versions.onLeave = { [weak self] _ in self?.leaveVersions() }
        let toolbar = NSToolbar(identifier: "Versions")
        versionsToolbar.versions = versions
        toolbar.delegate = versionsToolbar
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        exchange(versions, toolbar, in: window)
        window.subtitle = "Older versions"
        versions.focus()
    }

    /// The writing was only out of sight, so it is on the same line as before.
    private func leaveVersions() {
        guard versions != nil else { return }
        versions = nil
        showWriting()
    }

    /// Whether the page is there, and not something that stands in its place for a while.
    var isWriting: Bool { versions == nil && lookOver == nil }

    func showWriting() {
        guard let window else { return }
        exchange(split, writingToolbar, in: window)
        window.subtitle = ""
        split.applyTextSize()
        split.giveKeyboardBack()
    }

    func exchange(_ content: NSViewController, _ toolbar: NSToolbar?, in window: NSWindow) {
        let frame = window.frame
        content.view.frame = window.contentView?.frame ?? content.view.frame
        window.contentViewController = content
        window.toolbar = toolbar
        // A window takes the size of what is put in it. This one is the author's.
        window.setFrame(frame, display: true)
        titleRoom?.update()
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        content.view.alphaValue = 0
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            content.view.animator().alphaValue = 1
        }
    }

    /// Not there in a screenplay: its lines are made for one size of page, and nobody reads one as an e-book.
    private func offerEBook(_ item: NSMenuItem) -> Bool {
        item.isHidden = ProjectForm.named(session.project.form).pageLayout == .screenplayPages
        return canMakePages && !item.isHidden
    }

    /// Only there in a script. Nobody else has to know what it is.
    private func offerFountain(_ item: NSMenuItem) -> Bool {
        item.isHidden = !ProjectForm.named(session.project.form).exports.contains(.fountain)
        return isWriting && !item.isHidden
    }

    /// Only there while there is something to stop.
    private func offerToStop(_ item: NSMenuItem) -> Bool {
        item.isHidden = pageWork == nil
        if let pageWork { item.title = pageWork.stopTitle }
        return pageWork != nil
    }

    /// From a menu item that carries a `FormID`.
    @objc func setKind(_ sender: Any?) {
        guard let form = (sender as? NSMenuItem)?.representedObject as? FormID else { return }
        split.editor?.finishTyping()
        do { try session.setForm(form, at: split.editor?.selection) } catch { NSSound.beep() }
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(setKind(_:)):
            item.state = item.representedObject as? FormID == session.project.form ? .on : .off
            return isWriting && session.isEditable
        default: return isAvailable(item)
        }
    }

    private func isAvailable(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(saveVersion(_:)): session.isEditable
        case #selector(freeUpSpace(_:)), #selector(removeFromAllVersions(_:)): isWriting && session.isEditable && !isRemovingPictures
        case #selector(showVersions(_:)): isWriting
        case #selector(lookOverChapters(_:)): isWriting && arrival != nil
        case #selector(exportWord(_:)): isWriting
        case #selector(exportPDF(_:)), #selector(printPages(_:)): canMakePages
        case #selector(exportEBook(_:)): offerEBook(item)
        case #selector(exportFountain(_:)): offerFountain(item)
        case #selector(stopPages(_:)): offerToStop(item)
        default: true
        }
    }
}

/// The buttons while looking back.
final class VersionsToolbar: NSObject, NSToolbarDelegate {
    weak var versions: VersionsController?
    private static let everything = NSToolbarItem.Identifier("BringBackEverything"), done = NSToolbarItem.Identifier("Done")

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [.flexibleSpace, Self.everything, Self.done] }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { toolbarDefaultItemIdentifiers(toolbar) }

    func toolbar(
        _ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar isInserted: Bool
    ) -> NSToolbarItem? {
        switch identifier {
        case Self.everything:
            let item = ToolbarButton.make(
                identifier, "Bring back everything", tip: "Bring back the whole project as it was in this version",
                target: versions, #selector(VersionsController.bringBackEverything(_:))
            )
            // Where there isn't room for both, this one goes into the toolbar's menu.
            item.visibilityPriority = .standard
            return item
        case Self.done:
            return ToolbarButton.make(
                identifier, "Done", tip: "Go back to writing", isMain: true,
                target: versions, #selector(VersionsController.leaveVersions(_:))
            )
        default: return nil
        }
    }
}
