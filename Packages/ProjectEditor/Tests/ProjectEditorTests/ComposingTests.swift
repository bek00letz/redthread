import AppKit
import InventedText
import ProjectModel
import ProjectSession
import Testing
@testable import ProjectEditor

/// A letter that is still being composed, such as か or ´, is in the project like every other. When something else changes
/// the project, it is finished first, so the input method never goes on with words that are no longer there.
@Suite("Something changes while a letter is being composed", .serialized) @MainActor
struct ComposingTests {
    /// Everything but the view that is typed in.
    private enum Outside: CaseIterable {
        case undo, redo, before, elsewhere, removeScene, moveScene, replace, together, note, title

        @MainActor func happen(_ bench: Bench) throws {
            let session = bench.session, here = bench.editor.section
            func change(_ body: (inout Project, inout IdentityMaker) throws -> Void) throws {
                try session.change("Outside") { try body(&$0, &$1); return nil }
            }
            switch self {
            case .undo: if session.history.past.count > 1 { session.undo() }
            case .redo: session.redo()
            case .before: try change { try $0.type("X", replacing: 0..<0, in: here, ids: &$1) }
            case .elsewhere:
                guard let other = session.project.outline.all.first(where: { $0 != here }) else { return }
                try change { try $0.type("Y", replacing: 0..<0, in: other, ids: &$1) }
            case .removeScene:
                guard let scenes = session.project.sections[here]?.scenes, scenes.count > 1 else { return }
                try change { _ = try $0.deleteScene(scenes[0].id, ids: &$1) }
            case .moveScene:
                guard let scenes = session.project.sections[here]?.scenes, scenes.count > 1 else { return }
                try change { _ = try $0.moveScene(scenes[0].id, to: here, at: scenes.count - 1, ids: &$1) }
            case .replace:
                let text = session.project.sections[here]?.plainText as NSString? ?? "", found = text.range(of: "the")
                guard let range = Range(found) else { return }
                try change { try $0.type("THE", replacing: range, in: here, ids: &$1) }
            case .together:
                try session.together("Two at once") {
                    try Outside.before.happen(bench)
                    try Outside.elsewhere.happen(bench)
                }
            case .note:
                guard let scene = session.project.sections[here]?.scenes.last else { return }
                try change { project, _ in try project.setNote("Seen from the sea", of: .scene(scene.id)) }
            case .title: try change { project, _ in try project.updateSection(here) { $0.title = "Outside" } }
            }
        }
    }

    private func twoChapters() throws -> Project {
        var ids = IdentityMaker(InventedText.Dice(5)), project = Project(id: ids.make(), title: "The Salt Ferry")
        for _ in 0..<2 { _ = try project.addSection(role: .chapter, title: "", ids: &ids) }
        return project
    }

    private func held(_ view: NSTextView) -> String? {
        view.hasMarkedText() ? (view.string as NSString).substring(with: view.markedRange()) : nil
    }

