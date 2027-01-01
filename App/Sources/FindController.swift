import AppKit
import ProjectEditor
import ProjectModel
import ProjectSession

/// Find and replace in one window. What is looked for and found is kept in `BookSearch`. This shows it, in a bar above the
/// page or as a list in the sidebar's place, and marks it on the page.
///
/// AppKit's own find bar can't be used here. It compares letters in its own way, sees only the text of one view, and
/// replaces by typing into it, so titles and footnotes, the styles of what is replaced and the version from before
/// would all be missing.
final class FindController {
    unowned let split: ProjectSplitController
    let search: BookSearch
    let bar = FindBarController()
    let list = FindListController()
    /// The selection on the page after going to a place. Anything else, and the author went somewhere themselves.
    private var arrivedAt: BookSearch.Place?
    /// The section whose words are marked.
    private var marked: SectionID?
    /// The page they are marked on.
    private weak var markedPage: SectionEditor?
    private var telling: DispatchWorkItem?
    /// The words that are being replaced. Whoever closes the search before that takes it back.
    private var replacing: Task<Void, Never>?

    init(_ split: ProjectSplitController) {
        self.split = split
        search = BookSearch(split.session)
        bar.owner = self
        list.owner = self
        search.onChange = { [weak self] in self?.show($0) }
        search.onArrive = { [weak self] in self?.arrive($0) }
    }

    var isListShown: Bool { search.scope == .project }
    var isBarShown: Bool { search.isOpen && !isListShown }
    var canReplace: Bool { split.session.isEditable }

    // MARK: Opening and closing

    func open(inProject: Bool, isReplacing: Bool? = nil, words: String? = nil) {
        guard let editor = split.editor else { return }
        split.showPage()
        editor.finishTyping()
        split.renaming.close()
        let place = editor.selection
        if let words { look(words) } else if search.query.words.isEmpty, let shared = Self.shared { look(shared) }
        let isReplacing = (isReplacing ?? search.isReplacing) && canReplace
        if inProject {
            hideBar()
            showList()
            search.open(.project, at: place, isReplacing: isReplacing)
        } else {
            hideList()
            showBar()
            search.open(.page(editor.section), at: place, isReplacing: isReplacing)
        }
        show(.found)
        focus()
    }

    /// The search for a name on a card. What the author last looked for themselves is there again afterwards.
    private var visit: (before: FindQuery, name: FindQuery, back: () -> Void)?

    /// Shows every place a name stands at.
    /// - Parameter back: takes the keyboard back to where they came from.
    func open(name: String, back: @escaping () -> Void) {
        visit = (visit?.before ?? search.query, .name(name), back)
        search.look(for: .name(name))
        open(inProject: true, isReplacing: false)
    }

    /// Leaves the cursor at the words that were shown last.
    func close() {
        guard search.isOpen else { return }
        let match = wentElsewhere == nil ? search.currentMatch : nil
        let hadKeyboard = [bar.view, list.view].contains { isIn($0) }
        hideBar()
        hideList()
        replacing?.cancel()
        search.close()
        arrivedAt = nil
        if let visit {
            self.visit = nil
            // Words they typed since are their own. The two options came with the name.
            search.look(for: FindQuery(search.query == visit.name ? visit.before.words : search.query.words, matchesCase: visit.before.matchesCase, wholeWords: visit.before.wholeWords))
            if hadKeyboard, split.isInspectorShown { return visit.back() }
        }
        guard hadKeyboard, let editor = split.editor else { return }
        if let match { editor.enter(match) } else { split.giveKeyboardBack() }
    }

    /// The rows of the sidebar are needed.
    func uncoverSidebar() {
        guard isListShown else { return }
        split.keepSidebar()
        close()
    }

    func focus() { if isListShown { list.focus() } else { bar.focus() } }

    private func isIn(_ view: NSView) -> Bool {
        guard let focused = view.window?.firstResponder as? NSView else { return false }
        return focused.isDescendant(of: view)
    }

    private func showBar() {
        guard let item = split.pageItem, !item.topAlignedAccessoryViewControllers.contains(where: { $0 === bar }) else { return }
        item.insertTopAlignedAccessoryViewController(bar, at: 0)
    }

    private func hideBar() { split.pageItem?.topAlignedAccessoryViewControllers.removeAll { $0 === bar } }

    private func showList() {
        split.lendSidebar()
        if list.parent == nil { split.sidebar.cover(with: list) }
    }

