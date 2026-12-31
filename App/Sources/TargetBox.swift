import AppKit
import SwiftUI

/// Where a target is typed. Nothing in it means no target.
///
/// It is AppKit's field, because it has to have the keyboard as soon as it is there. The panel around it leaves the keyboard
/// to the page until something in it asks for it, and with SwiftUI's `FocusState` that sometimes came too late: the author
/// clicked, typed, and the words went nowhere.
struct TargetBox: NSViewRepresentable {
    let name: String
    let words: Int?
    let onAim: (Int?) -> Void
    /// The author is done with it, and it can go.
    let onEnd: () -> Void
    let onLeave: () -> Void

    func makeNSView(context: Context) -> TargetField { TargetField() }

    func updateNSView(_ field: TargetField, context: Context) {
        field.setAccessibilityLabel(name)
        (field.onAim, field.onEnd, field.onLeave) = (onAim, onEnd, onLeave)
        field.show(words)
    }
}

final class TargetField: NSTextField, NSTextFieldDelegate {
    var onAim: (Int?) -> Void = { _ in }
    var onEnd: () -> Void = {}
    var onLeave: () -> Void = {}
    private var shown: String?
    /// What stands in it, also when the editor is gone with the window.
    private var typed = ""

    init() {
        super.init(frame: .zero)
        font = .monospacedDigitSystemFont(ofSize: NSFont.preferredFont(forTextStyle: .body).pointSize, weight: .regular)
        alignment = .right
        placeholderString = "None"
        isBezeled = true
        bezelStyle = .roundedBezel
        cell?.usesSingleLineMode = true
        cell?.isScrollable = true
        delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// Also when it was undone, or set in another way.
    func show(_ words: Int?) {
        let text = words?.formatted() ?? ""
        guard text != shown else { return }
        (shown, typed, stringValue) = (text, text, text)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // Once the click that brought it is over, or that would take the keyboard away again.
        DispatchQueue.main.async { [weak self] in
            guard let self, let window, currentEditor() == nil else { return }
            window.makeKey()
            window.makeFirstResponder(self)
        }
    }

    /// The panel closes, for whatever reason. What was typed counts.
    override func viewWillMove(toWindow new: NSWindow?) {
        if new == nil { commit() }
        super.viewWillMove(toWindow: new)
    }

    func controlTextDidChange(_ notification: Notification) { typed = stringValue }

    func controlTextDidEndEditing(_ notification: Notification) {
        commit()
        onEnd()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        guard command == #selector(NSResponder.cancelOperation(_:)) else { return false }
        commit()
        onLeave()
        return true
    }

    private func commit() {
        guard let shown, typed != shown else { return }
        let digits = typed.compactMap(\.wholeNumberValue).prefix(8)
        // Something was typed that is no number, so the target stays as it was.
        if digits.isEmpty, !typed.allSatisfy(\.isWhitespace) { return stringValue = shown }
        let words = digits.reduce(0) { $0 * 10 + $1 }
        let text = words > 0 ? words.formatted() : ""
        (self.shown, typed) = (text, text)
        onAim(words > 0 ? words : nil)
    }
}
