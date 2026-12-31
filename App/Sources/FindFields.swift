import AppKit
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
