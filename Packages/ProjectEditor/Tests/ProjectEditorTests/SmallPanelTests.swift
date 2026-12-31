import AppKit
import Testing
@testable import ProjectEditor

/// Nothing here depends on how long a popover fades, or whether it does. Where that matters, the test says itself what AppKit
/// would say.
///
/// A popover needs a window on a screen, so this would flash in front of whoever works at the Mac. It runs on GitHub.
@MainActor
@Suite("Small panels", .serialized, .enabled(if: ProcessInfo.processInfo.environment["CI"] != nil, "It shows windows"))
final class SmallPanelTests {
    private final class Content: NSViewController, SmallPanelContent {
        var isGone = false
        override func loadView() { view = NSView(frame: NSRect(x: 0, y: 0, width: 80, height: 40)) }
        func panelIsGone() { isGone = true }
    }

    private let window = NSWindow(contentRect: NSRect(x: 60, y: 60, width: 200, height: 120), styleMask: .borderless, backing: .buffered, defer: false)
    private let clicks = Clicks()
    private let panel: SmallPanel
    private var closings = 0
    private let place = NSRect(x: 80, y: 40, width: 40, height: 20)

    init() {
        panel = SmallPanel(clicks)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.orderBack(nil)
        panel.onClose = { [unowned self] in closings += 1 }
    }

    isolated deinit { window.orderOut(nil) }

    private func open(_ content: Content = Content()) -> Bool {
        panel.open(content, .beside(place, of: window.contentView!, .maxY))
    }

    /// What every button does with its panel.
    private func press() {
        if panel.isOpen { panel.close() } else if !panel.wasClosedByThisClick { _ = open() }
    }

    @Test("A panel that fades out is closed, and pressing its button brings another one at once")
    func openingWhileItFades() throws {
        #expect(open() && panel.isOpen)
        let first = try #require(panel.popover)
        panel.close()
        #expect(!panel.isOpen && closings == 1)
        press()
        #expect(panel.isOpen && panel.popover !== first)
        press()
        #expect(!panel.isOpen && closings == 2)
    }

    @Test("What AppKit says late about the first changes nothing for the second")
    func lateEnd() throws {
        let one = Content(), two = Content()
        #expect(open(one))
        let first = try #require(panel.popover)
        let closes = Notification(name: NSPopover.willCloseNotification, object: first)
        // From here on only the test speaks for the first one.
        first.delegate = nil
        first.close()
        panel.popoverWillClose(closes)
        #expect(!panel.isOpen && closings == 1)
        #expect(open(two) && !one.isGone)
        panel.popoverWillClose(closes)
        panel.popoverDidClose(Notification(name: NSPopover.didCloseNotification, object: first))
        #expect(one.isGone && first.contentViewController == nil)
        #expect(panel.isOpen && !two.isGone && panel.popover?.contentViewController === two && closings == 1)
    }

    @Test("A panel that is gone at once, without fading, leaves the next one alone as well")
    func withoutFading() throws {
        let two = Content()
        #expect(open())
        try #require(panel.popover).animates = false
        panel.close()
        #expect(!panel.isOpen && closings == 1)
        #expect(open(two) && panel.isOpen)
        #expect(!two.isGone && panel.popover?.contentViewController === two && closings == 1)
    }

    @Test("The click that closes a panel doesn't open it again, and the next one does")
    func sameClick() throws {
        #expect(open())
        clicks.mouseWentDown(at: 1)
        // AppKit closes it before the button hears of the click.
        try #require(panel.popover).close()
        #expect(!panel.isOpen)
        press()
        #expect(!panel.isOpen)
        clicks.ended(1)
        clicks.mouseWentDown(at: 2)
        press()
        #expect(panel.isOpen)
    }

    @Test("A click elsewhere, a key and VoiceOver leave nothing behind that a later press would run into")
    func otherWays() throws {
        #expect(open())
        clicks.mouseWentDown(at: 1)
        try #require(panel.popover).close()
        clicks.ended(1)
        // Without a mouse, as VoiceOver does it.
        press()
        #expect(panel.isOpen)
        try #require(panel.popover).close()
        press()
        #expect(panel.isOpen)
        // A second click that begins before the first is over counts for itself.
        clicks.mouseWentDown(at: 3)
        try #require(panel.popover).close()
        clicks.mouseWentDown(at: 4)
        clicks.ended(3)
        press()
        #expect(panel.isOpen)
    }

    @Test("What a panel hangs from still gets every click, and nothing is left on it afterwards")
    func anchor() throws {
        let view = try #require(window.contentView)
        #expect(open())
        #expect(view.subviews.count == 1 && view.hitTest(NSPoint(x: place.midX, y: place.midY)) === view)
        let popover = try #require(panel.popover)
        panel.close()
        panel.popoverDidClose(Notification(name: NSPopover.didCloseNotification, object: popover))
        #expect(view.subviews.isEmpty)
    }

    @Test("Without a place for it there is no panel, and the next press tries again")
    func noPlace() {
        let nowhere = NSView(frame: place)
        #expect(!panel.open(Content(), .beside(nowhere.bounds, of: nowhere, .maxY)))
        #expect(!panel.isOpen && nowhere.subviews.isEmpty)
        press()
        #expect(panel.isOpen)
    }
}
