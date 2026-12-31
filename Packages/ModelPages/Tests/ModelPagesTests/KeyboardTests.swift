import AppKit
import OnlineModels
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
        let consent = Consent(Invented.book, to: Invented.sonnet, for: [.ties], Invented.waiting.ties!)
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
    }
}
