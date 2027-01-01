import AppKit
import PeopleBoard
import ProjectEditor
import ProjectModel
import ProjectSession
import ScenesBoard
import StoryReading

/// "Board" in the window of a project: what the app can draw of the story by itself. Its people, its scenes, and the whole book
/// with its storylines, with a switch between them. What they show and do themselves is in the packages `PeopleBoard` and `ScenesBoard`.
///
/// It only opens when the author wants it, and is offered as soon as there is something to see.
final class Board {
    static let name = "Board"

    private weak var split: ProjectSplitController?
    private let row = PageRow(Board.name, icon: "rectangle.connected.to.line.below", identifier: "BoardRow")
    /// There as long as the project is open, so that places follow a new name also while nobody looks.
    private var desk: PeopleDesk?
    /// Made when it is opened for the first time.
    private var page: StoryBoards?
    private var wasOpen = false
    var isOpen: Bool { page != nil && split?.host.cover === page }
    private(set) var hasSomething = false

    func prepare(_ split: ProjectSplitController) {
        self.split = split
        row.onPress = { [weak self] in self?.open() }
        row.isHidden = true
        split.sidebar.footer.add(row)
        guard let reader = split.inspector.people.reader else { return }
        let desk = PeopleDesk(split.session, reader)
        desk.chapter = { [weak split] id in split.map { $0.contents.fullName(of: id, in: $0.session.project) } ?? "" }
        self.desk = desk
        reader.observe(self) { [weak self] in if $0 == .reading { self?.updateRow() } }
        split.session.observe(self) { [weak self] _ in self?.updateRow() }
        updateRow()
    }

    private func make(_ desk: PeopleDesk, _ split: ProjectSplitController, _ reader: BookReader) -> StoryBoards {
        let page = StoryBoards(desk, split.session, reader)
        page.textSize = textSize
        page.onLeave = { [weak self] in self?.split?.leaveCover() }
        page.onOpenCard = { [weak self] in self?.split?.showCard(of: $0) }
        page.onOpen = { [weak self] in self?.split?.open($0, isClick: true) }
        page.onGo = { [weak self] words, section in self?.split?.go(to: words, in: section) }
        return page
    }

    var textSize = PageLook.usualSize { didSet { page?.textSize = textSize } }

    private func updateRow() {
        if let desk, let split { hasSomething = StoryBoards.hasSomething(desk, split.session.project) }
        row.show(if: hasSomething, isOpen: isOpen)
    }

    func open() {
        guard let desk, let split, let reader = split.inspector.people.reader else { return NSSound.beep() }
        let page = self.page ?? make(desk, split, reader)
        self.page = page
        split.cover(with: page)
    }

    func coverChanged() {
        if wasOpen, !isOpen { page?.closed() }
        wasOpen = isOpen
        updateRow()
    }

    func showNext() { if isOpen { page?.showNext() } }

    func rememberPlace() { if isOpen { page?.rememberPlace() } }
}

extension ProjectSplitController {
    @objc func toggleBoard(_ sender: Any?) { if board.isOpen { leaveCover() } else { board.open() } }

    @objc func goToOtherBoard(_ sender: Any?) { board.showNext() }

    /// Whether the board can be opened now. Nil for every other command.
    func isBoardAvailable(_ item: any NSValidatedUserInterfaceItem) -> Bool? {
        if item.action == #selector(goToOtherBoard(_:)) { return board.isOpen }
        guard item.action == #selector(toggleBoard(_:)) else { return nil }
        (item as? NSMenuItem)?.state = board.isOpen ? .on : .off
        return board.isOpen || board.hasSomething
    }
}