    private func hideList() {
        guard list.parent != nil else { return }
        split.sidebar.cover(with: nil)
        // If it came only for this, it goes, and what made room for it is back.
        split.giveSidebarBack()
    }

    // MARK: Showing

    private func show(_ event: BookSearch.Event) {
        if event != .planned, event != .waiting { mark() }
        if isListShown { list.show(search, event) } else if isBarShown { bar.show(search, name: pageName) }
        if event == .found || event == .moved { tell(event) }
    }

    private var pageName: String { split.editor.map { split.contents.name(of: $0.section) } ?? "" }

    private func mark() {
        guard let editor = split.editor else { return }
        // Of two pages, only the one the search is about shows what was found.
        if markedPage !== editor { markedPage?.showFound([], current: nil) }
        markedPage = editor
        marked = editor.section
        let chapter = search.result.chapters.first { $0.id == editor.section }
        editor.showFound(chapter.map { Array(search.result.matches[$0.matches]) } ?? [], current: search.currentMatch?.id)
    }

    private func arrive(_ match: FindMatch) {
        split.editor?.go(to: match)
        arrivedAt = split.editor?.selection
    }

    /// The caret or the page moved, or there is another section on it.
    func pageMoved() {
        guard search.isOpen, let editor = split.editor, editor.section != marked || editor !== markedPage else { return }
        let isAnother = editor.section != marked
        mark()
        if isAnother { search.pageChanged(to: editor.section) }
    }

    /// Where the author is, if that is not where they were brought.
    private var wentElsewhere: BookSearch.Place? {
        guard let now = split.editor?.selection, now != arrivedAt else { return nil }
        return now
    }

