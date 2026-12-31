import AppKit
import InventedText
import ProjectModel
import ProjectSession
import Testing
@testable import ProjectEditor

/// The page of a screenplay or a play, used the way a hand does.
@MainActor
@Suite("Writing a script on the page")
struct ScriptPageTests {
    private func bench(_ form: FormID = .screenplay, _ lines: [(BlockKind, ExactString)] = []) throws -> Bench {
        var ids = IdentityMaker(InventedText.Dice(5)), project = Project(id: ids.make(), title: "The Salt Ferry", form: form)
        let id = try project.addSection(role: ProjectForm.named(form).bodyRoles[0], ids: &ids)
        if !lines.isEmpty, let header = project.sections[id]?.header {
            var made: [TextBlock] = []
            for line in lines { made.append(TextBlock(id: ids.make(), kind: line.0, text: line.1)) }
            try project.setSection(ProjectSection(header: header, scenes: [ProjectScene(id: ids.make(), blocks: made)]))
        }
        return try Bench(project, section: id)
    }

    /// "⏎" is Return and "⇥" is Tab. Everything else is typed letter by letter.
    private func press(_ keys: String, _ bench: Bench) {
        for key in keys {
            switch key {
            case "⏎": bench.page.insertNewline(nil)
            case "⇥": bench.page.insertTab(nil)
            default: bench.type(String(key))
            }
            bench.check(keys)
        }
    }

    private func lines(_ bench: Bench) -> [String] { bench.current.blocks.map { "\($0.kind) \($0.plainText)".trimmingCharacters(in: .whitespaces) } }
    private func atEnd(_ bench: Bench) { bench.select(bench.editor.storage.length - 1) }

    /// The letters whose shapes are drawn, read back from the font.
    private func shapes(_ bench: Bench, line: Int) throws -> String {
        let current = bench.current, start = try #require(current.position(of: current.blocks[line].id)), length = current.blocks[line].length
        let text = bench.editor.storage.string as NSString
        return (start..<start + length).map { place -> String in
            let own = text.substring(with: NSRange(location: place, length: 1)), glyph = bench.editor.layout.cgGlyph(at: bench.editor.layout.glyphIndexForCharacter(at: place))
            guard let font = bench.editor.storage.attribute(.font, at: place, effectiveRange: nil) as? NSFont else { return "?" }
            for letter in [own, own.uppercased()] {
                var units = Array(letter.utf16), glyphs = [CGGlyph](repeating: 0, count: units.count)
                if CTFontGetGlyphsForCharacters(font, &units, &glyphs, units.count), glyphs[0] == glyph { return letter }
            }
            return "?"
        }.joined()
    }

