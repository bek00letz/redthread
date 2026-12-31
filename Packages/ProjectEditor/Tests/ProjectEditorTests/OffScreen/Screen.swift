import AppKit
import OffScreen
import Testing

// Tests run while somebody works at the Mac. The package's `OffScreen` target keeps every window off a person's screen and
// gives the tests a clipboard of their own. This is how a test speaks to it, and the only place where one makes a window:
// Tools/PackageChecks/off_screen.py fails for any other.

extension Trait where Self == ConditionTrait {
    /// For a test that can't do without a window on a screen. It runs on GitHub, and is skipped on anybody's own Mac.
    static var needsScreen: Self { .enabled(if: OffScreenHasScreen(), "It needs a window on a screen, so it runs on GitHub") }
}

extension NSWindow {
    /// A window that is laid out and drawn like any other, and is on no screen.
    static func forTest(_ size: NSSize, _ style: NSWindow.StyleMask = .titled) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: style, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        return window
    }

    /// Only in a test or a suite with `.needsScreen`.
    func bringOntoScreen(_ place: SourceLocation = #_sourceLocation) {
        guard OffScreenHasScreen() else {
            Issue.record("A test that shows a window has to say .needsScreen.", sourceLocation: place)
            return
        }
        orderFrontRegardless()
    }
}

extension NSPopover {
    /// One that is never shown, for a test that says itself what AppKit would say. Its content is in a window above this one.
    static func forTest(above window: NSWindow) -> NSPopover {
        let popover = NSPopover(), content = NSViewController(), above = NSWindow.forTest(NSSize(width: 80, height: 40), .borderless)
        content.view = NSView()
        popover.contentViewController = content
        above.contentView?.addSubview(content.view)
        window.addChildWindow(above, ordered: .above)
        return popover
    }
}

extension NSPasteboard {
    /// What `NSPasteboard.general` is while tests run: never the author's.
    static var ofTests: NSPasteboard { .general }
}
