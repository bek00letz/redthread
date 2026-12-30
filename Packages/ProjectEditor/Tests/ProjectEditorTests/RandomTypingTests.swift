import AppKit
import InventedText
import ProjectFile
import ProjectModel
import ProjectSession
import Testing
@testable import ProjectEditor

/// What is on screen equals what is saved, whatever the author does. Every action goes through the real text
/// view, the way AppKit calls it, and after each one the page is compared with the project.
@Suite("Random writing", .serialized) @MainActor
struct RandomTypingTests {
    static let words = [
        "a", " ", "salt", "é", "e\u{301}", "“", "—", "🦦", "👩🏽‍🚀", "ß", "ильза", "שלום", "汽船", "ﷺ", "\u{2028}", "\t", "one\ntwo",
        "\n", "x\r\ny", "🇷🇴", "\u{200D}", "ffi",
    ]
    static let compositions = [
        ["k", "か", "かn", "かん", "漢"], ["´", "é"], ["ni", "nih", "nihao", "你好"], ["ㅎ", "하", "한"], ["¨", ""], ["s", "す", ""],
    ]

    @Test("Hundreds of steps stay in agreement, survive saving, and undo to the start", arguments: 0..<30 as Range<UInt64>)
    func agree(_ seed: UInt64) throws {
        var dice = InventedText.Dice(4_000 + seed)
        let project = try InventedText.novel()
        let bench = try Bench(project, section: project.sections.values.first { $0.title == "The crossing" }?.id)
        let general = bench.board
        for step in 0..<220 {
            let action = act(on: bench, general, &dice)
            bench.check("seed \(seed), step \(step), \(action)")
        }
        bench.page.unmarkText()
        let final = bench.session.project

        // Through a real file.
        let folder = FileManager.default.temporaryDirectory.appending(path: "random-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var package = ProjectPackage(project: final)
        try package.save(to: folder.appending(path: "Random"))
        #expect(try ProjectPackage.open(folder.appending(path: "Random")).project == final, "seed \(seed)")

        // Every step back, and every step forward again.
        var undone = 0
        while bench.session.history.past.count > 1, bench.session.undo() {
            undone += 1
            bench.check("seed \(seed), undo \(undone)")
        }
        #expect(bench.session.project == project, "seed \(seed)")
        while bench.session.redo() {}
        bench.check("seed \(seed), redone")
        #expect(bench.session.project == final, "seed \(seed)")
    }

    private func act(on bench: Bench, _ board: NSPasteboard, _ dice: inout InventedText.Dice) -> String {
        let page = bench.page, length = bench.editor.storage.length
        func place() -> Int { bench.safe(Int.random(in: 0..<length, using: &dice)) }
        let choice = Int.random(in: 0..<24, using: &dice)
        switch choice {
        case 0...6:
            let word = Self.words.randomElement(using: &dice)!
            bench.type(word)
            return "type \(word.debugDescription)"
        case 7, 8:
            bench.select(place())
            return "move"
        case 9, 10:
            let first = place(), second = place()
            // Mostly short, now and then across scenes.
            let low = min(first, second), high = dice.next() % 4 == 0 ? max(first, second) : min(length - 1, bench.safe(low + 12))
            bench.select(low, max(0, high - low))
            return "select"
        case 11: page.insertNewline(nil); return "return"
        case 12: page.deleteBackward(nil); return "delete"
        case 13: page.deleteForward(nil); return "delete forward"
        case 14: page.deleteWordBackward(nil); return "delete word"
        case 15: page.deleteToBeginningOfLine(nil); return "delete to start of line"
        case 16: page.toggleItalic(nil); return "italic"
        case 17: page.toggleBold(nil); return "bold"
        case 18:
            guard page.selectedRange().length > 0 else { return "nothing to copy" }
            board.clearContents()
            _ = page.writeSelection(to: board, types: page.writablePasteboardTypes)
            return "copy"
        case 19:
            _ = page.readSelection(from: board)
            return "paste"
        case 20:
            let steps = Self.compositions.randomElement(using: &dice)!
            for step in steps {
                bench.compose(step)
                bench.check("composing \(step)")
            }
            if dice.next() % 2 == 0 { page.unmarkText() } else if page.hasMarkedText() { bench.type(steps.last!) }
            return "compose \(steps)"
        case 21: bench.editor.addSceneBreak(); return "scene"
        case 22:
            // The first step in the history is the sample itself.
            if bench.session.history.past.count > 1 { _ = bench.session.undo() }
            return "undo"
        default: _ = bench.session.redo(); return "redo"
        }
    }
}

extension Bench {
    /// The nearest position at or before this one that is not inside a character.
    func safe(_ position: Int) -> Int {
        let text = editor.storage.string as NSString
        guard position > 0, position < text.length else { return max(0, min(position, text.length - 1)) }
        return text.rangeOfComposedCharacterSequence(at: position).location
    }
}
