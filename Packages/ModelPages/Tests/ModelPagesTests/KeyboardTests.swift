import AppKit
import OffScreen
import OnlineModels
import ProjectEditor
import SwiftUI
import Testing
@testable import ModelPages

/// Return and Escape on every page, and where the keyboard is when one opens. The way from button to button with Tab needs a
/// window on the screen: `ModelTests.testWithTheKeyboardAlone` goes it.
@MainActor @Suite(.serialized) struct KeyboardTests {
    private let bench = Bench()

    /// - Returns: whether something on the page took it.
    @discardableResult private func press(_ key: String, _ code: UInt16, in page: Shown) throws -> Bool {
        page.settle()
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: page.window.windowNumber,
            context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code
        ))
        return page.window.performKeyEquivalent(with: event)
    }
    private func pressReturn(in page: Shown) throws -> Bool { try press("\r", 36, in: page) }
    private func pressEscape(in page: Shown) throws -> Bool { try press("\u{1b}", 53, in: page) }

    @Test func aModelIsAddedWithReturnAlone() async throws {
        var isDone = false
        let adding = Adding(bench.models) { isDone = true }
        bench.helper.answer(models: ["lamp"])
        adding.choose(Invented.anthropic)
        let page = Shown(AddModelPage(adding))
        try await wait { page.window.firstResponder is NSText }
        #expect(!page.says("Add"), "It says what it does next")
        try #expect(!pressReturn(in: page) || bench.helper.told.isEmpty, "There is no key yet")
        adding.key = Invented.secret
        try await wait { try! pressReturn(in: page); return !bench.helper.told.isEmpty }
        try await wait { adding.canAdd }
        try await wait { try! pressReturn(in: page); return isDone }
        #expect(bench.models.choices.added.map(\.name) == ["lamp"])
        #expect(bench.helper.told == ["models", "tryOut"])
    }

    @Test func escapeLeavesAPageAndAddsNothing() async throws {
        for service in [nil, Invented.anthropic] {
            var isDone = false
            let adding = Adding(bench.models) { isDone = true }
            if let service { adding.choose(service) }
            let page = Shown(AddModelPage(adding))
            try await wait { try! pressEscape(in: page); return isDone }
        }
        #expect(!bench.models.hasAdded && bench.helper.told.isEmpty)
    }

    /// Nobody sends a book by hurrying through a sheet. Escape is "Not now".
    @Test func returnIsNoYes() async throws {
        let consent = Consent(Invented.book, to: Invented.sonnet, for: [.ties], Invented.waiting[.ties]!)
        var isCancelled = false
        let page = Shown(ConsentPage(consent, Invented.waiting, bench.models, example: { nil }, onDone: { _ in Issue.record("Nobody said yes") }, onCancel: { isCancelled = true }))
        for _ in 0..<5 {
            try #expect(!pressReturn(in: page))
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(bench.helper.told.isEmpty && !isCancelled)
        try await wait { try! pressEscape(in: page); return isCancelled }
        #expect(bench.helper.told.isEmpty)
    }

    @Test func theListOfWhatWasSentGoesWithReturn() async throws {
        var isDone = false
        let entry = SentBooks.Entry(book: Invented.book, service: "Anthropic", address: Invented.anthropic.address, isAllowed: true, lines: [])
        let page = Shown(SentPage(entry: entry) { isDone = true })
        try await wait { try! pressReturn(in: page); return isDone }
        isDone = false
        try await wait { try! pressEscape(in: page); return isDone }
    }

    // MARK: Who has the keyboard when a page comes in

    /// A page as the app shows it, in a window that says it has the keyboard.
    private func window(_ page: some View, buttonsTakeKeyboard: Bool) async throws -> NSWindow {
        let window = OffScreenKeyWindow(NSSize(width: 500, height: 400)), controller = NSHostingController(rootView: page)
        controller.sizingOptions = .preferredContentSize
        window.contentViewController = controller
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
        // SwiftUI doesn't say anywhere that it asks for "Keyboard navigation", and the setting belongs to whoever uses this Mac. But
        // each of its buttons has a view that says whether it takes the keyboard, and that follows from it.
        try await wait { !buttons(in: window).isEmpty }
        let kind = try #require(buttons(in: window).first.map { type(of: $0) }, "SwiftUI has another way now")
        let answer: @convention(block) (AnyObject) -> Bool = { _ in buttonsTakeKeyboard }
        class_replaceMethod(kind, #selector(getter: NSResponder.acceptsFirstResponder), imp_implementationWithBlock(answer), "B@:")
        window.recalculateKeyViewLoop()
        return window
    }

    private func buttons(in window: NSWindow) -> [NSView] {
        func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
        return window.contentView.map(all)?.filter { "\(type(of: $0))".contains("KeyViewProxy") } ?? []
    }

    private func field(with name: String, in window: NSWindow) -> NSTextField? {
        ((window.firstResponder as? NSTextView)?.delegate as? NSTextField).flatMap { $0.accessibilityLabel() == name ? $0 : nil }
    }

    @Test(arguments: [false, true]) func whatIsPastedGoesIntoTheField(_ buttonsTakeKeyboard: Bool) async throws {
        let adding = Adding(bench.models) {}, window = try await window(AddModelPage(adding), buttonsTakeKeyboard: buttonsTakeKeyboard)
        window.selectNextKeyView(nil)
        #expect(buttons(in: window).contains { $0 === window.firstResponder } == buttonsTakeKeyboard)
        for service in [Invented.anthropic, nil, Invented.anthropic] {
            adding.choose(service)
            let name = service == nil ? "Name" : "Key"
            try await wait { field(with: name, in: window) != nil }
            // Something else takes it, as a link did.
            window.makeFirstResponder(nil)
            #expect(field(with: name, in: window) == nil)
            try await wait { field(with: name, in: window) != nil }
            adding.back()
            try await wait { field(with: name, in: window) == nil }
        }
    }

    @Test(arguments: [false, true]) func aKeyThatDoesntWorkIsReadyToBeReplaced(_ buttonsTakeKeyboard: Bool) async throws {
        var isDone = false
        let adding = Adding(bench.models) { isDone = true }, window = try await window(AddModelPage(adding), buttonsTakeKeyboard: buttonsTakeKeyboard)
        bench.helper.refuse(401, "authentication_error")
        adding.choose(Invented.anthropic)
        try await wait { field(with: "Key", in: window) != nil }
        window.firstResponder?.insertText("invented-one")
        #expect(adding.key == "invented-one")
        window.firstResponder?.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        try await wait { adding.check == .problem(.wrongKey) }
        try await wait { (window.firstResponder as? NSTextView)?.selectedRange() == NSRange(location: 0, length: 12) }
        bench.helper.answer(models: ["lamp"])
        window.firstResponder?.insertText("invented-two")
        #expect(adding.key == "invented-two")
        window.firstResponder?.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        try await wait { adding.canAdd }
        #expect(field(with: "Key", in: window) != nil, "Return adds it")
        window.firstResponder?.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        try await wait { isDone }
    }

    @Test func everyPageBeginsInItsOwnField() async throws {
        let adding = Adding(bench.models) {}, window = try await window(AddModelPage(adding), buttonsTakeKeyboard: true)
        // At the wrong service. The button that says so goes away under the keyboard.
        adding.choose(Invented.openAI)
        try await wait { field(with: "Key", in: window) != nil }
        window.firstResponder?.insertText("sk-ant-invented")
        window.makeFirstResponder(nil)
        adding.chooseOwner()
        try await wait { field(with: "Key", in: window)?.stringValue == "sk-ant-invented" }
        // Something went wrong, and then another service begins with its name all the same.
        bench.helper.refuse(401, "authentication_error")
        adding.go()
        try await wait { adding.check == .problem(.wrongKey) }
        adding.back()
        adding.choose(nil)
        try await wait { field(with: "Name", in: window) != nil }
        for _ in 0..<20 {
            try await Task.sleep(for: .milliseconds(10))
            #expect(field(with: "Name", in: window) != nil)
        }
    }

    // MARK: The order of the keys

    /// What a page of SwiftUI brings later is in the order by itself.
    @Test func tabGoesOnFromTheKey() async throws {
        let adding = Adding(bench.models) {}, window = try await window(AddModelPage(adding), buttonsTakeKeyboard: true)
        adding.choose(Invented.anthropic)
        try await wait { field(with: "Key", in: window) != nil }
        try await Task.sleep(for: .milliseconds(1_100))
        var seen: Set<ObjectIdentifier> = []
        for _ in 0..<8 {
            // In a field it is the field that hears Tab.
            if let typing = window.firstResponder as? NSTextView { typing.doCommand(by: #selector(NSResponder.insertTab(_:))) } else { window.selectNextKeyView(nil) }
            if let view = window.firstResponder as? NSView, buttons(in: window).contains(view) { seen.insert(ObjectIdentifier(view)) }
        }
        // The link, Back and Cancel. Check can't be pressed yet.
        #expect(seen.count == 3)
    }

    /// The panel beside the page. The line about models came later than its window, and with the keyboard alone nobody got there.
    @Test func whatComesLaterIsInTheOrder() async throws {
        // In a sheet or a page of this package SwiftUI's buttons say that they take the keyboard.
        _ = try await window(AddModelPage(Adding(bench.models) {}), buttonsTakeKeyboard: true)
        let window = KeyOrderWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: .titled, backing: .buffered, defer: true)
        #expect(KeyOrderWindow(contentViewController: NSViewController()).autorecalculatesKeyViewLoop)
        window.isReleasedWhenClosed = false
        let page = NSTextView(frame: NSRect(x: 0, y: 0, width: 480, height: 600)), panel = NSView(frame: NSRect(x: 500, y: 0, width: 300, height: 600))
        let list = NSTableView(), scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 300, height: 400)), strip = ModelStripView()
        list.addTableColumn(NSTableColumn(identifier: .init("Row")))
        scroll.documentView = list
        panel.addSubview(scroll)
        window.contentView?.addSubview(page)
        window.contentView?.addSubview(panel)
        window.recalculateKeyViewLoop()
        window.makeFirstResponder(list)
        window.selectNextKeyView(nil)
        #expect(window.firstResponder === page)

        panel.addSubview(strip, positioned: .below, relativeTo: scroll)
        NSLayoutConstraint.activate([
            strip.leadingAnchor.constraint(equalTo: panel.leadingAnchor), strip.widthAnchor.constraint(equalToConstant: 300), strip.bottomAnchor.constraint(equalTo: scroll.topAnchor),
        ])
        strip.show(ModelStrip.Content(bench.models, Invented.book, Invented.waiting), Invented.book, bench.models, scale: 1) { _ in }
        window.layoutIfNeeded()
        func way(_ step: () -> Void) -> [NSView] {
            window.makeFirstResponder(list)
            return (0..<4).compactMap { _ in
                step()
                return window.firstResponder as? NSView
            }
        }
        // "Change" and "Read 41 chapters".
        try await wait {
            window.layoutIfNeeded()
            return way { window.selectPreviousKeyView(nil) }.filter { $0.isDescendant(of: strip) }.count == 2
        }
        let back = way { window.selectPreviousKeyView(nil) }, forward = way { window.selectNextKeyView(nil) }
        #expect(back.last === list && back[2] === page && back[0].isDescendant(of: strip) && back[1].isDescendant(of: strip))
        #expect(forward.last === list && Array(forward.dropLast().reversed()) == Array(back.dropLast()))
    }
}
