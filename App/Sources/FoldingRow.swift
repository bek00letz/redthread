import AppKit

/// One line in a bar above the page. Where that is too narrow, some of its views go to a line of their own below.
///
/// The page can be as narrow as the sidebar, so a bar must never ask for more: AppKit would make the window wider for it.
/// That is why nothing in here holds its width as firmly as the window does.
final class FoldingRow: NSStackView {
    /// Shown on the line below now.
    private(set) var isFolded = false { didSet { onFold() } }
    var onFold: () -> Void = {}
    private let line: NSStackView, below = NSStackView()
    private let folding: [NSView], index: Int
    /// Those that take what the others leave, with the least width at which each is still of use.
    private let roomy: [ObjectIdentifier: CGFloat]
    private let spare: NSView?
    private var edges: [NSView: NSLayoutConstraint] = [:]

    /// - Parameters:
    ///   - roomy: the views that take what the others leave, with the least width at which each is still of use.
    ///   - folding: neighbours in `views` that go below together. Their buttons get smaller if they have to.
    ///   - spare: one of those, which goes if there is no room even then. The menu has to offer the same.
    init(_ views: [NSView], roomy: [(NSView, CGFloat)], folding: [NSView], spare: NSView? = nil, spacing: CGFloat) {
        line = NSStackView(views: views)
        self.folding = folding
        index = views.firstIndex { $0 === folding.first } ?? views.count
        self.roomy = Dictionary(uniqueKeysWithValues: roomy.map { (ObjectIdentifier($0.0), $0.1) })
        self.spare = spare
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        self.spacing = 6
        for row in [line, below] {
            row.spacing = spacing
            row.alignment = .centerY
        }
        addArrangedSubview(line)
        toTheEdge(line)
        for view in views where self.roomy[ObjectIdentifier(view)] == nil {
            view.setContentCompressionResistancePriority(.init(NSLayoutConstraint.Priority.windowSizeStayPut.rawValue - 1), for: .horizontal)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// A line goes from one edge to the other, so that what is at its end stays there.
    private func toTheEdge(_ row: NSView) {
        let edge = row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -edgeInsets.right)
        edge.isActive = true
        edges[row] = edge
    }

    override var edgeInsets: NSEdgeInsets {
        didSet { for edge in edges.values { edge.constant = -edgeInsets.right } }
    }

    // MARK: Fitting

    private struct Fitted: Equatable { var width: CGFloat, isShown: [Bool], titles: [String] }
    private var fitted: Fitted?

    private func width(of view: NSView) -> CGFloat { roomy[ObjectIdentifier(view)] ?? view.fittingSize.width }

    private func needed(_ views: [NSView]) -> CGFloat {
        let shown = views.filter { !$0.isHidden || $0 === spare }
        return shown.map(width).reduce(0, +) + line.spacing * CGFloat(max(0, shown.count - 1)) + edgeInsets.left + edgeInsets.right
    }

    override func layout() {
        super.layout()
        // Only what changes how much room there has to be. Otherwise a count that grows would move the buttons.
        let now = Fitted(width: bounds.width, isShown: folding.map { !$0.isHidden || $0 === spare }, titles: folding.map { ($0 as? NSButton)?.title ?? "" })
        guard bounds.width > 0, now != fitted else { return }
        fitted = now
        resize(.regular)
        let isNarrow = now.isShown.contains(true) && bounds.width < needed(line.arrangedSubviews.filter { !folding.contains($0) } + folding)
        if isNarrow, bounds.width < needed(folding) { resize(.small) }
        spare?.isHidden = isNarrow && bounds.width < needed(folding)
        if isNarrow != isFolded { fold(isNarrow) }
        super.layout()
    }

    private func resize(_ size: NSControl.ControlSize) {
        for case let control as NSControl in folding where !(control is NSTextField) && control.controlSize != size { control.controlSize = size }
    }

    private func fold(_ isNarrow: Bool) {
        isFolded = isNarrow
        // A button keeps the keyboard when it moves.
        let focused = (window?.firstResponder as? NSView).flatMap { view in folding.contains { view.isDescendant(of: $0) } ? view : nil }
        for view in folding { view.removeFromSuperview() }
        if isNarrow {
            for view in folding { below.addArrangedSubview(view) }
            addArrangedSubview(below)
            toTheEdge(below)
        } else {
            below.removeFromSuperview()
            for (offset, view) in folding.enumerated() { line.insertArrangedSubview(view, at: index + offset) }
        }
        if let focused { window?.makeFirstResponder(focused) }
    }
}
