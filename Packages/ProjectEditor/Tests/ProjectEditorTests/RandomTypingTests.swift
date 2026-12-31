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
        // The last steps may have been undone, and redoing everything below would go past them.
        while bench.session.redo() {}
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

    @Test("The same with two pages, in two chapters or in one, going from one to the other", arguments: besideSeeds)
    func agreeBeside(_ seed: UInt64) throws {
        let project = try InventedText.novel()
        // In the order of the book. That of a dictionary is another one each time the tests start, and then a seed says nothing.
        let chapters = project.outline.all.filter { project.sections[$0]?.header.role == .chapter }
        let first = try #require(chapters.first { project.sections[$0]?.title == "The crossing" }), others = chapters.filter { $0 != first }
        // Half of them with the same chapter twice.
        let second = seed % 2 == 0 ? first : others[Int(seed / 2) % others.count]
        try agreeBeside("seed \(seed)", 9_000 + seed, project, first, second)
    }

    /// `RANDOM_SEEDS=100..<400` tries others. 538 typed an accented letter in bold right before the same letter.
    nonisolated static let besideSeeds: [UInt64] = {
        let asked = (ProcessInfo.processInfo.environment["RANDOM_SEEDS"] ?? "").components(separatedBy: "..<").compactMap(UInt64.init)
        return asked.count == 2 && asked[0] < asked[1] ? Array(asked[0]..<asked[1]) : Array(0..<16) + [538]
    }()

    private func agreeBeside(_ name: String, _ start: UInt64, _ project: Project, _ first: SectionID, _ second: SectionID) throws {
        var dice = InventedText.Dice(start)
        let bench = try Bench(project, section: first, size: NSSize(width: 1300, height: 700), beside: second)
        for step in 0..<220 {
            if dice.next() % 6 == 0, let other = bench.pages.other { bench.window.makeFirstResponder(other.page) }
            bench.pages.keyboardMoved(to: bench.window.firstResponder as? NSView)
            let action = act(on: bench, bench.board, &dice)
            bench.check("\(name), step \(step), \(action)")
        }
        bench.page.unmarkText()
        while bench.session.redo() {}
        let final = bench.session.project
        // One history for both pages.
        while bench.session.history.past.count > 1, bench.session.undo() {}
        bench.check("\(name), undone")
        #expect(bench.session.project == project, "\(name)")
        while bench.session.redo() {}
        bench.check("\(name), redone")
        #expect(bench.session.project == final, "\(name)")
    }

    @Test("A scene goes that begins right behind the selection of the other page (found by seed 11)")
    func sceneBehindTheOtherSelection() throws {
        let project = try InventedText.novel(), all = project.outline.all
        let first = try #require(all.first { project.sections[$0]?.title == "The crossing" })
        let second = try #require(all.first { project.sections[$0]?.title == "A letter under the chair" })
        try agreeBeside("found by seed 11", 9_011, project, first, second)
    }

    private func act(on bench: Bench, _ board: NSPasteboard, _ dice: inout InventedText.Dice) -> String {
        let page = bench.page, length = bench.editor.storage.length
        func place() -> Int { bench.safe(Int.random(in: 0..<length, using: &dice)) }
        let choice = Int.random(in: 0..<30, using: &dice)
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
        case 23:
            let element = ProjectForm.named(bench.session.project.form).elements.randomElement(using: &dice)!
            bench.editor.setElement(element)
            return "make it \(element.title)"
        case 24:
            let language = (["fr", "ja", "en"] as [LanguageTag]).randomElement(using: &dice)!
            bench.editor.setLanguage(language)
            return "language \(language.name.string)"
        case 25:
            // Mostly on a line of its own, where it is a scene break.
            if dice.next() % 4 != 0 { page.insertNewline(nil) }
            bench.type("***")
            page.insertNewline(nil)
            return "asterisks"
        case 26, 27: return move(on: bench, &dice)
        case 28: return remove(on: bench, &dice)
        case 22:
            // The first step in the history is the sample itself.
            if bench.session.history.past.count > 1 { _ = bench.session.undo() }
            return "undo"
        default: _ = bench.session.redo(); return "redo"
        }
    }

    private func row(on bench: Bench, _ dice: inout InventedText.Dice) -> (ContentsItem, Contents)? {
        let contents = Contents(bench.session.project)
        func rows(_ items: [ContentsItem]) -> [ContentsItem] { items.flatMap { [$0] + rows($0.children) } }
        return rows(contents.zones).filter { $0.id.section != nil }.randomElement(using: &dice).map { ($0, contents) }
    }

    /// Drags any row to any place it may go.
    private func move(on bench: Bench, _ dice: inout InventedText.Dice) -> String {
        guard let (item, contents) = row(on: bench, &dice), let moves = Moves(item.id, in: bench.session.project, contents),
              let slot = moves.slots.randomElement(using: &dice)
        else { return "nothing to move" }
        #expect(throws: Never.self) { try bench.session.move(moves, to: slot, at: bench.editor.selection) }
        return "move \(item.name) to \(slot)"
    }

    /// Deletes any row, or gives it another title.
    private func remove(on bench: Bench, _ dice: inout InventedText.Dice) -> String {
        guard let (item, _) = row(on: bench, &dice) else { return "nothing to delete" }
        // The last section stays, because without one there is no page.
        if dice.next() % 2 == 0 || bench.session.project.sections.count < 2 {
            #expect(throws: Never.self) { try bench.session.rename(item, to: "Name \(dice.next() % 9)", at: bench.editor.selection) }
            return "rename \(item.name)"
        }
        #expect(throws: Never.self) { try bench.session.delete(item, at: bench.editor.selection) }
        return "delete \(item.name)"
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
