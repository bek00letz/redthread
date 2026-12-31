import AppKit
import ProjectEditor
import ProjectModel
import ProjectSession

/// One project: its cover, and what `LibraryProject.words` says about it.
final class LibraryCell: NSTableCellView {
    private let cover = CoverView()
    private let title = SpokenLabel(labelWithString: "")
    private let place = NSTextField(labelWithString: "")
    private let facts = NSTextField(labelWithString: "")
    /// A project can have been moved, be one of two and be in trouble, all at once.
    private let notes = (0..<3).map { _ in NoteView() }
    /// The one thing that helps, or a way to stop what is going on.
    private let button = NSButton(title: "", target: nil, action: nil)
    private let busySign = NSProgressIndicator()
    private let more = NSButton()
    private let texts = NSStackView()
    private var buttonLine: NSStackView?
    private var canStop = false

    var onHelp: () -> Void = {}
    var onStop: () -> Void = {}
    var makeMenu: () -> NSMenu = { NSMenu() }
    var spokenActions: () -> [NSAccessibilityCustomAction] {
        get { title.actions }
        set { title.actions = newValue }
    }

    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? { spokenActions() }

    init(_ id: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        identifier = id
        let factsLine = NSStackView(views: [busySign, facts]), buttonLine = NSStackView(views: [button, NSView()])
        self.buttonLine = buttonLine
        var lines: [NSView] = [title, place, factsLine]
        lines += notes
        lines.append(buttonLine)
        for line in lines { texts.addArrangedSubview(line) }
        // At most two lines, whichever way they run. They always start at the same edge, so the list stays straight.
        title.maximumNumberOfLines = 2
        title.cell?.wraps = true
        title.cell?.truncatesLastVisibleLine = true
        title.lineBreakMode = .byWordWrapping
        let edge: NSTextAlignment = userInterfaceLayoutDirection == .rightToLeft ? .right : .left
        for label in [title, place, facts] {
            label.alignment = edge
            label.baseWritingDirection = .natural
            label.setContentCompressionResistancePriority(.init(1), for: .horizontal)
            label.setContentHuggingPriority(.init(1), for: .horizontal)
        }
        place.lineBreakMode = .byTruncatingTail
        place.allowsExpansionToolTips = true
        // In a narrow window the day goes to a second line, because half a date says nothing.
        facts.maximumNumberOfLines = 2
        facts.cell?.wraps = true
        facts.lineBreakMode = .byWordWrapping

        busySign.style = .spinning
        busySign.controlSize = .small
        busySign.setContentHuggingPriority(.required, for: .horizontal)
        factsLine.spacing = 6
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.target = self
        button.action = #selector(press)

        more.image = NSImage(systemSymbolName: "ellipsis.circle", accessibilityDescription: "More")
        more.imagePosition = .imageOnly
        more.isBordered = false
        more.toolTip = "More"
        more.target = self
        more.action = #selector(showMore)
        more.alphaValue = 0

        texts.orientation = .vertical
        // Every line is as wide as the column, so each knows where to wrap.
        texts.alignment = .width
        texts.spacing = 3
        for view in [cover, texts, more] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        let height = heightAnchor.constraint(equalToConstant: 0)
        height.priority = .init(2)
        NSLayoutConstraint.activate([
            cover.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 22),
            cover.topAnchor.constraint(equalTo: topAnchor, constant: 13),
            cover.widthAnchor.constraint(equalToConstant: CoverView.size.width),
            cover.heightAnchor.constraint(equalToConstant: CoverView.size.height),
            bottomAnchor.constraint(greaterThanOrEqualTo: cover.bottomAnchor, constant: 13),
            texts.leadingAnchor.constraint(equalTo: cover.trailingAnchor, constant: 14),
            texts.trailingAnchor.constraint(equalTo: more.leadingAnchor, constant: -8),
            texts.topAnchor.constraint(equalTo: topAnchor, constant: 14),
            bottomAnchor.constraint(greaterThanOrEqualTo: texts.bottomAnchor, constant: 14),
            more.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -20),
            more.topAnchor.constraint(equalTo: topAnchor, constant: 11),
            more.widthAnchor.constraint(equalToConstant: 24), more.heightAnchor.constraint(equalToConstant: 24),
            height,
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// - Parameter busy: what is going on with it right now.
    func show(_ project: LibraryProject, _ words: LibraryProject.Words, busy: String?, canStop: Bool) {
        dressFonts()
        title.stringValue = words.title
        title.toolTip = project.url.map { "\(words.title)\n\(Self.address($0))" } ?? words.title
        place.stringValue = words.place ?? ""
        place.isHidden = words.place == nil
        // In the place of what is there already, so the row keeps its height.
        facts.stringValue = Self.breakingBetween(busy ?? words.facts)
        busySign.isHidden = busy == nil
        if busy == nil { busySign.stopAnimation(nil) } else { busySign.startAnimation(nil) }
        for (index, view) in notes.enumerated() {
            view.isHidden = !words.notes.indices.contains(index)
            if !view.isHidden { view.show(words.notes[index]) }
        }
        self.canStop = canStop
        buttonLine?.isHidden = words.remedy == nil && !canStop
        button.title = canStop ? "Stop" : words.remedy == .tryAgain ? "Try again" : "Find it…"
        button.setAccessibilityLabel("\(button.title) \(words.title)")
        cover.show(project.project, isMissing: project.isMissing)
        dressColors()
    }

    /// Only between the facts may a line end, never inside a date.
    private static func breakingBetween(_ facts: String) -> String {
        let parts = facts.components(separatedBy: " · ")
        return parts.count == 1 ? facts : parts.map { $0.replacingOccurrences(of: " ", with: "\u{A0}") }.joined(separator: "\u{A0}· ")
    }

    /// Folders by the names the Finder shows, without the folder of the app's sandbox.
    private static func address(_ url: URL) -> String {
        FileManager.default.componentsToDisplay(forPath: url.deletingLastPathComponent().path)?.joined(separator: " › ")
            ?? url.deletingLastPathComponent().path
    }

    /// The size chosen for text holds here too.
    private func dressFonts() {
        let scale = max(0.9, (AppDelegate.shared?.textSize ?? PageLook.usualSize) / PageLook.usualSize)
        func size(_ style: NSFont.TextStyle) -> CGFloat { (NSFont.preferredFont(forTextStyle: style).pointSize * scale).rounded() }
        title.font = .systemFont(ofSize: size(.title3), weight: .semibold)
        place.font = .systemFont(ofSize: size(.body))
        facts.font = .monospacedDigitSystemFont(ofSize: size(.callout), weight: .regular)
        for note in notes { note.font = .systemFont(ofSize: size(.callout)) }
    }

    /// The row is chosen and the keyboard is in the list.
    var isOnAccent = false { didSet { if isOnAccent != oldValue { dressColors() } } }
    /// The row is pointed at or chosen, so what can be done with it shows.
    var isInHand = false {
        didSet {
            guard isInHand != oldValue else { return }
            if Motion.isReduced { return more.alphaValue = isInHand ? 1 : 0 }
            NSAnimationContext.runAnimationGroup { context in
                Motion.settle(context, 0.2)
                more.animator().alphaValue = isInHand ? 1 : 0
            }
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        dressColors()
    }

    private func dressColors() {
        let strong: NSColor = !isOnAccent ? .labelColor
            : SelectionView.usesOwnAccent(effectiveAppearance) ? SelectionView.onAccent : .alternateSelectedControlTextColor
        let soft = isOnAccent ? strong : quiet
        title.textColor = strong
        for label in [place, facts] { label.textColor = soft }
        more.contentTintColor = soft
        for note in notes { note.dress(strong: strong, soft: soft, isOnAccent: isOnAccent) }
    }

    @objc private func press() { if canStop { onStop() } else { onHelp() } }
    @objc private func showMore() {
        makeMenu().popUp(positioning: nil, at: NSPoint(x: 0, y: more.isFlipped ? more.bounds.maxY + 4 : -4), in: more)
    }
}

/// The title of a row. For VoiceOver this is the row, so what can be done with it is found here.
private final class SpokenLabel: NSTextField {
    var actions: () -> [NSAccessibilityCustomAction] = { [] }
    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? { actions() }
}

/// A sign and a sentence. The sign is never alone, and neither is its colour.
private final class NoteView: NSStackView {
    private let sign = NSImageView()
    private let text = NSTextField(wrappingLabelWithString: "")
    private var isProblem = false
    var font: NSFont? {
        get { text.font }
        set {
            text.font = newValue
            sign.symbolConfiguration = newValue.map { .init(pointSize: $0.pointSize, weight: .regular) }
        }
    }

    init() {
        super.init(frame: .zero)
        addArrangedSubview(sign)
        addArrangedSubview(text)
        spacing = 5
        alignment = .firstBaseline
        text.isSelectable = false
        text.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        text.setContentHuggingPriority(.init(1), for: .horizontal)
        sign.setContentHuggingPriority(.required, for: .horizontal)
        sign.setContentCompressionResistancePriority(.required, for: .horizontal)
        sign.setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(_ note: LibraryProject.Words.Note) {
        text.stringValue = note.text
        isProblem = note.kind == .problem
        let name = switch note.kind {
        case .place: "folder"
        case .cloud: "icloud.and.arrow.down"
        case .readOnly: "lock"
        case .unnamed: "pencil.line"
        case .problem: "exclamationmark.triangle"
        }
        sign.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
    }

    func dress(strong: NSColor, soft: NSColor, isOnAccent: Bool) {
        text.textColor = isProblem ? strong : soft
        sign.contentTintColor = isProblem && !isOnAccent ? .systemOrange : soft
    }
}

/// A plain cover in a pastel, until the author adds artwork. The same project always has the same one.
private final class CoverView: NSView {
    static let size = NSSize(width: 42, height: 56)
    /// Lavender is left out, because it marks what is chosen.
    private static let pastels = Pastel.allCases.filter { $0 != .lavender }
    private var color = pastels[0]
    private var isMissing = false

    func show(_ project: ProjectID?, isMissing: Bool) {
        let id = project.map { "\($0)" } ?? ""
        color = Self.pastels[Int(id.unicodeScalars.reduce(UInt32(7)) { $0 &* 31 &+ $1.value } % UInt32(Self.pastels.count))]
        self.isMissing = isMissing
        needsDisplay = true
    }

    override func isAccessibilityElement() -> Bool { false }

    override func draw(_ rect: NSRect) {
        // A little darker at night, so that the covers don't glare.
        let chosen = color.choice.chosen, paint = effectiveAppearance.isDark ? chosen.blended(withFraction: 0.14, of: .black) ?? chosen : chosen
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 5, yRadius: 5)
        let line = effectiveAppearance.isHighContrast ? NSColor.labelColor : NSColor(white: 0, alpha: 0.16)
        if isMissing {
            // An empty place in the shelf, still in the book's colour.
            paint.withAlphaComponent(0.28).setFill()
            shape.fill()
            shape.setLineDash([3, 3], count: 2, phase: 0)
            (effectiveAppearance.isHighContrast ? NSColor.labelColor : NSColor.tertiaryLabelColor).setStroke()
            return shape.stroke()
        }
        paint.setFill()
        shape.fill()
        line.setStroke()
        shape.stroke()
        // The fold beside the spine, on the side the book is bound.
        let x = userInterfaceLayoutDirection == .rightToLeft ? bounds.maxX - 6 : 5
        NSColor(white: 0, alpha: 0.10).setFill()
        NSRect(x: x, y: 1, width: 1, height: bounds.height - 2).fill()
    }
}

/// Shows which project is chosen, in the same way as the sidebar, and which one is pointed at.
final class LibraryRowView: NSTableRowView {
    private let selection = SelectionView()
    private var tracking: NSTrackingArea?
    private var isPointedAt = false { didSet { if isPointedAt != oldValue { update() } } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        selection.isHidden = true
        addSubview(selection)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        // Air above and below, so that the first one does not touch the title of the window.
        selection.frame = NSRect(
            x: SidebarRowView.inset, y: 3, width: max(0, size.width - SidebarRowView.inset * 2), height: max(0, size.height - 6)
        )
    }

    override var selectionHighlightStyle: NSTableView.SelectionHighlightStyle { get { .none } set {} }
    override var isSelected: Bool { didSet { update() } }
    override var isEmphasized: Bool { didSet { update() } }
    override var interiorBackgroundStyle: NSView.BackgroundStyle {
        isSelected && isEmphasized && !SelectionView.usesOwnAccent(effectiveAppearance) ? .emphasized : .normal
    }

    override func didAddSubview(_ view: NSView) {
        super.didAddSubview(view)
        update()
    }

    private func update() {
        selection.isHidden = !isSelected
        selection.isEmphasized = isEmphasized
        for case let cell as LibraryCell in subviews {
            cell.isOnAccent = isSelected && isEmphasized
            cell.isInHand = isSelected || isPointedAt
        }
        needsDisplay = true
    }

    override func drawBackground(in rect: NSRect) {
        guard isPointedAt, !isSelected else { return }
        NSColor.labelColor.withAlphaComponent(0.05).setFill()
        NSBezierPath(roundedRect: selection.frame, xRadius: SidebarRowView.radius, yRadius: SidebarRowView.radius).fill()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
        // The list may have moved under a pointer that did not.
        if let window, window.isKeyWindow { isPointedAt = visibleRect.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil)) }
    }

    override func mouseEntered(with event: NSEvent) { isPointedAt = true }
    override func mouseExited(with event: NSEvent) { isPointedAt = false }
}