    /// For VoiceOver, once the author stops typing.
    private func tell(_ event: BookSearch.Event) {
        telling?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, search.isOpen, !search.status.isEmpty else { return }
            var words = [search.status, search.placeOfCurrent].compactMap { $0 }
            if event == .moved, let current = search.current {
                let sentence = FoundSentence(current, in: search.result)
                words.append(sentence.before + sentence.words + sentence.after)
            }
            NSAccessibility.post(element: NSApp.mainWindow ?? NSApp as Any, notification: .announcementRequested, userInfo: [
                .announcement: words.joined(separator: ". "), .priority: NSAccessibilityPriorityLevel.medium.rawValue,
            ])
        }
        telling = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (event == .moved ? 0.1 : 0.7), execute: work)
    }

    // MARK: What the fields and buttons do

    func look(_ words: String) {
        var query = search.query
        query.words = words
        search.look(for: query)
    }

    func change(_ option: WritableKeyPath<FindQuery, Bool>) {
        var query = search.query
        query[keyPath: option].toggle()
        search.look(for: query)
    }

    func step(_ isForward: Bool) {
        share()
        search.step(isForward, from: wentElsewhere)
    }

    func replaceCurrent() {
        split.editor?.finishTyping()
        let latest = split.session.history.past.last?.id
        do throws(VersionFailure) { try search.replaceCurrent(undoName: search.verb, from: wentElsewhere) } catch { explain(error) }
        // Without a change it only went to the next place.
        if split.session.history.past.last?.id != latest { UndoDesk.shared.offer(split.session) }
    }

    func replaceAll() {
        guard !search.isAtWork else { return }
        split.editor?.finishTyping()
        let verb = search.verb, isRemoving = search.isRemoving
        replacing = Task {
            do throws(VersionFailure) {
                let count = try await search.replaceAll(undoName: { "\(verb) \($0.formatted())" }, keeping: search.versionName)
                guard count > 0 else { return }
                UndoDesk.shared.offer(split.session)
                (split.view.window?.windowController as? ProjectWindowController)?.say(.replaced(count, isRemoved: isRemoving))
            } catch {
                if error != .cancelled { explain(error) }
            }
        }
    }

    private func explain(_ failure: VersionFailure) {
        if let window = split.view.window { failure.words(search.isRemoving ? .removing : .replacing, app: Product.name).show(on: window) }
    }

    // MARK: The words every app on the Mac looks for

    static var board = NSPasteboard(name: .find)

    private static var shared: String? {
        board.string(forType: .string).map(line).flatMap { $0.isEmpty ? nil : $0 }
    }

    private func share() {
        guard !search.query.isEmpty, search.query.words != Self.shared else { return }
        Self.board.clearContents()
        Self.board.setString(search.query.words, forType: .string)
    }

    /// Nothing is found across two paragraphs, so only the first one counts.
    private static func line(_ text: String) -> String {
        String(text.split(whereSeparator: \.isNewline).first ?? "").replacingOccurrences(of: "\u{FFFC}", with: "")
    }

    /// The selected words, wherever the keyboard is.
    var selectedWords: String? {
        guard let view = NSApp.keyWindow?.firstResponder as? NSTextView, view.selectedRange().length > 0 else { return nil }
        let words = Self.line((view.string as NSString).substring(with: view.selectedRange()))
        return words.isEmpty ? nil : words
    }

    func useSelection() {
        guard let words = selectedWords else { return NSSound.beep() }
        look(words)
        share()
        // The words that are selected are the current ones, so the next step goes on from there.
        arrivedAt = nil
    }

    // MARK: The menu

    static func menuItems() -> [NSMenuItem] {
        [
            MainMenu.item("Find…", #selector(ProjectSplitController.findInChapter(_:)), "f"),
            MainMenu.item("Find in project…", #selector(ProjectSplitController.findInProject(_:)), "f", [.command, .shift]),
            replaceItem(),
            ProjectSplitController.renameEverywhereItem(),
            nextItem(), previousItem(),
            MainMenu.item("Use selection for find", #selector(ProjectSplitController.useSelectionForFind(_:)), "e"),
            MainMenu.item("Jump to selection", #selector(ProjectSplitController.jumpToSelection(_:)), "j"),
            .separator(),
        ] + options()
    }

    static func replaceItem() -> NSMenuItem {
        MainMenu.item("Find and replace…", #selector(ProjectSplitController.findAndReplace(_:)), "f", [.command, .option])
    }
    static func nextItem() -> NSMenuItem { MainMenu.item("Find next", #selector(ProjectSplitController.findNext(_:)), "g") }
    static func previousItem() -> NSMenuItem {
        MainMenu.item("Find previous", #selector(ProjectSplitController.findPrevious(_:)), "g", [.command, .shift])
    }

    static func options() -> [NSMenuItem] {
        [
            MainMenu.item("Match case", #selector(ProjectSplitController.toggleMatchCase(_:))),
            MainMenu.item("Whole words", #selector(ProjectSplitController.toggleWholeWords(_:))),
        ]
    }
}

extension ProjectSplitController {
    @objc func findInChapter(_ sender: Any?) { find.open(inProject: false) }
    @objc func findInProject(_ sender: Any?) { find.open(inProject: true) }
    /// In the list if that is open, else in the bar.
    @objc func findAndReplace(_ sender: Any?) { find.open(inProject: find.isListShown, isReplacing: true) }
    @objc func findNext(_ sender: Any?) { stepFind(true) }
    @objc func findPrevious(_ sender: Any?) { stepFind(false) }
    @objc func useSelectionForFind(_ sender: Any?) { find.useSelection() }
    @objc func toggleMatchCase(_ sender: Any?) { find.change(\.matchesCase) }
    @objc func toggleWholeWords(_ sender: Any?) { find.change(\.wholeWords) }

    @objc func jumpToSelection(_ sender: Any?) {
        guard let editor else { return }
        editor.go(to: editor.selection)
        editor.focus()
    }

    /// Works with nothing open too, as everywhere on the Mac, and then opens the bar so that it is seen what is looked for.
    private func stepFind(_ isForward: Bool) {
        if find.search.isOpen { return find.step(isForward) }
        // A fact of a card that the book says several times.
        if editor?.isLooking == true, isInspectorShown, inspector.page == .people, inspector.people.cardPage.step(isForward) { return }
        find.open(inProject: false)
    }

    func isFindAvailable(_ item: any NSValidatedUserInterfaceItem) -> Bool? {
        func option(_ isOn: Bool) -> Bool {
            (item as? NSMenuItem)?.state = isOn ? .on : .off
            return true
        }
        switch item.action {
        case #selector(findInChapter(_:)), #selector(findInProject(_:)), #selector(jumpToSelection(_:)): return editor != nil
        case #selector(findAndReplace(_:)): return editor != nil && session.isEditable
        case #selector(renameEverywhere(_:)): return (item as? NSMenuItem)?.representedObject != nil || nameToChange != nil
        case #selector(findNext(_:)), #selector(findPrevious(_:)): return editor != nil && !(find.search.isOpen && find.search.result.matches.isEmpty)
        case #selector(useSelectionForFind(_:)): return find.selectedWords != nil
        case #selector(toggleMatchCase(_:)): return option(find.search.query.matchesCase)
        case #selector(toggleWholeWords(_:)): return option(find.search.query.wholeWords)
        default: return nil
        }
    }
}
