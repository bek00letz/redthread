import AppKit
import PinboardPage
import ProjectEditor
import ProjectModel
import ProjectSession

/// The panel on the right: what the app knows about the place the author is at, and about the people and places in the
/// book. The first is their own note about the scene, which is theirs alone and never part of the book.
///
/// "Where was I?" takes the place of the note for a while. It never comes by itself.
final class InspectorController: NSViewController {
    enum Page: Int { case scene, people, holes, lastPlaces }

    let jotting: JottingEditor
    let lastPlaces = LastPlacesPage()
    let people: PeopleController
    let holes = HolesPage()
    private let scenePage: ScenePage, session: ProjectSession
    /// The names are the headings of the pages. Here they would not fit into a narrow panel.
    private let tabs = NSSegmentedControl()
    private(set) var page: Page
    var isShowingLastPlaces: Bool { page == .lastPlaces }
    /// Something has the place of the pages for a while, and they are as they were when it goes.
    private(set) var guest: NSView?
    /// The author wants one of the pages while somebody else has their place.
    var onWanted: () -> Void = {}
    /// The author chose a page. The first one follows the caret and has to be brought up to date.
    var onTurn: () -> Void = {}

    /// - Parameter desk: puts things on the pinboard, and says what belongs to whom.
    init(_ session: ProjectSession, desk: PinboardDesk) {
        self.session = session
        jotting = JottingEditor(session, clipboard: Clipboard(type: Product.clipboardType), margin: NSSize(width: PanelHeading.margin, height: 4))
        scenePage = ScenePage(jotting, desk)
        people = PeopleController(session, desk: desk)
        page = .scene
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func loadView() {
        view = PanelView(frame: NSRect(x: 0, y: 0, width: SidebarFit.usualInspector, height: 700))
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.group)
        view.setAccessibilityLabel("Inspector")
        fillTabs()
        tabs.trackingMode = .selectOne
        tabs.target = self
        tabs.action = #selector(turn)
        tabs.setAccessibilityLabel("What the inspector shows")
        tabs.setAccessibilityIdentifier("InspectorPages")
        tabs.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tabs)
        NSLayoutConstraint.activate([
            tabs.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8), tabs.centerXAnchor.constraint(equalTo: view.centerXAnchor),
        ])
        for page in pages.values {
            addChild(page)
            page.view.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(page.view)
            NSLayoutConstraint.activate([
                page.view.topAnchor.constraint(equalTo: tabs.bottomAnchor, constant: 4),
                page.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
                page.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                page.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            ])
            page.view.isHidden = page !== pages[self.page]
        }
        tabs.selectedSegment = tab(of: page)
    }

    private var pages: [Page: NSViewController] { [.scene: scenePage, .people: people, .holes: holes, .lastPlaces: lastPlaces] }

    /// Whether the author has left anything open. Until then nobody sees that there could be such a list.
    private(set) var hasHoles = false

    func show(_ rows: [HolesPage.Row]) {
        hasHoles = !rows.isEmpty
        holes.show(rows)
        fillTabs()
    }

    /// Finding back is about the scenes, so it counts as their page.
    private func tab(of page: Page) -> Int { page == .lastPlaces ? 0 : page.rawValue }

    /// The one for the holes stays as long as their page is open, also when the last one was just filled.
    private func fillTabs() {
        var all = [("text.bubble", "In my head"), ("person.2", "People and places")]
        if hasHoles || page == .holes { all.append(("square.dashed", "Holes")) }
        guard tabs.segmentCount != all.count else { return }
        tabs.segmentCount = all.count
        for (index, (symbol, name)) in all.enumerated() {
            tabs.setImage(NSImage(systemSymbolName: symbol, accessibilityDescription: name), forSegment: index)
            tabs.setToolTip(name, forSegment: index)
            tabs.setWidth(44, forSegment: index)
        }
        tabs.selectedSegment = tab(of: page)
    }

    func lend(to view: NSView?) {
        loadViewIfNeeded()
        guard view !== guest else { return }
        guest?.removeFromSuperview()
        guest = view
        tabs.isHidden = view != nil
        for (page, controller) in pages { controller.view.isHidden = view != nil || page != self.page }
        guard let view else { return pages[page]?.view.fadeIn() ?? () }
        view.translatesAutoresizingMaskIntoConstraints = false
        self.view.addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: self.view.safeAreaLayoutGuide.topAnchor), view.bottomAnchor.constraint(equalTo: self.view.bottomAnchor),
            view.leadingAnchor.constraint(equalTo: self.view.leadingAnchor), view.trailingAnchor.constraint(equalTo: self.view.trailingAnchor),
        ])
        view.fadeIn()
    }

    /// The parts that stand for somebody, where a pin can be let go.
    var takers: [TakingView] { [scenePage.taker, people.cardPage.taker] }
    /// What belongs to somebody, there.
    var ownPins: [OwnPinsView] { [scenePage.ownPins, people.cardPage.ownPins] }

    /// The scene the author is at now.
    /// - Parameter subjects: that scene for the pinboard, and then the chapter it is in.
    func follow(_ owner: NoteOwner?, _ name: PlaceName?, _ subjects: [Subject] = []) {
        loadViewIfNeeded()
        scenePage.show(name, subjects)
        jotting.show(owner, named: name?.title ?? "")
    }

    func show(_ new: Page) {
        loadViewIfNeeded()
        if guest != nil { onWanted() }
        guard new != page else { return }
        page = new
        fillTabs()
        tabs.selectedSegment = tab(of: new)
        // The others are out of the way at once for the keyboard and for VoiceOver.
        for (page, controller) in pages { controller.view.isHidden = page != new }
        pages[new]?.view.fadeIn()
        onTurn()
    }

    @objc private func turn() { if let page = Page(rawValue: tabs.selectedSegment) { show(page) } }
}

