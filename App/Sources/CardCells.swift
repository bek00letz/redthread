import AppKit
import ProjectEditor
import StoryCards

/// A line of the author's words or a name, and quietly below it where that is.
final class WordsCell: NSTableCellView, ListCell {
    enum Style { case name, quote, concluded, card }

    private let words = RowWords(wrappingLabelWithString: ""), line = NSTextField(wrappingLabelWithString: "")
    private let more = NSButton()
    private var place = RowLook.Place.list { didSet { if place != oldValue { dress() } } }
    private var isFading = false, isInHand = false
    private var makeMenu: (() -> [NSMenuItem])?

    init(_ style: Style, _ textSize: CGFloat) {
        super.init(frame: .zero)
        identifier = Self.id(style, textSize)
        let scale = textSize / PageLook.usualSize
        switch style {
        case .name, .concluded, .card: words.font = .systemFont(ofSize: max(12, (NSFont.preferredFont(forTextStyle: .body).pointSize * scale).rounded()), weight: .medium)
        // The author's own words, in the letters of the book.
        case .quote: words.font = PageLook.font(max(14, (textSize * 0.82).rounded()))
        }
        line.font = .preferredFont(forTextStyle: .subheadline)
        words.maximumNumberOfLines = style == .quote ? 4 : 2
        // Below a conclusion stand the words it comes from.
        line.maximumNumberOfLines = style == .concluded ? 5 : 2
        for label in [words, line] {
            label.isSelectable = false
            label.isSpoken = label === words
            label.cell?.truncatesLastVisibleLine = true
            label.setContentCompressionResistancePriority(.init(1), for: .horizontal)
            label.setContentHuggingPriority(.init(1), for: .horizontal)
        }
        let texts = NSStackView(views: [words, line])
        texts.orientation = .vertical
        texts.alignment = .width
        texts.spacing = 2
        more.isBordered = false
        more.imagePosition = .imageOnly
        more.image = NSImage(systemSymbolName: style == .card ? "chevron.forward" : "ellipsis.circle", accessibilityDescription: nil)
        more.target = self
        more.action = #selector(showMore)
        more.alphaValue = style == .card ? 1 : 0
        more.toolTip = style == .card ? nil : "More"
        // VoiceOver has the same as actions of the row.
        more.isSpoken = false
        more.isEnabled = style != .card
        isCard = style == .card
        for part in [texts, more] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            addSubview(part)
        }
        // The list itself leaves some room beside its rows.
        let margin = PanelHeading.margin - 6
        NSLayoutConstraint.activate([
            texts.topAnchor.constraint(equalTo: topAnchor, constant: 7), texts.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -7),
            texts.leadingAnchor.constraint(equalTo: leadingAnchor, constant: margin),
            texts.trailingAnchor.constraint(equalTo: style == .name ? trailingAnchor : more.leadingAnchor, constant: style == .name ? -margin : -4),
            more.trailingAnchor.constraint(equalTo: trailingAnchor, constant: 6 - margin),
            more.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            more.widthAnchor.constraint(equalToConstant: 24), more.heightAnchor.constraint(equalToConstant: 24),
        ])
    }

    private var isCard = false

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    static func id(_ style: Style, _ textSize: CGFloat) -> NSUserInterfaceItemIdentifier { .init("\(style) \(textSize)") }

    /// - Parameters:
    ///   - tip: what pointing at the words says.
    ///   - spoken: what VoiceOver says first, for what others see by the colour and the heading.
    ///   - isFading: it is quieter than the others, because it comes later or is just being read again.
    func show(
        _ text: String, _ below: String, tip: String? = nil, spoken: String? = nil, isFading: Bool = false, menu: (() -> [NSMenuItem])? = nil, onPress: @escaping () -> Void
    ) {
        words.stringValue = text
        line.stringValue = below
        line.isHidden = below.isEmpty
        words.toolTip = tip
        self.isFading = isFading
        makeMenu = menu
        words.onPress = {
            onPress()
            return true
        }
        words.setAccessibilityLabel([spoken ?? "", text, below].filter { !$0.isEmpty }.joined(separator: ", "))
        words.spokenActions = { Self.actions(menu?() ?? []) }
        dress()
    }

    /// What the author said about words that are gone. It only says so. The menu is there for a right click and VoiceOver.
    func show(_ lost: LostWords, menu: @escaping () -> [NSMenuItem]) {
        show(lost.text, lost.line, isFading: true) {}
        words.spokenActions = { Self.actions(menu()) }
    }

    /// The menu, one step deep, for whoever can't see it.
    private static func actions(_ items: [NSMenuItem]) -> [NSAccessibilityCustomAction] {
        items.flatMap { item -> [NSAccessibilityCustomAction] in
            if let menu = item.submenu {
                return menu.items.filter { $0.isEnabled && $0.state == .off }.map { inner in action("\(item.title): \(inner.title)", inner) }
            }
            return item.isSeparatorItem || !item.isEnabled ? [] : [action(item.title, item)]
        }
    }

    private static func action(_ name: String, _ item: NSMenuItem) -> NSAccessibilityCustomAction {
        NSAccessibilityCustomAction(name: name) {
            guard let action = item.action else { return false }
            return NSApp.sendAction(action, to: item.target, from: item)
        }
    }

    func dress(_ place: RowLook.Place, isInHand: Bool) {
        self.place = place
        guard !isCard, makeMenu != nil, self.isInHand != isInHand else { return }
        self.isInHand = isInHand
        if Motion.isReduced || window?.isVisible != true { return more.alphaValue = isInHand ? 1 : 0 }
        NSAnimationContext.runAnimationGroup { context in
            Motion.settle(context, 0.2)
            more.animator().alphaValue = isInHand ? 1 : 0
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        dress()
    }

    private func dress() {
        let strong = RowLook(.title, place, in: effectiveAppearance).words, quiet = RowLook(.scene, place, in: effectiveAppearance).words
        words.textColor = isFading ? quiet : strong
        line.textColor = quiet
        more.contentTintColor = quiet
    }

    @objc private func showMore() {
        let menu = NSMenu()
        menu.items = makeMenu?() ?? []
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: more.isFlipped ? more.bounds.maxY + 4 : -4), in: more)
    }
}

/// A heading between rows, or a remark after them.
final class RemarkCell: NSTableCellView {
    private let label = NSTextField(wrappingLabelWithString: "")
    static let heading = NSUserInterfaceItemIdentifier("Heading"), remark = NSUserInterfaceItemIdentifier("Remark")

    init(isHeading: Bool) {
        super.init(frame: .zero)
        identifier = isHeading ? Self.heading : Self.remark
        let size = NSFont.preferredFont(forTextStyle: isHeading ? .subheadline : .callout).pointSize
        label.font = .systemFont(ofSize: size, weight: isHeading ? .semibold : .regular)
        label.textColor = RowLook.quiet
        label.isSelectable = false
        if isHeading { label.speakAsHeading() }
        label.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        let margin = PanelHeading.margin - 6
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: topAnchor, constant: isHeading ? 12 : 8),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: isHeading ? -2 : -4),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: margin),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -margin),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(_ words: String) { label.stringValue = words }
}
