import AppKit
import PrintedPages
import ProjectEditor

/// The whole book in small, one opening beside the other, with a ring around the one that is being read.
@MainActor
final class WholeBookView: NSScrollView {
    var onOpen: (_ page: Int) -> Void { get { grid.onOpen } set { grid.onOpen = newValue } }
    var onLeave: () -> Void { get { grid.onLeave } set { grid.onLeave = newValue } }
    let grid = BookGrid()

    init() {
        super.init(frame: .zero)
        drawsBackground = false
        hasVerticalScroller = true
        autohidesScrollers = true
        automaticallyAdjustsContentInsets = true
        documentView = grid
        contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(grid, selector: #selector(BookGrid.scrolled), name: NSView.boundsDidChangeNotification, object: contentView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        grid.fill()
    }
}

@MainActor
final class BookGrid: NSView {
    var onOpen: (_ page: Int) -> Void = { _ in }
    var onLeave: () -> Void = {}

    private var book: PrintedPages?, images: PageImages?
    private(set) var openings = Openings(pages: 0, isBound: true, inPairs: true)
    private(set) var chosen = 0
    private(set) var pointed: Int? { didSet { if pointed != oldValue { mark() } } }
    private var shown: [Int: OpeningLayer] = [:]
    private let ring = CAShapeLayer(), hover = CAShapeLayer()
    private var spoken: [Int: SpokenOpening] = [:]

    private static let sheetWidth: CGFloat = 86, gap = CGSize(width: 22, height: 24), edge: CGFloat = 22
    private var columns = 1, left: CGFloat = 0

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
        wantsLayer = true
        for line in [hover, ring] {
            line.fillColor = nil
            layer?.addSublayer(line)
        }
        ring.lineWidth = 2.5
        hover.lineWidth = 1.5
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("The whole book")
        setAccessibilityIdentifier("WholeBook")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    // MARK: The book

    func show(_ book: PrintedPages, _ images: PageImages, at page: Int) {
        clear()
        (self.book, self.images) = (book, images)
        images.onArrival = { [weak self] page in
            guard let self else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            shown[openings.opening(with: page)]?.show(images)
            CATransaction.commit()
        }
        openings = Openings(pages: book.pages.count, isBound: book.design.isBound, inPairs: true)
        chosen = openings.opening(with: page)
        fill()
        place()
        reveal(inTheMiddle: true)
    }

    func close() {
        clear()
        (book, images, pointed, isPointerHere) = (nil, nil, nil, false)
        openings.pages = 0
    }

    private func clear() {
        for opening in shown.values { opening.root.removeFromSuperlayer() }
        (shown, spoken) = ([:], [:])
    }

    // MARK: Its places

    private var pixel: CGFloat { 1 / (window?.backingScaleFactor ?? 2) }
    private var fit: PageFit? {
        guard let book else { return nil }
        let size = book.design.size, isBound = book.design.isBound
        // Two sheets of a manuscript stand close, so that they are one step like an opening.
        return PageFit(page: CGSize(width: Self.sheetWidth, height: (Self.sheetWidth * size.height / size.width).rounded()), gap: isBound ? 0 : 4)
    }

    /// As wide as there is room, and at least as high, so that a click below a short book is one on the book too.
    func fill() {
        guard let fit, let around = enclosingScrollView else { return }
        let insets = around.contentInsets, room = around.contentView.bounds.size, width = room.width - insets.left - insets.right
        guard width > 1 else { return }
        let step = fit.size.width + Self.gap.width, columns = max(1, Int((width - 2 * Self.edge + Self.gap.width) / step))
        let left = max(((width - CGFloat(columns) * step + Self.gap.width) / 2).rounded(), 8)
        let rows = (openings.count + columns - 1) / columns
        let height = 2 * Self.edge + CGFloat(rows) * (fit.size.height + Self.gap.height) - Self.gap.height
        let size = NSSize(width: width, height: max(height, room.height - insets.top - insets.bottom))
        guard columns != self.columns || left != self.left || size != frame.size else { return }
        (self.columns, self.left) = (columns, left)
        setFrameSize(size)
        place()
    }

