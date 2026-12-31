import AppKit
import ProjectEditor
import ProjectSession

/// A chapter in the list of what was found.
final class FoundChapterCell: NSTableCellView, ListCell {
    static let id = NSUserInterfaceItemIdentifier("FoundChapter")
    static var height: CGFloat { 30 }
    private let name = NSTextField(labelWithString: ""), count = NSTextField(labelWithString: "")
    private let check = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    var onTick: () -> Void = {}

    init() {
        super.init(frame: .zero)
        identifier = Self.id
        name.font = .systemFont(ofSize: NSFont.preferredFont(forTextStyle: .subheadline).pointSize, weight: .semibold)
        name.lineBreakMode = .byTruncatingTail
        name.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        name.setContentHuggingPriority(.init(1), for: .horizontal)
        count.font = SidebarFooter.font
        count.setContentCompressionResistancePriority(.required, for: .horizontal)
        // Read out with the name.
        count.isSpoken = false
        check.allowsMixedState = true
        check.target = self
        check.action = #selector(tick)
        let line = NSStackView(views: [check, name, count])
        line.spacing = 6
        line.translatesAutoresizingMaskIntoConstraints = false
        addSubview(line)
        let usual = heightAnchor.constraint(equalToConstant: Self.height)
        usual.priority = .defaultHigh
        NSLayoutConstraint.activate([
            line.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16), line.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            line.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4), usual,
        ])
        dress(.list, isInHand: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(_ name: String, _ count: Int, _ tick: NSControl.StateValue?) {
        self.name.stringValue = name
        self.name.toolTip = name
        self.name.setAccessibilityLabel("\(name), \(count.formatted()) found")
        self.count.stringValue = count.formatted()
        check.isHidden = tick == nil
        check.state = tick ?? .on
        check.setAccessibilityLabel("Include all in \(name)")
    }

    func dress(_ place: RowLook.Place, isInHand: Bool) {
        name.textColor = RowLook(.heading, .list, in: effectiveAppearance).words
        count.textColor = name.textColor
    }

    @objc private func tick() { onTick() }
}

/// One place that was found: its sentence, with the words marked.
final class FoundCell: NSTableCellView, ListCell {
    static let id = NSUserInterfaceItemIdentifier("Found")
    static var font: NSFont { .preferredFont(forTextStyle: .callout) }
    private static var small: NSFont { .preferredFont(forTextStyle: .subheadline) }
    private static func line(_ font: NSFont) -> CGFloat { NSLayoutManager().defaultLineHeight(for: font) }
    static let height = (line(font) * 2 + 14).rounded(.up)
    static let heightWithPlace = (height + line(small) + 2).rounded(.up)
    /// A title takes one line.
    static let heightOfTitle = (line(font) + line(small) + 16).rounded(.up)

    private let words = NSTextField(wrappingLabelWithString: ""), spot = NSTextField(labelWithString: "")
    private let check = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private var sentence: FoundSentence?
    private var isLeftOut = false
    private var place = RowLook.Place.list
    var onTick: () -> Void = {}

    init() {
        super.init(frame: .zero)
        identifier = Self.id
        words.maximumNumberOfLines = 2
        words.cell?.truncatesLastVisibleLine = true
        words.isSelectable = false
        spot.font = Self.small
        spot.lineBreakMode = .byTruncatingTail
        for label in [words, spot] {
            label.setContentCompressionResistancePriority(.init(1), for: .horizontal)
            label.setContentHuggingPriority(.init(1), for: .horizontal)
        }
        check.target = self
        check.action = #selector(tick)
        check.setContentHuggingPriority(.required, for: .horizontal)
        let text = NSStackView(views: [spot, words])
        text.orientation = .vertical
        text.alignment = .width
        text.spacing = 2
        let line = NSStackView(views: [check, text])
        line.alignment = .top
        line.spacing = 6
        line.translatesAutoresizingMaskIntoConstraints = false
        addSubview(line)
        // For a list whose rows are as high as they need. Where they all have one height, that one holds.
        let below = line.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -7)
        below.priority = .defaultLow
        NSLayoutConstraint.activate([
            line.topAnchor.constraint(equalTo: topAnchor, constant: 7),
            line.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16), line.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            below,
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// - Parameter tick: nil while nothing is to be replaced.
    func show(_ sentence: FoundSentence, _ place: String?, isTitle: Bool, _ tick: NSControl.StateValue?, isAlreadySo: Bool) {
        self.sentence = sentence
        words.maximumNumberOfLines = isTitle ? 1 : 2
        spot.stringValue = place ?? ""
        spot.isHidden = place == nil
        check.isHidden = tick == nil
        check.state = isAlreadySo ? .off : tick ?? .on
        // What already reads like that can't be replaced.
        check.isEnabled = !isAlreadySo
        isLeftOut = tick == .off || isAlreadySo
        let whole = sentence.before + sentence.words + sentence.after
        check.setAccessibilityLabel("Include: \(whole)")
        words.toolTip = whole
        dress()
    }

    func dress(_ place: RowLook.Place, isInHand: Bool) {
        guard place != self.place else { return }
        self.place = place
        dress()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        dress()
    }

    private func dress() {
        guard let sentence else { return }
        words.attributedStringValue = sentence.dressed(place, in: effectiveAppearance, isLeftOut: isLeftOut)
        spot.textColor = RowLook(.scene, place, in: effectiveAppearance).words
    }

    @objc private func tick() { onTick() }
}

extension FoundSentence {
    /// The sentence in a list, with the words marked.
    /// - Parameter isLeftOut: nothing happens to it, so it is quieter than the others.
    func dressed(_ place: RowLook.Place, in appearance: NSAppearance, isLeftOut: Bool) -> NSAttributedString {
        let color = RowLook(isLeftOut ? .scene : .title, place, in: appearance).words, font = FoundCell.font, text = NSMutableAttributedString()
        func add(_ words: String, _ more: [NSAttributedString.Key: Any] = [:]) {
            text.append(NSAttributedString(string: words, attributes: [.font: font, .foregroundColor: color].merging(more) { $1 }))
        }
        add(before)
        // Heavier and underlined, so that it is not a matter of colour. Words that will be gone are crossed out.
        add(words, [.font: NSFont.systemFont(ofSize: font.pointSize, weight: .bold), state == .takenOut ? .strikethroughStyle : .underlineStyle: NSUnderlineStyle.single.rawValue])
        add(after)
        return text
    }
}
