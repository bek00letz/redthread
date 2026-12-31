import AppKit
import ProjectEditor
import ProjectSession

/// The field for the words to look for, the same in the bar and in the list. The magnifier has the two options.
final class FindField: NSSearchField, NSSearchFieldDelegate {
    var onLook: (String) -> Void = { _ in }
    var onStep: (_ isForward: Bool) -> Void = { _ in }
    var onClose: () -> Void = {}
    /// Up and down go through a list below, while the keyboard stays here.
    var hasListBelow = false

    init() {
        super.init(frame: .zero)
        delegate = self
        sendsWholeSearchString = false
        maximumRecents = 0
        controlSize = .regular
        setAccessibilityIdentifier("FindField")
        setContentCompressionResistancePriority(.init(200), for: .horizontal)
        setContentHuggingPriority(.init(1), for: .horizontal)
        let menu = NSMenu(title: "Options")
        menu.items = FindController.options()
        searchMenuTemplate = menu
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(_ query: FindQuery) {
        // Never while it is being typed in: an input method may be in the middle of a word.
        if stringValue != query.words, (currentEditor() as? NSTextView)?.hasMarkedText() != true { stringValue = query.words }
    }

    func controlTextDidChange(_ notification: Notification) {
        if (currentEditor() as? NSTextView)?.hasMarkedText() == true { return }
        onLook(stringValue)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(NSResponder.insertNewline(_:)): onStep(NSApp.currentEvent?.modifierFlags.contains(.shift) != true)
        case #selector(NSResponder.cancelOperation(_:)): onClose()
        case #selector(NSResponder.moveDown(_:)) where hasListBelow: onStep(true)
        case #selector(NSResponder.moveUp(_:)) where hasListBelow: onStep(false)
        default: return false
        }
        return true
    }
}

/// The field for the new words.
final class ReplaceField: NSTextField, NSTextFieldDelegate {
    var onChange: (String) -> Void = { _ in }
    var onReturn: () -> Void = {}
    var onClose: () -> Void = {}

    init() {
        super.init(frame: .zero)
        delegate = self
        placeholderString = "Replace with"
        bezelStyle = .roundedBezel
        cell?.usesSingleLineMode = true
        cell?.isScrollable = true
        setAccessibilityLabel("Replace with")
        setAccessibilityIdentifier("ReplaceField")
        setContentCompressionResistancePriority(.init(200), for: .horizontal)
        setContentHuggingPriority(.init(1), for: .horizontal)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(_ words: String) {
        if stringValue != words, (currentEditor() as? NSTextView)?.hasMarkedText() != true { stringValue = words }
    }

    func controlTextDidChange(_ notification: Notification) {
        if (currentEditor() as? NSTextView)?.hasMarkedText() != true { onChange(stringValue) }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(NSResponder.insertNewline(_:)): onReturn()
        case #selector(NSResponder.cancelOperation(_:)): onClose()
        default: return false
        }
        return true
    }
}

/// The line under the field for the new words. While that is empty it offers to take the words out instead, and
/// otherwise it says what becomes of them. An empty field alone decides nothing. Both have the same room, so nothing
/// moves when the first letter is typed.
final class ReplaceLine: NSView {
    var onRemove: (Bool) -> Void = { _ in }
    private let remove = NSButton(checkboxWithTitle: "Remove the words", target: nil, action: nil)
    private let words = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        remove.controlSize = .small
        remove.font = .preferredFont(forTextStyle: .subheadline)
        remove.target = self
        remove.action = #selector(toggle)
        remove.toolTip = "Takes out what was found, with nothing in its place"
        remove.setAccessibilityIdentifier("RemoveWords")
        words.font = .preferredFont(forTextStyle: .subheadline)
        words.textColor = RowLook.quiet
        words.lineBreakMode = .byTruncatingTail
        words.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        words.setAccessibilityIdentifier("ReplacePreview")
        for view in [remove, words] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: leadingAnchor), view.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
                view.centerYAnchor.constraint(equalTo: centerYAnchor),
            ])
        }
        heightAnchor.constraint(equalToConstant: ceil(max(remove.fittingSize.height, words.fittingSize.height))).isActive = true
        setContentHuggingPriority(.required, for: .vertical)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(_ search: BookSearch) {
        remove.isHidden = !search.replacement.isEmpty
        remove.state = search.isRemoving ? .on : .off
        remove.isEnabled = !search.isAtWork
        words.isHidden = !remove.isHidden
        words.stringValue = search.plan?.summary ?? ""
        words.toolTip = words.stringValue
    }

    @objc private func toggle() { onRemove(remove.state == .on) }
}

/// Shows and hides the part for replacing.
final class ReplaceSwitch: NSButton {
    init() {
        super.init(frame: .zero)
        let command = FindController.replaceItem()
        image = NSImage(systemSymbolName: "arrow.left.arrow.right", accessibilityDescription: nil)
        imagePosition = .imageOnly
        title = ""
        setButtonType(.pushOnPushOff)
        bezelStyle = .accessoryBarAction
        toolTip = MainMenu.tip(command, "Replace")
        // The button that replaces is called "Replace".
        setAccessibilityLabel("Find and replace")
        setAccessibilityIdentifier("ReplaceSwitch")
        setContentHuggingPriority(.required, for: .horizontal)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }
}
