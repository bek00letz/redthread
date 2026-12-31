import AppKit
import OffScreen
import Testing

/// GitHub runs these a second time as if it were somebody's own Mac (app.yml).
@Suite("Off screen", .serialized) @MainActor
struct OffScreenTests {
    @Test("Copying and pasting never reach the real clipboard, also when AppKit does it")
    func clipboard() {
        let before = OffScreenRealClipboardChanges()
        let one = NSTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 100)), two = NSTextView(frame: one.frame)
        one.string = "Low water"
        one.selectAll(nil)
        one.copy(nil)
        #expect(NSPasteboard.ofTests.string(forType: .string) == "Low water")
        #expect(NSPasteboard(name: .general).name == NSPasteboard.ofTests.name)
        two.paste(nil)
        #expect(two.string == "Low water")
        for name in [NSPasteboard.Name.general, .find, .font, .ruler, .drag] { #expect(NSPasteboard(name: name).name != name) }
        #expect(OffScreenRealClipboardChanges() == before)
    }

    @Test("On a person's Mac no window appears, whichever way it is asked for", .enabled(if: !OffScreenHasScreen(), "This Mac is nobody's"))
    func windows() async throws {
        let ways: [(String, @MainActor (NSWindow) -> Void)] = [
            ("to the front", { $0.orderFront(nil) }),
            ("to the front regardless", { $0.orderFrontRegardless() }),
            ("to the back", { $0.orderBack(nil) }),
            ("above the others", { $0.order(.above, relativeTo: 0) }),
            ("with the keyboard", { $0.makeKeyAndOrderFront(nil) }),
            ("out of the Dock", { $0.deminiaturize(nil) }),
            ("as a modal one", { NSApplication.shared.runModal(for: $0) }),
        ]
        for (name, ask) in ways {
            let window = NSWindow.forTest(NSSize(width: 200, height: 120))
            ask(window)
            #expect(!window.isVisible && !window.isKeyWindow, "\(name)")
            #expect(onScreen() == 0, "\(name)")
        }

        let window = NSWindow.forTest(NSSize(width: 200, height: 120)), sheet = NSWindow.forTest(NSSize(width: 100, height: 60))
        #expect(await window.beginSheet(sheet) == .cancel)
        let popover = NSPopover(), content = NSViewController()
        content.view = NSView(frame: NSRect(x: 0, y: 0, width: 80, height: 40))
        popover.contentViewController = content
        popover.show(relativeTo: NSRect(x: 80, y: 40, width: 40, height: 20), of: try #require(window.contentView), preferredEdge: .maxY)
        NSApplication.shared.activate()
        #expect(!NSApplication.shared.setActivationPolicy(.regular))
        #expect(onScreen() == 0)
        popover.close()
    }

    /// What macOS itself says, not AppKit: how many windows of this process are on a screen.
    private func onScreen() -> Int {
        let all = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
        return all.count { $0[kCGWindowOwnerPID as String] as? Int32 == getpid() }
    }
}