    func frame(of opening: Int) -> CGRect {
        guard let fit else { return .zero }
        return CGRect(
            x: left + CGFloat(opening % columns) * (fit.size.width + Self.gap.width),
            y: Self.edge + CGFloat(opening / columns) * (fit.size.height + Self.gap.height), width: fit.size.width, height: fit.size.height
        )
    }

    private func opening(at point: CGPoint) -> Int? {
        guard let fit else { return nil }
        let row = Int((point.y - Self.edge) / (fit.size.height + Self.gap.height)), column = Int((point.x - left) / (fit.size.width + Self.gap.width))
        guard point.y >= Self.edge, point.x >= left, column < columns else { return nil }
        let index = row * columns + column
        return index < openings.count && frame(of: index).contains(point) ? index : nil
    }

    @objc func scrolled() {
        place()
        // The pointer rests, and something else is under it now.
        if isPointerHere { pointed = openingAtPointer }
    }

    /// Only what can be seen, and a little around it, has layers and pictures.
    private func place() {
        guard let book, let fit, openings.count > 0 else { return }
        let sight = visibleRect.isEmpty ? NSRect(x: 0, y: 0, width: bounds.width, height: 800) : visibleRect
        let height = fit.size.height + Self.gap.height, rows = Int(max(sight.minY - Self.edge, 0) / height)...Int(max(sight.maxY - Self.edge, 0) / height)
        let near = max(rows.lowerBound * columns, 0)..<max(min((rows.upperBound + 1) * columns, openings.count), rows.lowerBound * columns)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, opening) in shown where !near.contains(index) {
            opening.root.removeFromSuperlayer()
            shown[index] = nil
        }
        for index in near {
            let layer = shown[index] ?? OpeningLayer(openings.pages(in: index))
            if shown[index] == nil {
                layer.show(images)
                self.layer?.insertSublayer(layer.root, below: hover)
                shown[index] = layer
            }
            layer.arrange(fit, isBound: book.design.isBound, effectiveAppearance)
            layer.root.frame = frame(of: index)
        }
        CATransaction.commit()
        mark()
        let around = max(near.lowerBound - near.count, 0)..<min(near.upperBound + near.count, openings.count)
        let order = Array(near) + around.filter { !near.contains($0) }
        images?.want(order.flatMap { openings.pages(in: $0).map(\.page) }, width: Int((fit.page.width / pixel).rounded()))
    }

