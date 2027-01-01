import AppKit
import ModelPages
import OnlineModels
import ProjectEditor
import ProjectModel
import ProjectSession
import StoryReading
import SwiftUI
import Wording

/// Help with a few selected words, beside the page, so that nothing on it is covered and each version can be read in its place.
///
/// It has the place of the inspector for as long as it is needed, and afterwards that is as it was, open or closed. Where there is
/// no room beside the page it stands below it: the page gets shorter there and not narrower, and its lines stay as they are. The
/// author calls it, and it never comes by itself.
final class WordingBeside {
    private unowned let split: ProjectSplitController
    private lazy var models = OnlineParts.models
    private lazy var help = WordingHelp(models, split.session) { [session = split.session] in session.knownWords.names }
    private lazy var panel = WordingPanel(help, models)
    private lazy var strip = WordingStrip(panel)
    private var isMade = false
    /// The page the words are on. There can be two.
    private weak var page: SectionEditor?
    private enum Place { case nowhere, beside, below }
    private var place = Place.nowhere
    /// The inspector wasn't there before.
    private(set) var hasBorrowed = false
    private weak var sheet: NSViewController?

    init(_ split: ProjectSplitController) { self.split = split }

    var isOpen: Bool { isMade && help.state != nil }
    var textSize: CGFloat = AppDelegate.shared?.textSize ?? PageLook.usualSize {
        didSet { if isMade { panel.scale = textSize / PageLook.usualSize } }
    }

    // MARK: Where it is called from

    /// A sign for saying something, beside the other commands at the cursor.
    static let symbol = "ellipsis.bubble"

    /// Without a shortcut: the author has not chosen one.
    static func menuItem(_ title: String = SelectedWords.title(for: "")) -> NSMenuItem {
        MainMenu.item(title, #selector(ProjectSplitController.sayAnotherWay(_:)))
    }

    /// Nil where nothing is selected, so nobody is offered help with an empty place.
    static func item(for page: SectionEditor) -> NSMenuItem? { title(for: page).map(menuItem) }

    static func title(for page: SectionEditor) -> String? {
        let place = page.selection
        guard OnlineParts.offersWording, page.session.isEditable, !place.range.isEmpty,
              let text = page.session.project.sections[place.section]?.plainText as NSString?, place.range.upperBound <= text.length else { return nil }
        // Two words are enough to know what it is called, and a whole chapter can be selected.
        let words = text.substring(with: NSRange(location: place.range.lowerBound, length: min(place.range.count, 200)))
        return words.contains(where: \.isLetter) ? SelectedWords.title(for: words) : nil
    }

    func ask(about page: SectionEditor) {
        make()
        page.finishTyping()
        let selected = page.selection
        if let old = self.page, old !== page {
            old.onTryingEnded = {}
            old.holdsColumn = false
        }
        self.page = page
        page.onTryingEnded = { [weak self] in self?.help.pageWentOn() }
        help.ask(about: selected.range, in: selected.section)
    }

    private func make() {
        if isMade { return }
        isMade = true
        panel.scale = textSize / PageLook.usualSize
        panel.onKey = { [weak self] model in
            guard let self else { return }
            show { [models] close in AddModelPage(Adding(models, newKeyFor: model, onDone: close)) }
        }
        panel.onSettings = { AppDelegate.shared?.showModels() }
        panel.onAskAgain = { [weak self] in if let self, let page = split.editor { ask(about: page) } }
        help.onState = { [weak self] in self?.stateChanged() }
        help.onShow = { [weak self] tried, isAsItWas in
            guard let self, let page else { return false }
            let isShown = page.tryOut(tried, isAsItWas: isAsItWas)
            // A click on a version leaves the keyboard where it was, and the next key is about the versions.
            takeKeyboard()
            return isShown
        }
        help.onTaken = { [weak self] place in if let place { self?.page?.go(to: place) } }
        help.onClose = { [weak self] in self?.leave() }
    }

    func close() { if isOpen { help.close() } }

    /// The words are in another chapter than the one on the page, where nobody can judge them.
    func authorMoved() {
        guard isOpen, let words = help.words else { return }
        if page?.section != words.section || split.pages?.pages.contains(where: { $0 === page }) != true { help.close() }
    }

    // MARK: What it waits for

    private func stateChanged() {
        guard let state = help.state else { return }
        if place == .nowhere { arrive() }
        guard case .needsYes(let consent) = state else { return }
        show { [models, help] close in
            ConsentPage(consent, ReadingAmounts([:], chapters: 0), models, example: { help.question }, onDone: { [weak self] outcome in
                close()
                self?.help.answered(outcome)
                self?.takeKeyboard()
            }, onCancel: {
                close()
                help.close()
            })
        }
    }

    private func show(_ page: (@escaping () -> Void) -> some View) {
        if let sheet { sheet.presentingViewController?.dismiss(sheet) }
        var close: () -> Void = {}
        let new = PageSheet(page { close() })
        close = { [weak new] in new.map { $0.presentingViewController?.dismiss($0) } }
        sheet = new
        split.presentAsSheet(new)
    }

    // MARK: Its place

    private func arrive() {
        // The column stays where it is in the window, as far as there is room, and not in the middle of what is left.
        page?.holdsColumn = true
        split.fitSidebar()
        takeKeyboard()
        split.onceSidesAreThere { [weak self] in
            guard let self, isOpen else { return }
            takeKeyboard()
            if let page, !page.isTrying { page.showWithNeighbours(page.selection.range) }
        }
    }

    private func leave() {
        // First the page, so that everything around it goes while it has the author's own words.
        page?.endTrying()
        // Somebody who went on to the contents or a card keeps it there.
        if split.keyboard?.isIn(panel) == true { split.giveKeyboardBack(from: panel) }
        if hasBorrowed { split.fit.giveBack(.inspector) }
        hasBorrowed = false
        split.fitSidebar()
        takePlace(isBeside: false)
        split.onceSidesAreThere { [weak self, weak page] in if self?.isOpen != true { page?.holdsColumn = false } }
    }

    /// The author wants the inspector itself, so it stays, with what they asked for.
    func makeWay() {
        guard isOpen else { return }
        if hasBorrowed {
            split.fit.keep(.inspector)
            split.rememberSides()
        }
        hasBorrowed = false
        close()
        emptyInspector()
    }

    /// Called whenever there may be more or less room. Changes only what the window is fitted to next.
    func chooseSide() {
        guard isOpen else { return }
        let width = split.view.bounds.width, hasRoom = WindowFit.hasRoomForSide(in: width, page: split.pageRoom)
        if hasBorrowed, !hasRoom {
            split.fit.giveBack(.inspector)
            hasBorrowed = false
        }
        guard hasRoom, !split.wouldShowInspector else { return }
        split.fit.lend(.inspector, in: width, page: split.pageRoom)
        hasBorrowed = true
    }

    func takePlace(isBeside: Bool) {
        guard isMade else { return }
        let new: Place = !isOpen ? .nowhere : isBeside ? .beside : .below
        guard new != place else { return }
        let hadKeyboard = place != .nowhere && split.keyboard?.isIn(panel) == true
        place = new
        // On its way out with the inspector, it stays in there until nobody sees it.
        if new != .beside {
            if new == .nowhere, split.inspector.guest != nil {
                // The sides are only about to move.
                DispatchQueue.main.async { [weak self] in self?.split.onceSidesAreThere { if self?.place != .beside { self?.emptyInspector() } } }
            } else { emptyInspector() }
        }
        if new != .below { split.host.showBelow(nil) }
        switch new {
        case .nowhere: return
        case .beside: split.inspector.lend(to: panel)
        case .below:
            strip.hold(panel)
            split.host.showBelow(strip)
            split.view.layoutSubtreeIfNeeded()
            if let page { page.showWithNeighbours(page.isTrying ? page.triedRange ?? page.selection.range : page.selection.range) }
        }
        if hadKeyboard { takeKeyboard() }
    }

    private func emptyInspector() {
        guard split.inspector.guest != nil else { return }
        split.inspector.lend(to: nil)
        split.followInInspector()
    }

    private func takeKeyboard() {
        guard isOpen, let window = panel.window, !panel.isHiddenOrHasHiddenAncestor, window.firstResponder !== panel else { return }
        window.makeFirstResponder(panel)
    }
}

/// The ground below the page, with a hairline above it.
private final class WordingStrip: NSView {
    private let line = NSBox()

