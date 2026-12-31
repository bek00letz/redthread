import AppKit
import AskMe
import PinboardPage
import ProjectEditor
import ProjectModel
import ProjectSession

/// "Ask me something" in the window of a project. The question, the note and everything about them are in the package `AskMe`.
///
/// It comes only when the author chooses the command. Nothing in the app opens it, offers it or reminds of it.
final class Asking {
    static let name = "Ask me something"

    private let desk: PinboardDesk
    private weak var split: ProjectSplitController?
    /// Made when the author asks for the first time.
    private var page: AskMeController?
    private var wasOpen = false
    var isOpen: Bool { page != nil && split?.host.cover === page }
    var textSize = PageLook.usualSize { didSet { page?.textSize = textSize } }

    init(_ desk: PinboardDesk) { self.desk = desk }

    func prepare(_ split: ProjectSplitController) {
        self.split = split
        split.inspector.people.reader?.observe(self) { [weak self] change in if change == .reading { self?.page?.readingChanged() } }
    }

    func open() {
        guard let split, let reader = split.inspector.people.reader else { return NSSound.beep() }
        let page = self.page ?? make(LittleKnownQuestions(reader))
        self.page = page
        split.cover(with: page)
    }

    private func make(_ people: LittleKnownQuestions) -> AskMeController {
        let page = AskMeController(desk, [HoleQuestions(desk.session), people])
        page.textSize = textSize
        page.onLeave = { [weak self] in self?.split?.leaveCover() }
        page.onGo = { [weak self] passage, section in self?.split?.go(to: passage, in: section) }
        page.onProblem = { [weak self] in self?.split?.sayLeftBehind($0) }
        return page
    }

    /// Somebody has another name everywhere, and the question may be about them or come from words that changed.
    func renamed(_ id: ItemID, to name: String, _ changes: [Project.NameChange]) { page?.renamed(id, to: name, changes) }

    func coverChanged() {
        if wasOpen, !isOpen { page?.closed() }
        wasOpen = isOpen
    }
}

extension ProjectSplitController {
    @objc func askMeSomething(_ sender: Any?) { if asking.isOpen { leaveCover() } else { asking.open() } }

    func isAskingAvailable(_ item: any NSValidatedUserInterfaceItem) -> Bool? {
        guard item.action == #selector(askMeSomething(_:)) else { return nil }
        (item as? NSMenuItem)?.state = asking.isOpen ? .on : .off
        return inspector.people.reader != nil
    }

    /// To the words a question comes from, where the author can go on writing. A hole is offered as from the list of holes.
    func go(to passage: Passage, in id: SectionID) {
        if let hole = session.project.holes.first(where: { $0.section == id && $0.block == passage.block && $0.range == passage.range }) {
            return go(to: hole, isDone: true)
        }
        guard let section = session.project.sections[id], session.project.stillReads(passage), let range = PagePlaces(section).range(of: passage) else {
            return NSSound.beep()
        }
        write(after: ProjectSession.Place(section: id, range: range))
    }
}