    private func mark() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            ring.strokeColor = PageColor.line.cgColor
            hover.strokeColor = NSColor.tertiaryLabelColor.cgColor
        }
        // As far from the paper as it is wide, and rounder by as much.
        func outline(_ index: Int?) -> CGPath? { index.map { CGPath(roundedRect: frame(of: $0).insetBy(dx: -5, dy: -5), cornerWidth: 5, cornerHeight: 5, transform: nil) } }
        ring.path = openings.count > 0 ? outline(chosen) : nil
        hover.path = outline(pointed == chosen ? nil : pointed)
        CATransaction.commit()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        place()
    }

    // MARK: Choosing

    private func reveal(inTheMiddle: Bool = false) {
        let rect = frame(of: chosen)
        if inTheMiddle, let clip = enclosingScrollView?.contentView {
            let top = min(max(rect.midY - clip.bounds.height / 2, 0), max(bounds.height - clip.bounds.height, 0))
            scroll(NSPoint(x: 0, y: top - (enclosingScrollView?.contentInsets.top ?? 0)))
        } else { scrollToVisible(rect.insetBy(dx: 0, dy: -Self.gap.height)) }
    }

    private func choose(_ opening: Int) {
        guard (0..<openings.count).contains(opening) else { return NSSound.beep() }
        chosen = opening
        reveal()
        mark()
        if window?.isVisible == true, let name = spokenName(opening) {
            NSAccessibility.post(element: window as Any, notification: .announcementRequested, userInfo: [
                .announcement: name, .priority: NSAccessibilityPriorityLevel.high.rawValue,
            ])
        }
    }

    func open(_ opening: Int) { if let page = openings.pages(in: opening).first?.page { onOpen(page) } }

    /// Where the pointer is in the window. Tests say so themselves.
    lazy var pointer: () -> CGPoint? = { [weak self] in self?.window?.mouseLocationOutsideOfEventStream }
    /// The opening under the pointer, for whoever spreads their fingers there.
    var openingAtPointer: Int? {
        guard let point = pointer().map({ convert($0, from: nil) }), visibleRect.contains(point) else { return nil }
        return opening(at: point)
    }

    override func keyDown(with event: NSEvent) {
        switch ReadingKey(event) {
        case .left: choose(chosen - 1)
        case .right: choose(chosen + 1)
        case .up: choose(chosen - columns)
        case .down: choose(min(chosen + columns, max(openings.count - 1, chosen + 1)))
        case .first: choose(0)
        case .last: choose(openings.count - 1)
        case .open: open(chosen)
        case .leave: onLeave()
        case .next, .previous:
            // Space opens, as in every list of pictures. The other two go on by what can be seen.
            if event.charactersIgnoringModifiers == " " { return open(chosen) }
            let rows = max(1, Int(visibleRect.height / (frame(of: 0).height + Self.gap.height))) * columns
            choose(min(max(chosen + (ReadingKey(event) == .next ? rows : -rows), 0), openings.count - 1))
        case nil: super.keyDown(with: event)
        }
    }

    private var isPointerHere = false
    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseMoved(with event: NSEvent) { (isPointerHere, pointed) = (true, opening(at: convert(event.locationInWindow, from: nil))) }
    override func mouseExited(with event: NSEvent) { (isPointerHere, pointed) = (false, nil) }
    /// The opening the button went down on. Whoever lets go somewhere else thought better of it.
    private var pressed: Int?
    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        pressed = opening(at: convert(event.locationInWindow, from: nil))
        guard let pressed else { return }
        chosen = pressed
        mark()
    }
    override func mouseUp(with event: NSEvent) {
        defer { pressed = nil }
        if let pressed, opening(at: convert(event.locationInWindow, from: nil)) == pressed { open(pressed) }
    }

    // MARK: Read aloud

    private func spokenName(_ opening: Int) -> String? { book.map { PageWords.place(of: openings.pages(in: opening).map(\.page), in: $0, isShort: false) } }

    override func accessibilityChildren() -> [Any]? {
        shown.keys.sorted().map { index in
            if let known = spoken[index] { return known }
            let made = SpokenOpening(spokenName(index) ?? "", index, in: self)
            spoken[index] = made
            return made
        }
    }
}

/// One opening of the whole book, as a button.
final class SpokenOpening: NSAccessibilityElement {
    private struct Place: @unchecked Sendable {
        weak var view: BookGrid?
        let opening: Int
    }

    private let place: Place

    @MainActor
    init(_ name: String, _ opening: Int, in view: BookGrid) {
        place = Place(view: view, opening: opening)
        super.init()
        setAccessibilityParent(view)
        setAccessibilityRole(.button)
        setAccessibilityLabel(name)
    }

    override func accessibilityFrame() -> NSRect {
        let place = place
        return MainActor.assumeIsolated { place.view.map { NSAccessibility.screenRect(fromView: $0, rect: $0.frame(of: place.opening)) } ?? .zero }
    }
    override func accessibilityPerformPress() -> Bool {
        let place = place
        return MainActor.assumeIsolated {
            place.view?.open(place.opening)
            return place.view != nil
        }
    }
}
