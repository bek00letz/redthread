import AppKit
import ProjectEditor
import StoryCards

/// A line of the author's words or a name, and quietly below it where that is.
final class WordsCell: NSTableCellView, ListCell, DropCell {
    /// `line` only says where something is, right below the name on a card.
    enum Style { case name, quote, concluded, card, line }

    /// What the loupe does.
    struct Find {
        var title: String
        var act: @MainActor () -> Void
    }

    private let words = RowWords(wrappingLabelWithString: ""), line = CutLabel(wrappingLabelWithString: "")
    private let more = NSButton(), find = NSButton(), buttons = NSStackView()
    private var onFind: () -> Void = {}
    /// What stands below the words when nothing is dragged over them.
    private var below = ""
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
        case .line: words.font = .preferredFont(forTextStyle: .subheadline)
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
        for (button, symbol, action) in [(find, "magnifyingglass", #selector(doFind)), (more, "chevron.forward", #selector(showMore))] {
            button.isBordered = false
            button.imagePosition = .imageOnly
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            button.target = self
            button.action = action
            // VoiceOver has the same as actions of the row.
            button.isSpoken = false
            button.isHidden = true
            button.widthAnchor.constraint(equalToConstant: Self.button).isActive = true
            button.heightAnchor.constraint(equalToConstant: Self.button).isActive = true
            buttons.addArrangedSubview(button)
        }
        (isCard, isName, hasButtons) = (style == .card, style == .line, style != .card && style != .name)
        if isCard { more.isHidden = false }
        more.isEnabled = !isCard
        buttons.alphaValue = isCard ? 1 : 0
        buttons.spacing = 0
        buttons.detachesHiddenViews = true
        // With large letters the room beside them is worth more than the room below.
        if scale > 1.4, style != .line { buttons.orientation = .vertical }
        for part in [texts, buttons] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            addSubview(part)
        }
        // The list itself leaves some room beside its rows.
        let margin = PanelHeading.margin - 6
        NSLayoutConstraint.activate([
            texts.topAnchor.constraint(equalTo: topAnchor, constant: 7), texts.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -7),
            texts.leadingAnchor.constraint(equalTo: leadingAnchor, constant: margin),
            texts.trailingAnchor.constraint(equalTo: style == .name ? trailingAnchor : buttons.leadingAnchor, constant: style == .name ? -margin : -2),
            buttons.trailingAnchor.constraint(equalTo: trailingAnchor, constant: 8 - margin),
            buttons.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            buttons.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -2),
        ])
    }

    /// As large as a small control of the Mac is at most, so that two beside each other are not mixed up.
    private static let button: CGFloat = 28
    private var isCard = false, isName = false, hasButtons = false

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    static func id(_ style: Style, _ textSize: CGFloat) -> NSUserInterfaceItemIdentifier { .init("\(style) \(textSize)") }

    /// - Parameters:
    ///   - tip: what pointing at the words says.
    ///   - spoken: what VoiceOver says first, for what others see by the colour and the heading.
    ///   - isFading: it is quieter than the others, because it comes later or is just being read again.
    ///   - find: shows them in the book, with one click on a loupe.
    ///   - menu: what else can be done. Without any of it there is no button.
    func show(
        _ text: String, _ below: String, tip: String? = nil, spoken: String? = nil, isFading: Bool = false, find: Find? = nil, menu: (() -> [NSMenuItem])? = nil,
        onPress: @escaping () -> Void
    ) {
        words.stringValue = text
        (self.below, isAnnouncing) = (below, false)
        line.stringValue = below
        line.whole = below
        line.isHidden = below.isEmpty
        words.whole = tip ?? text
        self.isFading = isFading
        makeMenu = menu
        onFind = find?.act ?? {}
        if hasButtons {
            self.find.isHidden = find == nil
            self.find.toolTip = find?.title
            more.stand(for: menu?() ?? [])
        }
        words.onPress = {
            onPress()
            return true
        }
        words.setAccessibilityLabel([spoken ?? "", text, below].filter { !$0.isEmpty }.joined(separator: ", "))
        words.spokenActions = { (find.map { [NSMenuItem.doing($0.title, $0.act)] } ?? []).flatMap { Self.actions([$0]) } + Self.actions(menu?() ?? []) }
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
        guard hasButtons, self.isInHand != isInHand else { return }
        self.isInHand = isInHand
        // What there is to do may have changed since.
        if isInHand { more.stand(for: makeMenu?() ?? []) }
        if Motion.isReduced || window?.isVisible != true { return buttons.alphaValue = isInHand ? 1 : 0 }
        NSAnimationContext.runAnimationGroup { context in
            Motion.settle(context, 0.2)
            buttons.animator().alphaValue = isInHand ? 1 : 0
        }
    }

    func announce(_ words: String?) {
        line.stringValue = words ?? below
        line.isHidden = line.stringValue.isEmpty
        isAnnouncing = words != nil
        dress()
    }

    private var isAnnouncing = false

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        dress()
    }

    private func dress() {
        let strong = RowLook(.title, place, in: effectiveAppearance).words, quiet = RowLook(.scene, place, in: effectiveAppearance).words
        words.textColor = isFading || isName ? quiet : strong
        line.textColor = isAnnouncing ? strong : quiet
        for button in [find, more] { button.contentTintColor = quiet }
    }

    @objc private func doFind() { onFind() }
    @objc private func showMore() { NSMenu.open(makeMenu?() ?? [], below: more) }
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
