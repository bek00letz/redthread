import AppKit
import ProjectSession
import Testing
@testable import ProjectEditor

/// Each way to turn from the page to the app is enough by itself, and the pointer and the wheel are none.
@Suite("Turning to the app") @MainActor
struct WritingWatchTests {
    private let window = NSWindow.forTest(NSSize(width: 400, height: 300)), page = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
    private let attention = WritingAttention(time: { 0 }, wait: { _, _ in })
    private let watch: WritingWatch

    init() {
        window.contentView?.addSubview(page)
        window.makeFirstResponder(page)
        watch = WritingWatch(window, attention)
    }

    private func turns(_ body: () -> Void) -> Bool {
        attention.turned()
        attention.wrote()
        body()
        return attention.state == .onApp
    }

    private func key(_ letters: String, _ flags: NSEvent.ModifierFlags = []) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber, context: nil,
            characters: letters, charactersIgnoringModifiers: letters, isARepeat: false, keyCode: 0
        ))
    }

    private func mouse(_ type: NSEvent.EventType, clicks: Int = 1) throws -> NSEvent {
        try #require(NSEvent.mouseEvent(
            with: type, location: NSPoint(x: 10, y: 10), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, clickCount: clicks, pressure: 1
        ))
    }

    @Test("A click, with any button")
    func clicks() throws {
        for type in [NSEvent.EventType.leftMouseDown, .rightMouseDown, .otherMouseDown] {
            let click = try mouse(type)
            var goesOn = false
            #expect(turns { goesOn = watch.hear(click) })
            #expect(goesOn, "It is still for what was clicked")
        }
    }

    @Test("Escape, but not while a letter is being composed, and no other key")
    func keys() throws {
        let escape = try key("\u{1B}"), letter = try key("a")
        #expect(turns { _ = watch.hear(escape) })
        #expect(!turns { _ = watch.hear(letter) })
        #expect(watch.hear(escape) && watch.hear(letter), "Whoever has the keyboard gets them")
        page.setMarkedText("´", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(!turns { _ = watch.hear(escape) })
    }

    @Test("A menu, a popover, a sheet, full screen, and leaving the window", arguments: [
        NSMenu.didBeginTrackingNotification, NSPopover.willShowNotification, NSWindow.willBeginSheetNotification,
        NSWindow.didResignKeyNotification, NSWindow.willEnterFullScreenNotification, NSWindow.willExitFullScreenNotification,
    ])
    func openings(_ name: Notification.Name) {
        #expect(turns { NotificationCenter.default.post(name: name, object: window) })
    }

    private final class App: NSObject {
        private(set) var isAsked = false
        @objc func showLibrary(_ sender: Any?) { isAsked = true }
        @objc func undo(_ sender: Any?) {}
    }

    @Test("A shortcut, unless it edits the words")
    func shortcuts() throws {
        let app = App(), menu = NSMenu()
        func press(_ action: Selector, _ target: AnyObject?) throws -> Bool {
            let item = NSMenuItem(title: "Item", action: action, keyEquivalent: "k")
            item.target = target
            menu.items = [item]
            menu.autoenablesItems = false
            let event = try key("k", .command)
            return turns { _ = menu.performKeyEquivalent(with: event) }
        }
        #expect(try press(#selector(App.showLibrary(_:)), app))
        #expect(app.isAsked)
        // Taken by the page, whoever has the item.
        #expect(try !press(#selector(NSText.selectAll(_:)), nil))
        #expect(try !press(#selector(App.undo(_:)), app))
    }

    @Test("Moving the pointer and scrolling aren't")
    func pointer() throws {
        let moved = try mouse(.mouseMoved)
        #expect(!turns { _ = watch.hear(moved) })
        // Nobody even asks for them.
        #expect(window.contentView?.superview?.trackingAreas.contains { $0.owner === watch } != true)
        #expect(!window.acceptsMouseMovedEvents)
    }

    @Test("A click on something faded only brings it back, with all that belongs to the press")
    func unseen() throws {
        let down = try mouse(.leftMouseDown), drag = try mouse(.leftMouseDragged), up = try mouse(.leftMouseUp)
        let second = try mouse(.leftMouseDown, clicks: 2)
        var isFaded = true
        watch.isUnseen = { _ in isFaded }
        attention.observe(watch) { if $0 == .turned { isFaded = false } }
        var goesOn = true
        #expect(turns { goesOn = watch.hear(down) })
        #expect(!goesOn && !watch.hear(drag) && !watch.hear(up))
        #expect(!watch.hear(second) && !watch.hear(up), "The second of two is as blind as the first")
        // Now they see what they click.
        #expect(watch.hear(down) && watch.hear(drag) && watch.hear(up))
        #expect(watch.hear(second) && watch.hear(up))
    }
}
