import AppKit

/// A window where Tab and Shift-Tab go through everything that can be seen, in the order in which it stands there.
///
/// AppKit works that order out once, when a window made in code comes up. What comes later is in none of it, such as the line about
/// models above the people, a card, or a question: with the keyboard alone nobody got there. This one works it out again whenever
/// something came or went. Every window of the app that stays open is one.
open class KeyOrderWindow: NSWindow {
    public override init(contentRect: NSRect, styleMask: NSWindow.StyleMask, backing: NSWindow.BackingStoreType, defer flag: Bool) {
        super.init(contentRect: contentRect, styleMask: styleMask, backing: backing, defer: flag)
        autorecalculatesKeyViewLoop = true
    }
}
