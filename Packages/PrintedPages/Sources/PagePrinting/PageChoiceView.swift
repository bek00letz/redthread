import AppKit
import PrintedPages
import ProjectModel

/// Which pages, and how large. The same in the window that saves a PDF and in the one that prints.
public final class PageChoiceView: NSView {
    /// When printing, the paper is chosen above, in macOS's own part of the window. A manuscript fills it, so asking for
    /// its size a second time would only raise the question which of the two counts.
    public enum Place { case saving, printing }

    public private(set) var choice: PageChoice
    /// The author chose something else.
    public var onChange: (PageChoice) -> Void = { _ in }
    /// What the pages will lack, said before any paper is used.
    public var missing: String? {
        didSet {
            makeRoom()
            updateWords()
        }
    }

    private let place: Place, region: Locale
    private let kinds = NSPopUpButton(), sizes = NSPopUpButton()
    private let kindName = NSTextField(labelWithString: "Pages:"), sizeName = NSTextField(labelWithString: "Size:")
    private let words = NSTextField(wrappingLabelWithString: "")
    private static let width = 300.0
    private lazy var wordsHeight = words.heightAnchor.constraint(equalToConstant: 0)
    /// What was chosen for the other kind comes back with it.
    private var lastSizes: [PageKind: PaperSize] = [:]

    /// - Parameter region: decides which size is the usual one of a kind that wasn't chosen before.
    public init(_ choice: PageChoice, _ place: Place, in region: Locale = .current) {
        (self.choice, self.place, self.region) = (choice, place, region)
        super.init(frame: .zero)
        lastSizes[choice.kind] = choice.size
        kinds.addItems(withTitles: choice.script == nil ? PageChoice.kinds.map(PageChoice.name(of:)) : [choice.name])
        for (button, name) in [(kinds, "Pages"), (sizes, "Size")] {
            button.setAccessibilityLabel(name)
            button.target = self
            button.action = #selector(choose(_:))
        }
        words.font = .preferredFont(forTextStyle: .subheadline)
        words.textColor = .secondaryLabelColor
        words.isSelectable = false
        words.preferredMaxLayoutWidth = Self.width

        let grid = NSGridView(views: [[kindName, kinds], [NSGridCell.emptyContentView, words], [sizeName, sizes]])
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 1).xPlacement = .leading
        grid.rowAlignment = .firstBaseline
        grid.rowSpacing = 8
        grid.columnSpacing = 8
        grid.translatesAutoresizingMaskIntoConstraints = false
        addSubview(grid)
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: topAnchor, constant: 16), grid.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -16),
            grid.centerXAnchor.constraint(equalTo: centerXAnchor), widthAnchor.constraint(greaterThanOrEqualTo: grid.widthAnchor, constant: 40),
            // Both as wide as the longest of all they can say, so neither changes its width.
            kinds.widthAnchor.constraint(equalToConstant: Self.menuWidth), sizes.widthAnchor.constraint(equalTo: kinds.widthAnchor),
            words.widthAnchor.constraint(equalToConstant: Self.width), wordsHeight,
        ])
        // A script has one kind of page. What it is stands there, and there is nothing to choose.
        grid.row(at: 0).isHidden = choice.script != nil
        makeRoom()
        update()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Made in code") }

    @objc private func choose(_ sender: NSPopUpButton) {
        let kind = choice.script == nil ? PageChoice.kinds[max(0, kinds.indexOfSelectedItem)] : choice.kind
        let size = sender === sizes && sizes.indexOfSelectedItem >= 0 ? PageChoice.sizes(for: kind)[sizes.indexOfSelectedItem] : lastSizes[kind]
        let new = PageChoice(kind, size, script: choice.script, in: region)
        lastSizes[kind] = new.size
        guard new != choice else { return }
        choice = new
        update()
        onChange(new)
    }

    /// The size comes last, and its room stays when it has nothing to ask. So nothing moves, and no gap is left either.
    private var asksForSize: Bool { place == .saving || choice.kind == .book }

    private func update() {
        kinds.selectItem(withTitle: choice.name)
        sizes.removeAllItems()
        sizes.addItems(withTitles: PageChoice.sizes(for: choice.kind).map(PageChoice.name(of:)))
        sizes.selectItem(withTitle: PageChoice.name(of: choice.size))
        for part in [sizeName, sizes] { part.isHidden = !asksForSize }
        updateWords()
    }

    private func updateWords() { words.stringValue = words(for: choice) }

    private func words(for choice: PageChoice) -> String { [choice.explanation, missing].compactMap(\.self).joined(separator: "\n") }

    /// As much as the longest words need, whichever kind is chosen. Nothing around it moves then.
    private func makeRoom() {
        let heights = PageChoice.kinds.map { kind in
            words.stringValue = words(for: PageChoice(kind, script: choice.script, in: region))
            return words.sizeThatFits(NSSize(width: Self.width, height: .greatestFiniteMagnitude)).height
        }
        wordsHeight.constant = ceil(heights.max() ?? 0)
        setFrameSize(fittingSize)
    }

    private static var menuWidth: Double {
        let menu = NSPopUpButton()
        menu.addItems(withTitles: PageChoice.kinds.map(PageChoice.name(of:)) + PageChoice.kinds.flatMap(PageChoice.sizes(for:)).map(PageChoice.name(of:)))
        menu.sizeToFit()
        return ceil(menu.frame.width)
    }

    /// For tests: what somebody would do with the mouse.
    package func pick(_ title: String) {
        for button in [kinds, sizes] where !button.isHidden && button.itemTitles.contains(title) {
            button.selectItem(withTitle: title)
            choose(button)
            return
        }
    }
    package var shown: [String] { [choice.script == nil ? kinds.titleOfSelectedItem : nil, words.stringValue, sizes.isHidden ? nil : sizes.titleOfSelectedItem].compactMap(\.self) }
}
