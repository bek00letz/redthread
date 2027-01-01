import AppKit
import PrintedPages
import ProjectEditor
import ProjectModel

/// What there is to do while reading, in one line below the pages: the way back, where one is, and which pages these are.
@MainActor
final class ReadingStrip: NSView {
    static let height: CGFloat = 44

    let back = QuietButton("Back to writing", icon: "chevron.left"), place = QuietButton("")
    /// There only if the pages lack something of the book.
    let missing = NSButton()
    let choices = NSPopUpButton()
    var onChoose: (PageChoice) -> Void = { _ in }
    var onMissing: (String) -> Void = { _ in }

    private var all: [PageChoice] = []
    private let line = NSBox()
    private var words: (long: String, short: String) = ("", ""), losses: String?

    init() {
        super.init(frame: .zero)
        line.boxType = .separator
        list()
        choices.controlSize = .regular
        choices.font = .systemFont(ofSize: 12)
        choices.target = self
        choices.action = #selector(choose)
        choices.toolTip = "Which pages, and how large"
        choices.setAccessibilityLabel("Pages")
        choices.setAccessibilityIdentifier("ReadingChoice")
        back.toolTip = "Back to writing (esc). Double\u{2011}click a word to write there."
        back.setAccessibilityLabel("Back to writing")
        back.setAccessibilityIdentifier("ReadingBack")
        place.setAccessibilityIdentifier("ReadingPlace")
        missing.isBordered = false
        missing.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil)
        missing.contentTintColor = RowLook.quiet
        missing.target = self
        missing.action = #selector(tellMissing)
        missing.setAccessibilityLabel("Something is missing on these pages")
        for part in [line, back, place, missing, choices] as [NSView] { addSubview(part) }
        show(nil, nil)
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = NSColor.textBackgroundColor.cgColor }

    /// - Parameters:
    ///   - words: where one is. Nil while there are no pages.
    ///   - losses: what the pages lack.
    func show(_ words: (long: String, short: String)?, _ losses: String?) {
        self.words = words ?? ("", "")
        self.losses = losses
        place.isHidden = words == nil
        missing.isHidden = losses == nil
        missing.toolTip = losses
        needsLayout = true
    }

    /// What a click on where one is does.
    func offer(_ whole: Bool) { place.toolTip = whole ? "Show the whole book" : "Back to these pages" }

    var choice = PageChoice(.book) {
        didSet {
            if choice.script != oldValue.script { list() }
            choices.selectItem(at: all.firstIndex(of: choice) ?? 0)
        }
    }

    private func list() {
        all = choice.all
        choices.removeAllItems()
        choices.addItems(withTitles: all.map(\.shortName))
        needsLayout = true
    }

    @objc private func choose() {
        let new = all[max(choices.indexOfSelectedItem, 0)]
        if new != choice { onChoose(new) }
    }

    @objc private func tellMissing() { if let losses { onMissing(losses) } }

    override func layout() {
        super.layout()
        let safe = safeAreaInsets, room = NSRect(x: safe.left, y: 0, width: bounds.width - safe.left - safe.right, height: bounds.height)
        line.frame = NSRect(x: 0, y: 0, width: bounds.width, height: 1)
        let isNarrow = room.width < 620, middle = room.midY
        back.words = isNarrow ? "Write" : "Back to writing"
        back.setAccessibilityLabel("Back to writing")
        place.words = isNarrow ? words.short : words.long
        place.setAccessibilityLabel(words.long)
        func put(_ view: NSView, _ x: CGFloat, _ size: NSSize) { view.frame = NSRect(x: x.rounded(), y: (middle - size.height / 2).rounded(), width: size.width, height: size.height) }
        put(back, room.minX + 8, back.fittingSize)
        let choice = NSSize(width: ceil(choices.fittingSize.width), height: ceil(choices.fittingSize.height))
        put(choices, room.maxX - 14 - choice.width, choice)
        var right = choices.frame.minX - 6
        if !missing.isHidden {
            put(missing, right - 28, NSSize(width: 28, height: 28))
            right = missing.frame.minX - 4
        }
        // In the middle of the pages, unless something is in its way.
        let from = back.frame.maxX + 4, wide = min(place.fittingSize.width, max(right - from, 0))
        put(place, min(max(room.midX - wide / 2, from), right - wide), NSSize(width: wide, height: QuietButton.height))
    }
}
