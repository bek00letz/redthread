import AppKit
import SwiftUI

/// Sees to it that a field has the keyboard when its page comes in. Every page, panel and sheet that begins with typing uses it.
///
/// Asking once isn't enough. While a page changes, AppKit and SwiftUI hand the keyboard to the first thing in the order that takes
/// it. With "Keyboard navigation" on in System Settings that is a link or a button, and without it a field, so the fault only shows
/// on some Macs: what is typed or pasted goes nowhere. So for the first moment only the author moves it away from the field.
@MainActor
public final class KeyboardStart {
    /// There is one keyboard. Two fields that both asked would take it from each other.
    private static weak var latest: KeyboardStart?
    private weak var field: NSTextField?
    private var following: NSKeyValueObservation?
    private var began: TimeInterval = 0
    /// Counts the times it began, so that a late call of an earlier one does nothing.
    private var turn = 0
    /// VoiceOver moves the keyboard without a key or a click. So it ends by itself as soon as the page has surely come in.
    private let lasts: TimeInterval
    private let event: () -> NSEvent?

    public convenience init() { self.init(lasts: 1) { NSApplication.shared.currentEvent } }

    init(lasts: TimeInterval, event: @escaping () -> NSEvent?) { (self.lasts, self.event) = (lasts, event) }

    /// - Parameter selectsAll: what stands there is to be replaced, such as a key that doesn't work.
    public func give(_ field: NSTextField, selectsAll: Bool = false) {
        Self.latest?.end()
        end()
        Self.latest = self
        self.field = field
        began = ProcessInfo.processInfo.systemUptime
        let turn = turn
        // Once the click that brought it is over, or that would take the keyboard away again.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.turn == turn, let field = self.field, let window = field.window else { return }
            take()
            if selectsAll { field.currentEditor()?.selectAll(nil) }
            following = window.observe(\.firstResponder) { [weak self] _, _ in MainActor.assumeIsolated { self?.moved() } }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + lasts) { [weak self] in if self?.turn == turn { self?.end() } }
    }

    public func end() {
        turn += 1
        following = nil
        field = nil
    }

    private func take() {
        guard let field, let window = field.window, field.currentEditor() == nil else { return }
        if !window.isKeyWindow { window.makeKey() }
        window.makeFirstResponder(field)
    }

    private func moved() {
        guard let field, field.currentEditor() == nil else { return }
        if let event = event(), event.timestamp > began, [.keyDown, .leftMouseDown, .leftMouseUp, .rightMouseDown].contains(event.type) { return end() }
        // Whoever took it is still busy with it.
        DispatchQueue.main.async { [weak self, turn] in if self?.turn == turn { self?.take() } }
    }
}

/// A field on a page made with SwiftUI. It is AppKit's own, because SwiftUI's `FocusState` can only ask for the keyboard, and
/// loses it while a page changes.
public struct TypingField: NSViewRepresentable {
    let name: String, prompt: String
    @Binding var text: String
    let isSecret: Bool
    /// The page begins with this field. Each time the number changes it has the keyboard again, with its text selected.
    let start: Int?
    let size: CGFloat
    let onReturn: () -> Void
    let onEscape: () -> Void

    public init(
        _ name: String, text: Binding<String>, prompt: String, isSecret: Bool = false, start: Int? = nil, size: CGFloat = NSFont.systemFontSize,
        onReturn: @escaping () -> Void, onEscape: @escaping () -> Void
    ) {
        (self.name, self.prompt, _text, self.isSecret, self.start) = (name, prompt, text, isSecret, start)
        (self.size, self.onReturn, self.onEscape) = (size, onReturn, onEscape)
    }

    public func makeCoordinator() -> Typing { Typing(self) }

    public func makeNSView(context: Context) -> NSTextField {
        let field: NSTextField = isSecret ? NSSecureTextField() : NSTextField()
        field.isBezeled = true
        field.bezelStyle = .roundedBezel
        field.cell?.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.delegate = context.coordinator
        field.setAccessibilityLabel(name)
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    public func updateNSView(_ field: NSTextField, context: Context) {
        let typing = context.coordinator
        typing.field = self
        if field.stringValue != text { field.stringValue = text }
        field.placeholderString = prompt
        let font = NSFont.systemFont(ofSize: size)
        if field.font != font {
            field.font = font
            field.controlSize = size > 20 ? .extraLarge : size > 16 ? .large : .regular
            field.invalidateIntrinsicContentSize()
        }
        guard typing.started != start else { return }
        let isAgain = typing.started != nil
        typing.started = start
        if start != nil { typing.keyboard.give(field, selectsAll: isAgain) }
    }

    public static func dismantleNSView(_ field: NSTextField, coordinator: Typing) { coordinator.keyboard.end() }

    @MainActor
    public final class Typing: NSObject, NSTextFieldDelegate {
        fileprivate var field: TypingField
        fileprivate var started: Int?
        fileprivate let keyboard = KeyboardStart()

        fileprivate init(_ field: TypingField) { self.field = field }

        public func controlTextDidChange(_ notification: Notification) {
            if let shown = notification.object as? NSTextField { field.text = shown.stringValue }
        }

        public func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            switch command {
            case #selector(NSResponder.insertNewline(_:)): field.onReturn()
            case #selector(NSResponder.cancelOperation(_:)): field.onEscape()
            default: return false
            }
            return true
        }
    }
}
