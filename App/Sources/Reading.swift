import AppKit
import PrintedPages
import ProjectModel
import ProjectSession
import ReadingPages

/// "Read as pages" in the window of a project. The pages and everything about them are in the package `ReadingPages`.
///
/// They are only looked at. Whatever changes the book leads back to the page the author writes on, or changes it in the
/// sidebar while the pages follow.
final class Reading {
    static let name = "Read as pages"

    private let session: ProjectSession
    private weak var split: ProjectSplitController?
    /// Made when the author reads for the first time.
    private var page: ReadingController?
    private var wasOpen = false
    var isOpen: Bool { page != nil && split?.host.cover === page }
    /// The chapter that is being read, and the scene at the top of the page. Nil while nobody reads.
    var place: (section: SectionID, scene: SceneID?)? { isOpen ? page?.place : nil }

    init(_ session: ProjectSession) { self.session = session }

    func prepare(_ split: ProjectSplitController) { self.split = split }

    func open() {
        let page = self.page ?? make()
        self.page = page
        split?.cover(with: page)
    }

    private func make() -> ReadingController {
        let page = ReadingController(session)
        page.whereTheyWrote = { [weak self] in self?.split?.editor?.place }
        page.onLeave = { [weak self] in self?.split?.leaveCover() }
        page.onWrite = { [weak self] in self?.split?.write(at: $0) }
        page.onChoose = { [weak self] in self?.session.remember($0) }
        page.onTurn = { [weak self] in if self?.isOpen == true { self?.split?.followCaret() } }
        page.onMissing = { [weak self] in self?.split?.say(.missingOnPages($0)) }
        return page
    }

    /// - Returns: whether somebody began or stopped reading.
    func coverChanged() -> Bool {
        defer { wasOpen = isOpen }
        if wasOpen, !isOpen { page?.closed() }
        return wasOpen != isOpen
    }

    /// To the pages of a row. False if it is on none of them, or nobody reads.
    func turn(to row: ContentsItem.ID) -> Bool {
        guard isOpen, let page else { return false }
        return switch row {
        case .zone: false
        case .section(let id): page.turn(to: id)
        case .scene(let scene, let id): page.turn(to: id, scene: scene)
        }
    }

    /// The chapter after the one being read, or before it.
    func neighbour(_ change: Int) -> SectionID? { page?.chapter(change) }
}

extension ProjectSplitController {
    @objc func readAsPages(_ sender: Any?) { if reading.isOpen { leaveCover() } else { reading.open() } }

    func isReadingAvailable(_ item: any NSValidatedUserInterfaceItem) -> Bool? {
        guard item.action == #selector(readAsPages(_:)) else { return nil }
        (item as? NSMenuItem)?.state = reading.isOpen ? .on : .off
        return editor != nil
    }

    /// From a page to the words on it, with the caret behind them. A hole is offered as from the list of holes.
    func write(at place: BookPlace) {
        guard let section = session.project.sections[place.section] else { return NSSound.beep() }
        if let block = place.block {
            if let hole = session.project.holes.first(where: { $0.section == section.id && $0.block == block && $0.range.overlaps(place.range) }) {
                return go(to: hole, isDone: true)
            }
            guard let words = section.passage(in: block, place.range) else { return NSSound.beep() }
            return go(to: words, in: section.id)
        }
        rememberPlace()
        showPage()
        editor?.show(section.id)
        editor?.focusTitle()
    }
}
