import AppKit
@testable import PrintedPages
import ProjectModel
import ProjectSession
import Testing
@testable import ProjectEditor
@testable import ReadingPages

/// Scripts read as pages, and a page of script in a novel. Without a window.
@MainActor
struct ScriptReadingTests {
    /// Speeches long enough that some of them go on over the page, in two parts of the book.
    private func reader(_ form: FormID, size: CGSize = CGSize(width: 960, height: 728)) throws -> Reader {
        try Reader(size: size) { project, ids in
            (project.title, project.author, project.form) = ("The salt road", "A. Writer", form)
            let own = ProjectForm.named(form), isScript = own.isScript
            for part in 0..<2 {
                let id = try project.addSection(role: isScript ? own.bodyRoles[0] : .chapter, title: isScript ? "" : "Crossing", ids: &ids)
                var scenes: [ProjectScene] = []
                for scene in 0..<4 {
                    var lines: [(BlockKind, String)] = isScript ? [] : [(.paragraph, Invented.sentences.joined(separator: " "))]
                    lines += [(.sceneHeading, "int. harbour \(part) \(scene) - night"), (isScript ? own.telling : .action, Invented.sentences[scene])]
                    for speech in 0..<8 {
                        lines.append((.cue, speech.isMultiple(of: 2) ? "Ansgar" : "Ilse"))
                        if speech == 3 { lines.append((.parenthetical, "to the lamp")) }
                        lines.append((.dialogue, (0..<(2 + speech)).map { Invented.sentences[(speech + $0) % Invented.sentences.count] }.joined(separator: " ")))
                    }
                    if !isScript { lines.append((.paragraph, Invented.sentences[scene])) }
                    scenes.append(ProjectScene(id: ids.make(), blocks: lines.map { TextBlock(id: ids.make(), kind: $0.0, text: ExactString($0.1)) }))
                }
                try project.setSection(ProjectSection(header: project.sections[id]!.header, scenes: scenes))
            }
        }
    }

    @Test(arguments: [FormID.screenplay, .stagePlay, .novel]) func everyWordLeadsToItself(_ form: FormID) async throws {
        let reader = try reader(form)
        await reader.come()
        let book = try #require(reader.page.open.book), ink = try #require(reader.page.ink), margins = book.design.margins
        #expect(book.design.keepsSpeeches == (form == .screenplay || form == .stagePlay), "The pages of its form, without asking")
        var wrong: [String] = [], goesOn = 0
        for (index, page) in book.pages.enumerated() where page.section != nil {
            let left = page.isRight ? margins.inner : margins.outer
            for (number, line) in page.lines.enumerated() where !line.range.isEmpty {
                let text = book.texts[line.text], words = text.words(line.range), place = await ink.word(at: CGPoint(x: left + line.x + 4, y: line.y - 3), on: index)
                if let block = text.block, let own = text.source(of: line.range) {
                    if place?.block != block || place?.range.overlaps(own) != true { wrong.append("\(index), \(words): \(String(describing: place))") }
                } else if words == "(MORE)" || words.hasSuffix("(CONT’D)") || words.hasSuffix("(CONT'D)") {
                    // What the app put there leads to the speech it belongs to, and not to the title.
                    goesOn += 1
                    let beside = page.lines[words == "(MORE)" ? number - 1 : number + 1]
                    if place?.block == nil || place?.block != book.texts[beside.text].block { wrong.append("\(index), \(words): \(String(describing: place))") }
                }
            }
            // "Write here" goes to words on this page.
            if let first = book.place(on: index), let block = first.block, !page.lines.contains(where: { book.texts[$0.text].block == block }) { wrong.append("\(index): \(first)") }
            if page.lines.contains(where: { book.texts[$0.text].block != nil }), page.kind == .running, book.place(on: index)?.block == nil { wrong.append("\(index): it writes in the title") }
        }
        #expect(wrong == [])
        #expect((goesOn > 0) == (form == .screenplay || form == .stagePlay), "\(goesOn) lines say that a speech goes on")
    }

    @Test(arguments: [FormID.screenplay, .stagePlay, .novel]) func whatIsReadAloudIsWhatStandsThere(_ form: FormID) async throws {
        let reader = try reader(form)
        await reader.come()
        let last = reader.sections.last!, scene = reader.project.sections[last]!.scenes[2]
        #expect(reader.page.turn(to: last, scene: scene.id))
        #expect(reader.page.place?.scene == scene.id)
        let words = reader.page.open.spokenWords.joined(separator: "\n").components(separatedBy: "\n")
        #expect(words.contains(form == .stagePlay ? "int. harbour 1 2 - night" : "INT. HARBOUR 1 2 - NIGHT"), "\(words)")
        #expect(words.contains("ANSGAR") && !words.contains("Ansgar"))
    }

    /// Another kind of project while its pages are open: they become those of that kind, and one undo brings the others back.
    @Test func anotherKindOfProjectHasOtherPages() async throws {
        let reader = try reader(.screenplay)
        await reader.come()
        try reader.session.change("Kind") { project, ids in try project.setForm(.stagePlay, ids: &ids); return nil }
        await reader.until { !reader.page.typesetting.isBusy }
        #expect(reader.page.open.book?.design == .stagePlay(reader.page.open.book!.design.size))
        #expect(reader.session.undo())
        await reader.until { !reader.page.typesetting.isBusy }
        #expect(reader.page.open.book?.design == .screenplay(reader.page.open.book!.design.size))
    }

    /// The quiet line on a page that is still empty belongs to the page. Whatever takes the page's place takes it along.
    @Test func theLineOfKindsGoesAndComesWithThePage() async throws {
        // A new project has one chapter, and nothing in it.
        let reader = try Reader { _, _ in }
        let editor = SectionEditor(session: reader.session, section: reader.sections[0], clipboard: Clipboard(type: "test.fragment")), pages = PagesController(editor)
        let host = PageHost(), row = editor.kinds
        host.view.frame = NSRect(x: 0, y: 0, width: 760, height: 700)
        host.show(pages)
        host.view.layoutSubtreeIfNeeded()
        func isSeen() -> Bool { row.isOffered && !row.isHiddenOrHasHiddenAncestor && row.alphaValue == 1 }
        /// Whoever takes a click on its second word.
        func taker() -> NSView? {
            let button = row.buttons[1]
            return host.view.hitTest(button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: host.view.superview))
        }
        try #require(isSeen() && row.buttons.count == 3)
        #expect(taker() === row.buttons[1])
        let frame = row.frame
        host.cover(with: reader.page)
        #expect(!isSeen() && taker()?.isDescendant(of: reader.page.view) == true)
        // Another kind from the File menu meanwhile, and another size of the window.
        try reader.session.change("Kind") { project, ids in try project.setForm(.screenplay, ids: &ids); return nil }
        host.view.setFrameSize(NSSize(width: 900, height: 600))
        host.view.layoutSubtreeIfNeeded()
        #expect(!isSeen())
        host.view.setFrameSize(NSSize(width: 760, height: 700))
        host.uncover(isToWrite: true)
        host.view.layoutSubtreeIfNeeded()
        #expect(isSeen() && row.frame == frame && taker() === row.buttons[1])
        #expect(row.buttons.map(\.isChosen) == [false, true, false])
        // Something was written while it was covered, so there is nothing left to ask.
        host.cover(with: reader.page)
        try reader.write("Fog.")
        host.uncover(isToWrite: true)
        #expect(!row.isOffered)
        await reader.until { row.isHidden }
        #expect(row.isHidden)
    }
}
