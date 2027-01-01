import AppKit
import ProjectSession

/// The menu bar. Every command of the app is here, with its shortcut. Only what exists is listed.
enum MainMenu {
    static func item(
        _ title: String, _ action: Selector?, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command, tag: Int = 0
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        item.tag = tag
        return item
    }

    /// Its shortcut as menus write it, such as "⌥⌘N".
    static func shortcut(of item: NSMenuItem) -> String {
        if item.keyEquivalent.isEmpty { return "" }
        let signs: [(NSEvent.ModifierFlags, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        return signs.filter { item.keyEquivalentModifierMask.contains($0.0) }.map(\.1).joined() + item.keyEquivalent.uppercased()
    }

    /// What pointing at a button says: the command, and its shortcut.
    static func tip(_ item: NSMenuItem, _ name: String? = nil) -> String {
        [name ?? item.title, shortcut(of: item)].filter { !$0.isEmpty }.joined(separator: "  ")
    }

    private static func menu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
        let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        holder.submenu = NSMenu(title: title)
        holder.submenu?.items = items
        return holder
    }

    /// The same for one that makes its own items.
    private static func menu(_ inside: WritingMenu) -> NSMenuItem {
        let holder = NSMenuItem(title: inside.menu.title, action: nil, keyEquivalent: "")
        holder.submenu = inside.menu
        return holder
    }

    static func sidebar() -> NSMenuItem { item("Show sidebar", #selector(ProjectSplitController.showOrHideSidebar(_:)), "s", [.command, .control]) }
    static func inspector() -> NSMenuItem { item("Show inspector", #selector(NSSplitViewController.toggleInspector(_:)), "i", [.command, .option]) }
    static func people() -> NSMenuItem { item("People and places", #selector(ProjectSplitController.showPeople(_:)), "c", [.command, .control]) }
    /// Also what the bar's button says.
    static let lastPlaces = "Where was I?"

    /// - Parameters:
    ///   - rows: the choices of what the sidebar lists.
    ///   - hasHoles: whether the author has left anything open. Before that there is no list of it.
    static func view(rows: [NSMenuItem], hasHoles: Bool = false) -> [NSMenuItem] {
        [
            sidebar(),
            inspector(),
            item("Open second page", #selector(ProjectSplitController.toggleSecondPage(_:)), "p", [.command, .control]),
            item("Go to other page", #selector(ProjectSplitController.goToOtherPage(_:)), "p", [.command, .option]),
            item("Word count", #selector(ProjectSplitController.showWordCount(_:))),
            item("Writing history", #selector(ProjectSplitController.showWritingHistory(_:))),
            people(),
            item(Pinboard.name, #selector(ProjectSplitController.togglePinboard(_:)), "b", [.command, .control]),
            item(Board.name, #selector(ProjectSplitController.toggleBoard(_:))),
            item("Go to other board", #selector(ProjectSplitController.goToOtherBoard(_:)), "b", [.command, .option]),
            item(Reading.name, #selector(ProjectSplitController.readAsPages(_:))),
        ] + (hasHoles ? [item("Holes", #selector(ProjectSplitController.showHoles(_:)))] : []) + [
            item(lastPlaces, #selector(ProjectSplitController.showLastPlaces(_:))),
            item(Asking.name, #selector(ProjectSplitController.askMeSomething(_:))),
        ] + (rows.isEmpty ? [] : [.separator()] + rows) + [
            .separator(),
            item("Bigger text", #selector(AppDelegate.makeTextBigger(_:)), "+"),
            item("Smaller text", #selector(AppDelegate.makeTextSmaller(_:)), "-"),
            item("Actual size", #selector(AppDelegate.makeTextUsual(_:)), "0"),
            .separator(),
            item("Show only the page while writing", #selector(AppDelegate.toggleOnlyPage(_:))),
            item("Enter full screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
        ]
    }

    private static let recent = RecentMenu()
    private static let format = WritingMenu(.format, title: "Format"), section = WritingMenu(.section, title: "Section")
    private static let view = WritingMenu(.view, title: "View"), kind = WritingMenu(.kind, title: SectionNames.kindOfProject)

    static func make() -> NSMenu {
        let bar = NSMenu()
        let services = menu("Services", [])
        NSApp.servicesMenu = services.submenu
        let app = menu(Product.name, [
            item("About \(Product.name)", #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
            .separator(),
            item("Settings…", #selector(AppDelegate.showSettings(_:)), ","),
            .separator(),
            services,
            .separator(),
            item("Hide \(Product.name)", #selector(NSApplication.hide(_:)), "h"),
            item("Hide others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            item("Show all", #selector(NSApplication.unhideAllApplications(_:))),
            .separator(),
            item("Quit \(Product.name)", #selector(NSApplication.terminate(_:)), "q"),
        ])

        let openRecent = menu("Open recent", [])
        openRecent.submenu?.delegate = recent
        let file = menu("File", [
            item("New project", #selector(AppDelegate.newProject(_:)), "n"),
            item("Open…", #selector(NSDocumentController.openDocument(_:)), "o"),
            openRecent,
            item("Library", #selector(AppDelegate.showLibrary(_:)), "l", [.command, .shift]),
            .separator(),
            item("Close", #selector(NSWindow.performClose(_:)), "w"),
            item("Save…", #selector(NSDocument.save(_:)), "s"),
            item("Rename…", #selector(NSDocument.rename(_:))),
            item("Move to…", #selector(NSDocument.move(_:))),
            menu(kind),
            menu("Export", [
                item("Word…", #selector(ProjectWindowController.exportWord(_:)), "e", [.command, .shift]),
                item("PDF…", #selector(ProjectWindowController.exportPDF(_:))),
                item("EPUB…", #selector(ProjectWindowController.exportEBook(_:))),
                item("Fountain…", #selector(ProjectWindowController.exportFountain(_:))),
            ]),
            .separator(),
            item("Save a version…", #selector(ProjectWindowController.saveVersion(_:)), "s", [.command, .option]),
            item("Older versions", #selector(ProjectWindowController.showVersions(_:)), "v", [.command, .control]),
            item("Look over chapters and scenes", #selector(ProjectWindowController.lookOverChapters(_:))),
            .separator(),
            item("Free up space…", #selector(ProjectWindowController.freeUpSpace(_:))),
            .separator(),
            item("Print…", #selector(ProjectWindowController.printPages(_:)), "p"),
            item("Stop printing", #selector(ProjectWindowController.stopPages(_:))),
        ])

        let checker = #selector(NSText.checkSpelling(_:))
        let edit = menu("Edit", UndoDesk.shared.menuItems() + [
            .separator(),
            item("Cut", #selector(NSText.cut(_:)), "x"),
            item("Copy", #selector(NSText.copy(_:)), "c"),
            item("Paste", #selector(NSText.paste(_:)), "v"),
            item("Paste and match style", #selector(NSTextView.pasteAsPlainText(_:)), "v", [.command, .option, .shift]),
            item("Delete", #selector(NSText.delete(_:))),
            item("Select all", #selector(NSText.selectAll(_:)), "a"),
            .separator(),
            menu("Find", FindController.menuItems()),
            menu("Spelling and grammar", [
                item("Show spelling and grammar", #selector(NSText.showGuessPanel(_:)), ":"),
                item("Check document now", checker, ";"),
                .separator(),
                item("Check spelling while typing", #selector(NSTextView.toggleContinuousSpellChecking(_:))),
                item("Check grammar with spelling", #selector(NSTextView.toggleGrammarChecking(_:))),
                item("Correct spelling automatically", #selector(NSTextView.toggleAutomaticSpellingCorrection(_:))),
            ]),
            menu("Substitutions", [
                item("Smart quotes", #selector(NSTextView.toggleAutomaticQuoteSubstitution(_:))),
                item("Smart dashes", #selector(NSTextView.toggleAutomaticDashSubstitution(_:))),
                item("Text replacement", #selector(NSTextView.toggleAutomaticTextReplacement(_:))),
            ]),
            menu("Speech", [
                item("Start speaking", #selector(NSTextView.startSpeaking(_:))),
                item("Stop speaking", #selector(NSTextView.stopSpeaking(_:))),
            ]),
        ])

        let format = menu("Format", []), section = menu("Section", [])
        format.submenu = Self.format.menu
        section.submenu = Self.section.menu

        let view = menu("View", [])
        view.submenu = Self.view.menu

        let window = menu("Window", [
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Zoom", #selector(NSWindow.performZoom(_:))),
            .separator(),
            item("Bring all to front", #selector(NSApplication.arrangeInFront(_:))),
        ])
        NSApp.windowsMenu = window.submenu
        let help = menu("Help", [])
        NSApp.helpMenu = help.submenu
        bar.items = [app, file, edit, format, section, view, window, help]
        return bar
    }
}

/// The projects opened lately, newest first.
private final class RecentMenu: NSObject, NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        let controller = NSDocumentController.shared
        menu.items = controller.recentDocumentURLs.map { url in
            let item = NSMenuItem(title: FileManager.default.displayName(atPath: url.path), action: #selector(open(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = url
            item.toolTip = url.deletingLastPathComponent().path(percentEncoded: false)
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            icon.size = NSSize(width: 16, height: 16)
            item.image = icon
            return item
        }
        if !menu.items.isEmpty { menu.addItem(.separator()) }
        let clear = NSMenuItem(title: "Clear menu", action: #selector(NSDocumentController.clearRecentDocuments(_:)), keyEquivalent: "")
        clear.target = controller
        menu.addItem(clear)
    }

    @objc private func open(_ item: NSMenuItem) {
        guard let url = item.representedObject as? URL else { return }
        NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
            if let error { NSApp.presentError(error) }
        }
    }
}
