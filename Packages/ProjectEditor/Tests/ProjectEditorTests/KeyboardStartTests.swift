import AppKit
import OffScreen
import Testing
@testable import ProjectEditor

@MainActor @Suite("The field a page begins with", .serialized) struct KeyboardStartTests {
    private let window = OffScreenKeyWindow(NSSize(width: 200, height: 100)), field = NSTextField(string: "key"), other = NSTextField(string: "other")

    init() {
        window.contentView?.addSubview(other)
        window.contentView?.addSubview(field)
    }

    private var isInField: Bool { field.currentEditor() != nil }
    private func pass(_ time: Duration = .milliseconds(30)) async throws { try await Task.sleep(for: time) }

    @Test func whateverTakesItMeanwhileGivesItBack() async throws {
        let start = KeyboardStart(lasts: 60) { nil }
        start.give(field)
        try await pass()
        #expect(isInField)
        for thief in [other, nil] {
            window.makeFirstResponder(thief)
            #expect(!isInField)
            try await pass()
            #expect(isInField)
        }
        start.end()
        window.makeFirstResponder(other)
        try await pass()
        #expect(!isInField)
    }

    @Test func theAuthorMovesItAtOnce() async throws {
        var event: NSEvent?
        let start = KeyboardStart(lasts: 60) { event }
        func key() -> NSEvent? {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil, characters: "\t", charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48)
        }
        // The key that opened the page is no reason to leave it.
        event = key()
        try await pass()
        start.give(field)
        try await pass()
        window.makeFirstResponder(other)
        try await pass()
        #expect(isInField)
        event = key()
        window.makeFirstResponder(other)
        try await pass()
        #expect(!isInField)
    }

    @Test func theLatestOneHasIt() async throws {
        let first = KeyboardStart(lasts: 60) { nil }, second = KeyboardStart(lasts: 60) { nil }
        first.give(field)
        try await pass()
        second.give(other)
        try await pass()
        #expect(other.currentEditor() != nil)
        second.end()
        window.makeFirstResponder(nil)
        try await pass()
        #expect(!isInField, "The first one is over")
    }

    /// VoiceOver moves it without a key the app hears of.
    @Test func itEndsByItself() async throws {
        let start = KeyboardStart(lasts: 0.05) { nil }
        start.give(field)
        try await pass()
        #expect(isInField)
        try await pass(.milliseconds(200))
        window.makeFirstResponder(other)
        try await pass()
        #expect(!isInField)
    }

    @Test func whatIsToBeReplacedIsSelected() async throws {
        let start = KeyboardStart(lasts: 60) { nil }
        start.give(field, selectsAll: true)
        try await pass()
        #expect(field.currentEditor()?.selectedRange == NSRange(location: 0, length: 3))
        start.end()
    }
}
