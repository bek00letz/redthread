import AppKit
import BoardSurface
import PeopleBoard
import ProjectEditor
import ProjectModel
import ProjectSession
import StoryReading
import StoryTime

/// The one page for everything the app draws of the story by itself, with the switch between the boards at its top. Only the one in
/// sight is worked out.
public final class StoryBoards: NSViewController, InPlaceOfPage {
    public enum Kind: String, CaseIterable {
        case people, scenes, storylines

        public var name: String {
            switch self {
            case .people: "People"
            case .scenes: "Scenes"
            case .storylines: "Storylines"
            }
        }
    }

    public let people: PeopleBoardController, scenes: ScenesBoardController, storylines: StorylinesController
    public private(set) var kind: Kind
    let tabs = NSSegmentedControl(labels: Kind.allCases.map(\.name), trackingMode: .selectOne, target: nil, action: nil)
    private let session: ProjectSession
    private static let bar: CGFloat = 48

    public init(_ desk: PeopleDesk, _ session: ProjectSession, _ reader: BookReader) {
        self.session = session
        (people, scenes, storylines) = (PeopleBoardController(desk), ScenesBoardController(session, reader), StorylinesController(session, reader))
        scenes.chapter = desk.chapter
        // A board from a newer version isn't here yet. Where nobody is, the book itself can still be seen.
        kind = Kind(rawValue: session.memory.board) ?? (desk.hasSomebody ? .people : .storylines)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    public var onLeave: () -> Void = {} { didSet { (people.onLeave, scenes.onLeave, storylines.onLeave) = (onLeave, onLeave, onLeave) } }
    public var onOpenCard: (Who) -> Void = { _ in } {
        didSet { (people.onOpenCard, scenes.onOpenCard) = ({ [onOpenCard] in onOpenCard(.item($0)) }, onOpenCard) }
    }
    public var onGo: (Passage, SectionID) -> Void = { _, _ in } { didSet { (people.onGo, scenes.onGo) = (onGo, onGo) } }
    /// The author wants to go to a scene or a chapter.
    public var onOpen: (ContentsItem.ID) -> Void = { _ in } { didSet { storylines.onOpen = onOpen } }
    public var textSize: CGFloat = PageLook.usualSize { didSet { (people.textSize, scenes.textSize, storylines.textSize) = (textSize, textSize, textSize) } }

    public override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 760, height: 700))
        tabs.controlSize = .large
        tabs.segmentDistribution = .fillEqually
        tabs.selectedSegment = Kind.allCases.firstIndex(of: kind) ?? 0
        (tabs.target, tabs.action) = (self, #selector(choose(_:)))
        tabs.setAccessibilityLabel("Board")
        tabs.setAccessibilityIdentifier("BoardSwitch")
        tabs.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tabs)
        NSLayoutConstraint.activate([
            tabs.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            tabs.centerXAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerXAnchor),
            tabs.widthAnchor.constraint(equalToConstant: 100 * CGFloat(Kind.allCases.count)),
        ])
        put(current)
    }

    /// Whether there is anything to see on one of them: somebody, or words of the story.
    public static func hasSomething(_ desk: PeopleDesk, _ project: Project) -> Bool { desk.hasSomebody || StorylinesBook.hasWords(project) }

    private var current: NSViewController & InPlaceOfPage { page(kind) }
    private func page(_ kind: Kind) -> NSViewController & InPlaceOfPage {
        switch kind {
        case .people: people
        case .scenes: scenes
        case .storylines: storylines
        }
    }

    private func put(_ page: NSViewController) {
        addChild(page)
        page.view.frame = view.bounds
        page.view.autoresizingMask = [.width, .height]
        // Nothing of a board begins below the switch.
        page.view.additionalSafeAreaInsets.top = Self.bar
        view.addSubview(page.view, positioned: .below, relativeTo: tabs)
    }

    /// Shows one of the boards. It looks where it did the last time, and has the keyboard if the one before had it.
    public func show(_ new: Kind) {
        guard new != kind else { return }
        guard isViewLoaded else { return keep(new) }
        let old = current, holder = view.window?.firstResponder as? NSView
        let hadKeyboard = holder?.isDescendant(of: old.view) == true
        keep(new)
        tabs.selectedSegment = Kind.allCases.firstIndex(of: new) ?? 0
        old.view.removeFromSuperview()
        old.removeFromParent()
        put(current)
        if hadKeyboard { current.focus() }
        NSAccessibility.post(element: view, notification: .layoutChanged)
        guard view.window != nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let page = current.view
        page.alphaValue = 0
        NSAnimationContext.runAnimationGroup {
            $0.duration = 0.2
            page.animator().alphaValue = 1
        }
    }

    private func keep(_ new: Kind) { (kind, session.memory.board) = (new, new.rawValue) }

    @objc private func choose(_ sender: NSSegmentedControl) { show(Kind.allCases[sender.selectedSegment]) }

    /// The one after this, and from the last the first again.
    public func showNext() {
        let all = Kind.allCases
        show(all[(all.firstIndex(of: kind)! + 1) % all.count])
    }

    // MARK: In place of the page

    public func focus() { current.focus() }
    public var placeForKeyboard: NSView? { current.placeForKeyboard }

    public func closed() {
        people.closed()
        scenes.closed()
        storylines.closed()
    }

    /// Each of them keeps its own place when it goes out of sight.
    public func rememberPlace() {
        switch kind {
        case .people: people.rememberPlace()
        case .scenes: scenes.rememberPlace()
        case .storylines: storylines.rememberPlace()
        }
    }
}