    @Test("A scene from the first key to the last, with a name taken by Tab")
    func scene() throws {
        let bench = try bench()
        press("int. ferry - night⏎Fog.⏎⇥Ansgar⏎⇥quietly)⏎Stand.⏎Ilse⏎No.⏎", bench)
        #expect(bench.editor.offered?.offer.rest == "Ansgar")
        press("⇥⏎Then sit.⏎⏎They wait.", bench)
        #expect(lines(bench) == [
            "scene-heading int. ferry - night", "action Fog.", "cue Ansgar", "parenthetical quietly", "dialogue Stand.", "cue Ilse", "dialogue No.",
            "cue Ansgar", "dialogue Then sit.", "action They wait.",
        ])
        #expect(try shapes(bench, line: 2) == "ANSGAR" && shapes(bench, line: 1) == "Fog.")
        #expect(bench.editor.quoteMarks.map(\.words) == ["(", ")"])
        #expect(!bench.text.contains("ANSGAR") && !bench.text.contains("(") && !bench.text.contains("\t"))
    }

    @Test("A page of script in a novel is written like any other, and an empty line leads back to the text")
    func inANovel() throws {
        let bench = try bench(.novel, [(.paragraph, "She wrote it down."), (.paragraph, "")]), form = ProjectForm.named(.novel)
        atEnd(bench)
        #expect(bench.editor.elements.map(\.title) == ["Body text", "Heading", "Subheading", "Quote", "Epigraph", "Letter", "Verse", "Script"])
        let scenes = bench.current.scenes.count
        bench.editor.setElement(try #require(form.elements.last))
        #expect(bench.editor.state(of: try #require(form.elements.last)) == .on)
        press("int. ferry - night⏎Fog.⏎⇥Ansgar⏎⇥quietly)⏎Stand.⏎Ilse⏎No.⏎", bench)
        #expect(bench.editor.offered?.offer.rest == "Ansgar")
        #expect(bench.editor.elements.map(\.title).suffix(6) == ["Script", "Scene heading", "Name", "Line", "Aside", "Transition"])
        press("⇥⏎Then sit.⏎⏎⏎She read it twice.", bench)
        #expect(lines(bench) == [
            "paragraph She wrote it down.", "scene-heading int. ferry - night", "action Fog.", "cue Ansgar", "parenthetical quietly", "dialogue Stand.",
            "cue Ilse", "dialogue No.", "cue Ansgar", "dialogue Then sit.", "paragraph She read it twice.",
        ])
        #expect(bench.current.scenes.count == scenes && bench.editor.offered == nil && bench.editor.elements == form.elements)
        #expect(try shapes(bench, line: 1) == "INT. FERRY - NIGHT" && shapes(bench, line: 3) == "ANSGAR" && shapes(bench, line: 10) == "She read it twice.")
        #expect(bench.editor.quoteMarks.map(\.words) == ["(", ")"])
        // A name put right there and back, in the middle of a book.
        bench.select(try #require(bench.current.position(of: bench.current.blocks[2].id)))
        let name = try #require(bench.editor.elements.first { $0.kind == .cue })
        bench.editor.setElement(name)
        #expect(try shapes(bench, line: 2) == "FOG.")
        bench.session.undo()
        #expect(try shapes(bench, line: 2) == "Fog.")
        bench.check()
    }

    @Test("Capitals follow what a line is, there and back, and the words never change")
    func capitals() throws {
        let bench = try bench(.screenplay, [(.action, "Ilse"), (.action, "Straße, ganz groß.")])
        let form = ProjectForm.named(.screenplay), words = bench.text
        bench.select(0)
        bench.editor.setElement(try #require(form.element(.cue)))
        #expect(try shapes(bench, line: 0) == "ILSE")
        #expect(lines(bench) == ["cue Ilse", "dialogue Straße, ganz groß."])
        bench.editor.setElement(try #require(form.element(.action)))
        #expect(try shapes(bench, line: 0) == "Ilse")
        #expect(lines(bench) == ["action Ilse", "action Straße, ganz groß."])
        bench.select(6)
        bench.editor.setElement(try #require(form.element(.transition)))
        #expect(try shapes(bench, line: 1) == "STRAßE, GANZ GROß.")
        #expect(bench.text == words)
        bench.session.undo()
        bench.session.undo()
        #expect(lines(bench) == ["cue Ilse", "dialogue Straße, ganz groß."])
        bench.check()
    }

    @Test("A sign is a step of its own, so Undo leaves the letters")
    func signs() throws {
        let bench = try bench(.screenplay, [(.action, "")])
        press("int.", bench)
        #expect(lines(bench) == ["scene-heading int."])
        bench.session.undo()
        #expect(lines(bench) == ["action int."])
        press(" is short.", bench)
        #expect(lines(bench) == ["action int. is short."])
        press("⏎⇥Ilse⏎(to him) ", bench)
        #expect(lines(bench).last == "parenthetical to him")
        #expect(bench.editor.quoteMarks.count == 2)
    }

    @Test("Tab types a tab wherever it did, and always in the text of a book")
    func ordinaryTab() throws {
        for (form, kind, words) in [(FormID.novel, BlockKind.paragraph, ""), (.novel, .letter, ""), (.novel, .paragraph, "Fog."), (.novel, .cue, "Ansgar"), (.screenplay, .action, "Fog."), (.screenplay, .sceneHeading, "")] {
            let bench = try bench(form, [(kind, ExactString(words))])
            atEnd(bench)
            press("⇥", bench)
            #expect(bench.text == words + "\t\n" && bench.current.blocks[0].kind == kind, "\(form) \(kind)")
        }
    }

    @Test("Control-Tab leaves the page, also from a line where Tab means something")
    func leaving() throws {
        let bench = try bench(.screenplay, [(.action, "")])
        // Somewhere to go to, also on a Mac where Tab only goes to fields and not to buttons.
        let field = NSTextField(string: "")
        bench.window.contentView?.addSubview(field)
        bench.page.nextKeyView = field
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .control, timestamp: 0, windowNumber: bench.window.windowNumber, context: nil,
            characters: "\t", charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48
        ))
        #expect(bench.window.firstResponder === bench.page)
        bench.page.interpretKeyEvents([event])
        #expect(lines(bench) == ["action"])
        #expect(bench.window.firstResponder !== bench.page)
    }

    @Test("Return leaves what was typed, a click takes what is offered, and one Undo gives it back")
    func offers() throws {
        let talk: [(BlockKind, ExactString)] = [(.cue, "Ansgar"), (.dialogue, "Stand."), (.cue, "Ilse"), (.dialogue, "No."), (.cue, "")]
        let bench = try bench(.screenplay, talk)
        atEnd(bench)
        // Whoever only clicks there sees nothing.
        #expect(bench.editor.offered == nil)
        press("an", bench)
        let shown = try #require(bench.editor.offered)
        #expect(shown.offer.rest == "sgar")
        let place = try #require(bench.page.place(of: shown))
        #expect(place.words.string == "SGAR" && place.keycap != nil)
        #expect(bench.page.isOffer(at: NSPoint(x: place.text.midX, y: place.text.midY)) && !bench.page.isOffer(at: NSPoint(x: place.text.minX - 30, y: place.text.midY)))
        #expect(bench.editor.takeOffer())
        #expect(lines(bench).last == "cue Ansgar")
        #expect(bench.editor.offered == nil)
        bench.session.undo()
        #expect(lines(bench).last == "cue an")
        #expect(bench.editor.offered == nil)
        press("d⏎", bench)
        #expect(lines(bench).suffix(2) == ["cue and", "dialogue"])
        // Moving away takes it off the page, and coming back doesn't bring it.
        press("Yes.⏎A", bench)
        #expect(bench.editor.offered != nil)
        bench.select(2)
        #expect(bench.editor.offered == nil)
        atEnd(bench)
        #expect(bench.editor.offered == nil)
    }

    @Test("While a letter is being composed there is no sign and no offer, and Tab belongs to the input method")
    func composing() throws {
        let bench = try bench(.screenplay, [(.cue, "Émile"), (.dialogue, "Oui."), (.cue, "Ilse"), (.dialogue, "No."), (.cue, "")])
        atEnd(bench)
        bench.compose("´")
        #expect(bench.editor.offered == nil)
        bench.compose("É")
        #expect(bench.editor.offered == nil && bench.page.hasMarkedText())
        bench.type("É")
        #expect(lines(bench).last == "cue É")
        #expect(bench.editor.offered?.offer.rest == "mile")
        bench.check()
        press("⇥", bench)
        #expect(lines(bench).last == "cue Émile")
        let empty = try self.bench(.screenplay, [(.action, "")])
        empty.compose("int.")
        #expect(empty.current.blocks[0].kind == .action)
        empty.page.unmarkText()
        #expect(lines(empty) == ["action int."])
        empty.check()
    }

    @Test("macOS corrects what somebody says, and no name and no heading")
    func corrections() throws {
        let bench = try bench(.screenplay, [(.sceneHeading, "int. quai"), (.cue, "Ilze"), (.dialogue, "Teh lamp.")])
        let found = [(0, 3), (10, 4), (15, 3)].map { NSTextCheckingResult.correctionCheckingResult(range: NSRange(location: $0.0, length: $0.1), replacementString: "Other") }
        let mark = NSTextCheckingResult.spellCheckingResult(range: NSRange(location: 10, length: 4)), all = NSRange(location: 0, length: bench.editor.storage.length)
        let kept = bench.editor.textView(bench.page, didCheckTextIn: all, types: 0, results: found + [mark], orthography: NSOrthography(dominantScript: "Latn", languageMap: ["Latn": ["en"]]), wordCount: 0)
        #expect(kept == [found[2], mark])
    }

    @Test("New scene and three stars begin with a heading")
    func newScene() throws {
        let bench = try bench(.screenplay, [(.sceneHeading, "int. ferry"), (.action, "Fog.")])
        atEnd(bench)
        bench.editor.addSceneBreak()
        press("ext. shore⏎***⏎", bench)
        #expect(lines(bench) == ["scene-heading int. ferry", "action Fog.", "scene-heading ext. shore", "scene-heading"])
        #expect(bench.current.scenes.count == 3)
    }

    @Test("Another kind of project shows the same words otherwise, and Undo takes it back")
    func changingForm() throws {
        let bench = try bench(.stagePlay, [(.sceneHeading, "The deck."), (.stageDirection, "Fog."), (.cue, "Ansgar")])
        let words = bench.text
        #expect(try shapes(bench, line: 0) == "The deck." && shapes(bench, line: 2) == "ANSGAR")
        try bench.session.change("Screenplay") { project, ids in try project.setForm(.screenplay, ids: &ids); return nil }
        #expect(try shapes(bench, line: 0) == "THE DECK." && shapes(bench, line: 2) == "ANSGAR")
        bench.check()
        bench.session.undo()
        #expect(try shapes(bench, line: 0) == "The deck." && bench.text == words)
        bench.check()
    }

    @Test("An empty page asks what this is going to be, until the first letter")
    func kinds() throws {
        var ids = IdentityMaker(InventedText.Dice(3)), project = Project(id: ids.make(), form: .novel)
        let id = try project.addSection(role: .chapter, ids: &ids)
        let bench = try Bench(project, section: id), row = bench.editor.kinds
        #expect(row.isOffered && row.buttons.map(\.words) == ["Novel", "Screenplay", "Stage play"])
        #expect(row.buttons.map(\.isChosen) == [true, false, false])
        let places = row.buttons.map { $0.convert($0.bounds, to: bench.page) }
        row.fit(200)
        #expect(row.buttons.allSatisfy { $0.frame.maxX <= row.bounds.maxX && $0.frame.maxY <= row.bounds.maxY })
        row.buttons[1].onPress()
        #expect(row.buttons.map { $0.convert($0.bounds, to: bench.page) } == places, "Nothing moves under the pointer")
        #expect(bench.session.project.form == .screenplay && row.isOffered && row.buttons.map(\.isChosen) == [false, true, false])
        #expect(bench.current.blocks.map(\.kind) == [.sceneHeading])
        #expect(bench.session.undo() && bench.session.project.form == .novel && bench.current.blocks.map(\.kind) == [.paragraph])
        bench.type("A")
        #expect(!row.isOffered)
        // Taking the letter back is still writing, and nothing comes while someone writes.
        bench.page.deleteBackward(nil)
        #expect(bench.session.project.hasNoWords && !row.isOffered)
        bench.check()
    }

    @Test("Other apps get what the page shows, and this one gets the words")
    func copying() throws {
        let bench = try bench(.screenplay, [(.sceneHeading, "int. ferry"), (.cue, "Ansgar"), (.parenthetical, "quietly"), (.dialogue, "Stand.")])
        bench.select(0, bench.editor.storage.length - 1)
        for type in bench.editor.clipboard.written { #expect(bench.editor.write(type, to: bench.board)) }
        #expect(bench.board.string(forType: .string) == "INT. FERRY\nANSGAR\n(quietly)\nStand.")
        let own = try #require(bench.editor.clipboard.plain(from: bench.board))
        #expect(own.words == "int. ferry\nAnsgar\nquietly\nStand.")
        // A piece of an aside is only words, and a piece of a name looks as it does on the page.
        for (place, length, expected) in [(18, 4, "quie"), (11, 4, "ANSG")] {
            bench.board.clearContents()
            bench.select(place, length)
            #expect(bench.editor.write(.string, to: bench.board))
            #expect(bench.board.string(forType: .string) == expected)
        }
    }

    @Test("VoiceOver hears what a line is, and the name as a name")
    func spoken() throws {
        let bench = try bench(.screenplay, [(.sceneHeading, "int. ferry"), (.action, "Fog."), (.cue, "Ansgar"), (.dialogue, "Stand.")])
        let all = NSRange(location: 0, length: bench.editor.storage.length), text = try #require(bench.page.accessibilityAttributedString(for: all))
        #expect(text.string == bench.text)
        func word(_ place: Int) -> String? {
            let notes = text.attribute(.accessibilityAnnotationTextAttribute, at: place, effectiveRange: nil) as? [[NSAccessibility.AnnotationAttributeKey: Any]]
            return notes?.first?[.label] as? String
        }
        #expect([0, 11, 16, 23].map(word) == ["scene heading", nil, "name", "line"])
        // The text of a book needs no word, and a page of script in it does from its first line.
        let book = try self.bench(.novel, [(.paragraph, "Fog."), (.quote, "Salt"), (.action, "Rain."), (.cue, "Ansgar")])
        #expect(book.editor.spokenLines(in: NSRange(location: 0, length: 22)).map(\.1) == ["script", "name"])
    }

    @Test("A name with a hole in it is marked like any other")
    func holes() throws {
        let bench = try bench(.screenplay, [(.cue, "[who?]"), (.parenthetical, "[quietly]"), (.parenthetical, "to [whom?]")])
        #expect(bench.editor.holes == [0..<6, 20..<27])
        #expect(try shapes(bench, line: 0) == "[WHO?]")
    }

    @Test("Each element is called what somebody calls it who has never seen a script")
    func names() {
        #expect(ProjectForm.named(.screenplay).elements.map(\.title) == ["Scene heading", "Action", "Name", "Line", "Aside", "Transition", "Body text"])
        #expect(ProjectForm.named(.stagePlay).elements.map(\.title) == ["Setting", "Stage direction", "Name", "Line", "Aside", "Heading", "Body text"])
        #expect(ProjectForm.named(.novel).elements(among: [.cue]).suffix(6).map(\.title) == ["Script", "Scene heading", "Name", "Line", "Aside", "Transition"])
        let look = PageLook(size: 15, form: .screenplay), form = ProjectForm.named(.screenplay)
        #expect(form.elements.map { look.sample(of: $0, in: "en").text.string } == ["SCENE HEADING", "Action", "NAME", "Line", "(Aside)", "TRANSITION", "Body text"])
    }
}
