import AppKit
import ProjectEditor
import ProjectModel
import ProjectSession

/// The panel on the right: what the app knows about the place the author is at. For now that is their own note about the
/// scene, which is theirs alone and never part of the book. What comes later goes below it, on `ScenePage`.
///
/// "Where was I?" takes its place for a while. It never comes by itself, and the panel always begins with the scene.
final class InspectorController: NSViewController {
    let jotting: JottingEditor
    let lastPlaces = LastPlacesPage()
    private let scenePage: ScenePage
    private(set) var isShowingLastPlaces = false

    init(_ session: ProjectSession) {
        jotting = JottingEditor(session, clipboard: Clipboard(type: Product.clipboardType), margin: PanelHeading.margin)
        scenePage = ScenePage(jotting)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func loadView() {
        view = PanelView(frame: NSRect(x: 0, y: 0, width: SidebarFit.usualInspector, height: 700))
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.group)
        view.setAccessibilityLabel("Inspector")
        for page in [scenePage, lastPlaces] as [NSViewController] {
            addChild(page)
            page.view.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(page.view)
            NSLayoutConstraint.activate([
                page.view.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
                page.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
                page.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                page.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            ])
        }
        lastPlaces.view.isHidden = true
    }

    /// The scene the author is at now.
    func follow(_ owner: NoteOwner?, _ name: PlaceName?) {
        loadViewIfNeeded()
        scenePage.show(name)
        jotting.show(owner, named: name?.title ?? "")
    }

    /// Goes to "Where was I?" and back.
    func showLastPlaces(_ isShown: Bool) {
        loadViewIfNeeded()
        guard isShown != isShowingLastPlaces else { return }
        isShowingLastPlaces = isShown
        let new = isShown ? lastPlaces.view : scenePage.view, old = isShown ? scenePage.view : lastPlaces.view
        new.isHidden = false
        // Out of the way at once for the keyboard and for VoiceOver.
        old.isHidden = true
        guard view.window?.isVisible == true, !Motion.isReduced else { return new.alphaValue = 1 }
        new.alphaValue = 0
        NSAnimationContext.runAnimationGroup { context in
            Motion.settle(context, 0.25)
            new.animator().alphaValue = 1
        }
    }
}

/// The colour of the sidebar, which is not the colour of the page.
private final class PanelView: NSView {
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = RowLook.tint.cgColor }
}

/// The heading of a page in the panel, and a quiet line below it.
final class PanelHeading: NSStackView {
    private let title: NSTextField, line = NSTextField(labelWithString: "")
    /// Where words begin, in the lists as well.
    static let margin: CGFloat = 20

    init(_ words: String) {
        title = NSTextField(labelWithString: words)
        super.init(frame: .zero)
        title.font = .preferredFont(forTextStyle: .headline)
        title.speakAsHeading()
        line.font = .preferredFont(forTextStyle: .subheadline)
        line.textColor = RowLook.quiet
        for label in [title, line] {
            label.lineBreakMode = .byTruncatingTail
            label.setContentCompressionResistancePriority(.init(1), for: .horizontal)
            addArrangedSubview(label)
        }
        line.isHidden = true
        orientation = .vertical
        alignment = .leading
        spacing = 2
        translatesAutoresizingMaskIntoConstraints = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// The line keeps its room when there is nothing to say, so that nothing below it moves.
    func say(_ words: String, tip: String? = nil) {
        line.isHidden = false
        line.stringValue = words.isEmpty ? " " : words
        line.isSpoken = !words.isEmpty
        line.toolTip = tip
    }
}

/// What belongs to the scene the caret is in.
private final class ScenePage: NSViewController {
    private let jotting: JottingEditor
    private let heading = PanelHeading("In my head")

    init(_ jotting: JottingEditor) {
        self.jotting = jotting
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func loadView() {
        view = NSView()
        addChild(jotting)
        jotting.view.translatesAutoresizingMaskIntoConstraints = false
        for part in [heading, jotting.view] { view.addSubview(part) }
        NSLayoutConstraint.activate([
            heading.topAnchor.constraint(equalTo: view.topAnchor, constant: 12),
            heading.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: PanelHeading.margin),
            heading.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -PanelHeading.margin),
            jotting.view.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 8),
            jotting.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            jotting.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            jotting.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    func show(_ name: PlaceName?) {
        loadViewIfNeeded()
        heading.say(name?.title ?? "", tip: name.map { [$0.title, $0.chapter].compactMap { $0 }.joined(separator: "\n") })
    }
}
