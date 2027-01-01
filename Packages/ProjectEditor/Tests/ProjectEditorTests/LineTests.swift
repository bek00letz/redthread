import AppKit
import ProjectModel
import Testing
import WordFiles
@testable import ProjectEditor

/// Return begins a new paragraph. ⇧Return begins a new line in the same one, and whoever types it means that.
@MainActor
@Suite("Return and ⇧Return")
struct LineTests {
    private func press(_ bench: Bench, _ modifiers: NSEvent.ModifierFlags, keypad: Bool = false) throws {
        let letter = keypad ? "\u{3}" : "\r"
        bench.page.keyDown(with: try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: bench.window.windowNumber, context: nil, characters: letter, charactersIgnoringModifiers: letter,
            isARepeat: false, keyCode: keypad ? 76 : 36
        )))
    }

    @Test("⇧Return makes a line, Return a paragraph", arguments: [false, true])
    func typed(keypad: Bool) throws {
        let bench = try Bench()
        bench.type("The door was shut.")
        try press(bench, keypad ? [.shift, .numericPad] : .shift, keypad: keypad)
        bench.type("She knocked twice.")
        bench.check()
        #expect(bench.current.blocks.map(\.plainText) == ["The door was shut.\u{2028}She knocked twice."])
        try press(bench, [])
        bench.type("Nobody came.")
        bench.check()
        #expect(bench.current.blocks.map(\.plainText) == ["The door was shut.\u{2028}She knocked twice.", "Nobody came."])
        // Over chosen words, it takes their place.
        bench.select(4, 4)
        try press(bench, .shift)
        bench.check()
        #expect(bench.current.blocks.first?.plainText == "The \u{2028} was shut.\u{2028}She knocked twice.")
    }

    @Test("A line is copied as a line, for this app and for others")
    func copied() throws {
        let bench = try Bench()
        bench.type("The door \\u8232 was shut.\u{2028}She knocked twice.")
        bench.page.insertNewline(nil)
        bench.type("Nobody came.")
        bench.page.selectAll(nil)
        for type in bench.editor.clipboard.written {
            bench.board.clearContents()
            #expect(bench.editor.write(type, to: bench.board))
            let text = try #require(bench.editor.clipboard.read(from: bench.board))
            #expect(text.fragment.lines.map(\.inlines.plainWords) == ["The door \\u8232 was shut.\u{2028}She knocked twice.", "Nobody came."], "\(type.rawValue)")
        }
        // Rich text has a word of its own for it, which every app knows. The letter U+2028 is not known everywhere.
        bench.board.clearContents()
        #expect(bench.editor.write(.rtf, to: bench.board))
        let rich = String(decoding: try #require(bench.board.data(forType: .rtf)), as: UTF8.self)
        #expect(rich.contains("was shut.") && rich.contains("\\line ") && rich.components(separatedBy: "\\u8232").count == 2)
    }
}