/// The colour of the sidebar, which is not the colour of the page.
private final class PanelView: NSView {
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = RowLook.tint.cgColor }
}

/// The heading of a page in the panel, and a quiet line below it.
final class PanelHeading: NSStackView {
    private let title: CutLabel, line = CutLabel(labelWithString: "")
    /// Where words begin, in the lists as well.
    static let margin: CGFloat = 20

    init(_ words: String, _ style: NSFont.TextStyle = .headline, lines: Int = 1) {
        title = CutLabel(labelWithString: words)
        super.init(frame: .zero)
        title.font = .systemFont(ofSize: NSFont.preferredFont(forTextStyle: style).pointSize, weight: .semibold)
        title.speakAsHeading()
        line.font = .preferredFont(forTextStyle: .subheadline)
        line.textColor = RowLook.quiet
        for label in [title, line] {
            label.lineBreakMode = .byTruncatingTail
            label.setContentCompressionResistancePriority(.init(1), for: .horizontal)
            addArrangedSubview(label)
        }
        if lines > 1 {
            title.maximumNumberOfLines = lines
            title.lineBreakMode = .byWordWrapping
            title.cell?.truncatesLastVisibleLine = true
        }
        line.isHidden = true
        orientation = .vertical
        alignment = .leading
        spacing = 2
        translatesAutoresizingMaskIntoConstraints = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func call(_ words: String) {
        title.stringValue = words
        title.whole = words
    }

    /// The line keeps its room when there is nothing to say, so that nothing below it moves.
    func say(_ words: String, tip: String? = nil) {
        line.isHidden = false
        line.stringValue = words.isEmpty ? " " : words
        line.isSpoken = !words.isEmpty
        line.whole = tip ?? words
    }
}

/// What belongs to the scene the caret is in.
private final class ScenePage: NSViewController {
    private let jotting: JottingEditor
    private let heading = PanelHeading("In my head")
    let taker: TakingView, ownPins: OwnPinsView
    private var subject: Subject?

    init(_ jotting: JottingEditor, _ desk: PinboardDesk) {
        self.jotting = jotting
        taker = TakingView(desk)
        ownPins = OwnPinsView(desk, heading: nil, margin: PanelHeading.margin)
        ownPins.taker = taker
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func loadView() {
        view = taker
        taker.subject = { [weak self] in self?.subject }
        addChild(jotting)
        jotting.view.translatesAutoresizingMaskIntoConstraints = false
        jotting.pass(taker.types) { [weak taker] drag in taker.flatMap { $0.bringsFile(drag) ? $0 : nil } }
        for part in [heading, jotting.view, ownPins] { view.addSubview(part) }
        NSLayoutConstraint.activate([
            heading.topAnchor.constraint(equalTo: view.topAnchor, constant: 12),
            heading.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: PanelHeading.margin),
            heading.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -PanelHeading.margin),
            jotting.view.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 8),
            jotting.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            jotting.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            jotting.view.bottomAnchor.constraint(equalTo: ownPins.topAnchor),
            ownPins.leadingAnchor.constraint(equalTo: view.leadingAnchor), ownPins.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            ownPins.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            // The note itself is what this page is for.
            ownPins.heightAnchor.constraint(lessThanOrEqualTo: view.heightAnchor, multiplier: 0.5),
        ])
    }

    func show(_ name: PlaceName?, _ subjects: [Subject]) {
        loadViewIfNeeded()
        subject = subjects.first
        // There is a place to write above already.
        ownPins.show(subject, with: Array(subjects.dropFirst()))
        heading.say(name?.title ?? "", tip: name.map { [$0.title, $0.chapter].compactMap { $0 }.joined(separator: "\n") })
    }
}