    init(_ panel: NSView) {
        super.init(frame: NSRect(x: 0, y: 0, width: 600, height: 240))
        line.boxType = .separator
        addSubview(line)
        hold(panel)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func hold(_ panel: NSView) {
        guard panel.superview !== self else { return }
        panel.removeFromSuperview()
        panel.translatesAutoresizingMaskIntoConstraints = true
        panel.autoresizingMask = [.width, .height]
        panel.frame = bounds
        addSubview(panel, positioned: .below, relativeTo: line)
    }

    override func layout() {
        super.layout()
        line.frame = NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1)
    }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = RowLook.tint.cgColor }
}

extension ProjectSplitController {
    /// Escape comes here only when nobody nearer to the keyboard had a use for it: a field, a list, a letter that is still being
    /// composed. So it leaves what was opened beside the page.
    override func cancelOperation(_ sender: Any?) {
        if wording.isOpen { wording.close() } else { nextResponder?.doCommand(by: #selector(cancelOperation(_:))) }
    }

    /// Help with the words that are selected on the page.
    @objc func sayAnotherWay(_ sender: Any?) {
        guard let editor, WordingBeside.title(for: editor) != nil else { return NSSound.beep() }
        wording.ask(about: editor)
    }

    func isWordingAvailable(_ item: any NSValidatedUserInterfaceItem) -> Bool? {
        guard item.action == #selector(sayAnotherWay(_:)) else { return nil }
        let title = editor.flatMap(WordingBeside.title)
        (item as? NSMenuItem)?.title = title ?? SelectedWords.title(for: "")
        return title != nil
    }
}