    @Test("On the page, alone or beside another: nothing drifts, nothing is typed twice, nothing is lost", arguments: 0..<60 as Range<UInt64>)
    func page(_ seed: UInt64) throws {
        var dice = InventedText.Dice(900 + seed)
        let project = try InventedText.novel()
        let first = try #require(project.sections.values.first { $0.title == "The crossing" }).id
        let bench = try seed % 2 == 0 ? Bench(project, section: first)
            : Bench(project, section: first, size: NSSize(width: 1300, height: 700), beside: seed % 4 == 1 ? first : project.outline.all[0])
        var log: [String] = []
        for step in 0..<60 {
            func place() -> Int { bench.safe(Int.random(in: 0..<bench.editor.storage.length, using: &dice)) }
            let old = bench.session.project
            switch Int.random(in: 0..<12, using: &dice) {
            case 0...4:
                let letter = ["k", "か", "´", "かん", "ni", ""].randomElement(using: &dice)!
                let marked = Range(bench.page.hasMarkedText() ? bench.page.markedRange() : bench.page.selectedRange()) ?? 0..<0
                let expected = (bench.text as NSString).replacingCharacters(in: NSRange(marked), with: letter)
                bench.compose(letter); log.append("compose \(letter)")
                #expect(bench.text == expected, "seed \(seed), step \(step), \(log.suffix(5))")
                #expect(held(bench.page) ?? "" == letter, "seed \(seed), step \(step), \(log.suffix(5))")
            case 5: bench.type("漢"); log.append("commit")
            case 6: bench.page.unmarkText(); log.append("unmark")
            case 7: bench.select(place()); log.append("move")
            default:
                let outside = Outside.allCases.randomElement(using: &dice)!
                try outside.happen(bench); log.append("\(outside)")
                // Undo and Redo go where they say, and a change is made to the very words that were there.
                if bench.session.project != old { #expect(!bench.page.hasMarkedText(), "seed \(seed), step \(step), \(log.suffix(5))") }
            }
            bench.check("seed \(seed), step \(step), \(log.suffix(5))")
        }
        bench.page.unmarkText()
        bench.check("seed \(seed), end")
        while bench.session.history.past.count > 1, bench.session.undo() {}
        #expect(bench.session.project == project, "seed \(seed)")
    }

    @Test("Letters composed again after Undo stand there once", arguments: Outside.allCases)
    private func again(_ outside: Outside) throws {
        let bench = try Bench(twoChapters())
        bench.type("Salt. ")
        bench.editor.addSceneBreak()
        bench.type("the sea ")
        bench.compose("k")
        bench.compose("か")
        if outside == .redo { bench.session.undo() }
        try outside.happen(bench)
        #expect(!bench.page.hasMarkedText())
        bench.check("\(outside)")
        let old = bench.text, caret = bench.page.selectedRange().location
        bench.compose("n")
        bench.compose("ん")
        bench.type("ん")
        #expect(bench.text == (old as NSString).replacingCharacters(in: NSRange(location: caret, length: 0), with: "ん"))
        bench.check("\(outside)")
    }

    @Test("In a title every step is in the project at once, and finished when something else changes", arguments: Outside.allCases)
    private func title(_ outside: Outside) throws {
        let bench = try Bench(twoChapters())
        bench.type("the sea")
        bench.editor.addSceneBreak()
        bench.editor.focusTitle()
        let field = bench.editor.titleView, editor = try #require(field.currentEditor() as? NSTextView)
        let nowhere = NSRange(location: NSNotFound, length: 0)
        editor.insertText("Low ", replacementRange: nowhere)
        for letter in ["k", "か", "かn", "かん"] {
            editor.setMarkedText(letter, selectedRange: NSRange(location: letter.utf16.count, length: 0), replacementRange: nowhere)
            #expect(bench.current.title.string == "Low " + letter)
            #expect(held(editor) == letter)
        }
        if outside == .redo { bench.session.undo() }
        try outside.happen(bench)
        #expect(!editor.hasMarkedText())
        #expect(field.stringValue == bench.current.title.string)
        let title = switch outside {
        case .undo: ""
        case .title: "Outside"
        default: "Low かん"
        }
        #expect(bench.current.title.string == title)
        editor.insertText("!", replacementRange: nowhere)
        #expect(bench.current.title.string == title + "!")
        bench.check()
    }

    @Test("In a footnote and in the note about a scene it is the same", arguments: Outside.allCases, [false, true])
    private func notes(_ outside: Outside, _ isFootnote: Bool) throws {
        var sample = try InventedText.notesAndPictures(), ids = IdentityMaker(InventedText.Dice(6))
        let id = sample.project.outline.all[1]
        // The one that goes or moves is another one than that with the note.
        _ = try sample.project.splitScene(at: 0, in: id, ids: &ids)
        let bench = try Bench(sample.project, section: id, pictures: sample.pictures)
        let jotting = JottingEditor(bench.session, clipboard: bench.editor.clipboard)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 270, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let page: NSTextView, note: () -> String
        let owner = NoteOwner.scene(bench.current.scenes[1].id)
        if isFootnote {
            #expect(bench.editor.openNote(at: (bench.text as NSString).range(of: "\u{FFFC}").location))
            let editor = try #require(bench.editor.note)
            page = editor.page
            note = { bench.current.footnote(editor.note)?.note.content.map(\.plainText).joined(separator: "\n") ?? "" }
        } else {
            window.contentViewController = jotting
            jotting.show(owner, named: "")
            page = jotting.page
            note = { bench.session.project.note(of: owner)?.string ?? "" }
        }
        let nowhere = NSRange(location: NSNotFound, length: 0), old = note()
        for letter in ["k", "か", "ni"] {
            page.setMarkedText(letter, selectedRange: NSRange(location: letter.utf16.count, length: 0), replacementRange: nowhere)
            #expect(note() == old + letter && held(page) == letter)
        }
        if outside == .redo { bench.session.undo() }
        try outside.happen(bench)
        #expect(!page.hasMarkedText())
        let now = note()
        #expect(now == (outside == .undo ? old : outside == .note && !isFootnote ? "Seen from the sea" : old + "ni"))
        page.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0), replacementRange: nowhere)
        page.insertText("か", replacementRange: nowhere)
        #expect(note().count == now.count + 1 && note().filter { $0 == "か" }.count == 1)
        bench.check()
        if isFootnote { bench.editor.note?.close() }
    }
}
