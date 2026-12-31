import AppKit

/// What VoiceOver hears of a label or a picture. AppKit asks its cell and not the view, so the same calls on the view hide
/// nothing, and make a label that is meant to be heard into something without a kind.
extension NSControl {
    public var isSpoken: Bool {
        get { cell?.isAccessibilityElement() ?? false }
        set { cell?.setAccessibilityElement(newValue) }
    }

    public func speakAsHeading() { cell?.setAccessibilityRole(.init(rawValue: "AXHeading")) }
}
