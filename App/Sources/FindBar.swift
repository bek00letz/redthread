import AppKit
import ProjectEditor
import ProjectSession

/// The slim bar above the page, for finding in one chapter. It has a second line for replacing, which stays away until
/// it is asked for.
final class FindBarController: NSSplitViewItemAccessoryViewController {
    weak var owner: FindController?

    private let field = FindField(), new = ReplaceField()
    private let status = NSTextField(labelWithString: "")
    private let steps = NSSegmentedControl()
    private let replaceSwitch = ReplaceSwitch()
    private let one = NSButton(title: "Replace", target: nil, action: nil), all = NSButton(title: "Replace all", target: nil, action: nil)
    private let line = ReplaceLine()
    private let replacing = NSStackView()
    private var statusWidth: NSLayoutConstraint?
    private var finding: FoldingRow?

    override func loadView() {
        field.onLook = { [weak self] in self?.owner?.look($0) }
        field.onStep = { [weak self] in self?.owner?.step($0) }
        field.onClose = { [weak self] in self?.owner?.close() }
        line.onRemove = { [weak self] in self?.owner?.search.remove($0) }
        new.onChange = { [weak self] in self?.owner?.search.replace(with: $0) }
        new.onReturn = { [weak self] in self?.owner?.replaceCurrent() }
        new.onClose = { [weak self] in self?.owner?.close() }

        status.font = .monospacedDigitSystemFont(ofSize: NSFont.preferredFont(forTextStyle: .callout).pointSize, weight: .regular)
        status.textColor = .secondaryLabelColor
        status.alignment = .right
        status.lineBreakMode = .byTruncatingTail
        status.setAccessibilityIdentifier("FindStatus")
        let statusWidth = status.widthAnchor.constraint(equalToConstant: 72)
        statusWidth.isActive = true
        self.statusWidth = statusWidth

        let commands = [FindController.previousItem(), FindController.nextItem()]
        steps.segmentCount = 2
        steps.trackingMode = .momentary
        for (index, command) in commands.enumerated() {
            steps.setImage(NSImage(systemSymbolName: index == 0 ? "chevron.left" : "chevron.right", accessibilityDescription: command.title), forSegment: index)
            steps.setToolTip(MainMenu.tip(command), forSegment: index)
        }
        steps.target = self
        steps.action = #selector(step)
        steps.setAccessibilityLabel("Go through what was found")

        replaceSwitch.target = self
        replaceSwitch.action = #selector(toggleReplacing)
        let done = NSButton(title: "Done", target: self, action: #selector(close))
        done.toolTip = "Stop looking"
        for (button, action) in [(one, #selector(replaceOne)), (all, #selector(replaceAll))] {
            button.target = self
            button.action = action
        }
        for view in [steps, replaceSwitch, done, one, all] as [NSView] { view.setContentHuggingPriority(.required, for: .horizontal) }
        status.setContentHuggingPriority(.init(1), for: .horizontal)
        status.setContentCompressionResistancePriority(.init(200), for: .horizontal)
        // Without the arrows, Return and the Edit menu go through what was found.
        let finding = FoldingRow([field, status, steps, replaceSwitch, done], roomy: [(field, 110), (status, 72)], folding: [status, steps, replaceSwitch, done], spare: steps, spacing: 8)
        self.finding = finding
        finding.onFold = { [weak self] in self?.placeStatus() }
        let fields = FoldingRow([new, one, all], roomy: [(new, 110)], folding: [one, all], spacing: 8)

        replacing.setViews([fields, line], in: .top)
        replacing.orientation = .vertical
        replacing.alignment = .leading
        replacing.spacing = 4
        replacing.isHidden = true

        let rows = NSStackView(views: [finding, replacing])
        rows.orientation = .vertical
        rows.alignment = .width
        rows.spacing = 8
        rows.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
        for row in [finding, replacing] { row.widthAnchor.constraint(equalTo: rows.widthAnchor, constant: -24).isActive = true }
        for row in [fields, line] as [NSView] { row.widthAnchor.constraint(equalTo: replacing.widthAnchor).isActive = true }
        view = rows
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.group)
        view.setAccessibilityLabel("Find")
        view.setAccessibilityIdentifier("FindBar")
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        if let search = owner?.search { fitStatus(search) }
    }

    /// Always as wide as it can get, so that the field stands still while the count changes. In a narrow window there is
    /// room for the count alone.
    private func fitStatus(_ search: BookSearch) {
        let isWide = view.bounds.width >= 520
        statusWidth?.constant = isWide ? 160 : 72
        let place = isWide ? search.placeOfCurrent : nil
        status.stringValue = [place, search.status].compactMap { $0 }.joined(separator: " · ")
        status.toolTip = search.status == "Nothing found" ? search.nothingFound(in: "this chapter") : search.placeOfCurrent
    }

    /// Below the field it begins where the field does, and leaves the end of the line to the buttons.
    private func placeStatus() {
        guard let finding else { return }
        statusWidth?.isActive = !finding.isFolded
        status.alignment = finding.isFolded ? .left : .right
    }

    func show(_ search: BookSearch, name: String) {
        loadViewIfNeeded()
        field.show(search.query)
        field.placeholderString = name.isEmpty ? "Find" : "Find in \(name)"
        field.setAccessibilityLabel("Find in \(name)")
        fitStatus(search)
        steps.isEnabled = !search.result.matches.isEmpty
        replaceSwitch.isHidden = owner?.canReplace != true
        replaceSwitch.state = search.isReplacing ? .on : .off
        new.show(search.replacement)
        let count = search.plan?.count ?? 0
        one.title = search.verb
        all.title = "\(search.verb) all"
        one.isEnabled = search.plan != nil && !search.result.matches.isEmpty && !search.isAtWork
        all.isEnabled = count > 0 && !search.isAtWork
        all.toolTip = count == 0 ? nil : "\(search.verb)s \(count == 1 ? "1 place" : "\(count.formatted()) places") in \(name)"
        line.show(search)
        showReplacing(search.isReplacing)
    }

    private func showReplacing(_ isShown: Bool) {
        guard replacing.isHidden == isShown else { return }
        guard view.window?.isVisible == true, !Motion.isReduced else { return replacing.isHidden = !isShown }
        NSAnimationContext.runAnimationGroup { context in
            Motion.settle(context, 0.25)
            context.allowsImplicitAnimation = true
            replacing.animator().isHidden = !isShown
            view.window?.layoutIfNeeded()
        }
    }

    func focus() { view.window?.makeFirstResponder(field) }

    @objc private func step() { owner?.step(steps.selectedSegment == 1) }
    @objc private func close() { owner?.close() }
    @objc private func replaceOne() { owner?.replaceCurrent() }
    @objc private func replaceAll() { owner?.replaceAll() }
    @objc private func toggleReplacing() {
        owner?.search.show(isReplacing: replaceSwitch.state == .on)
        if replaceSwitch.state == .on { view.window?.makeFirstResponder(new) } else { focus() }
    }
}
