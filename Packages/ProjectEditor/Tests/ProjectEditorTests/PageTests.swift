import AppKit
import InventedText
import ProjectModel
import ProjectSession
import Testing
@testable import ProjectEditor

@Suite("Writing on the page", .serialized) @MainActor
struct PageTests {
    @Test("Typing, Return and Delete reach the project as they happen")
    func typing() throws {
        let bench = try Bench()
        bench.type("The tide")
        bench.check()
        #expect(bench.text == "The tide\n")
        bench.page.insertNewline(nil)
        bench.type("went out.")
        bench.check()
        #expect(bench.text == "The tide\nwent out.\n")
        #expect(bench.current.blocks.count == 2)
        bench.select(9)
        bench.page.deleteBackward(nil)
        bench.check()
        #expect(bench.text == "The tidewent out.\n")
        bench.page.deleteWordBackward(nil)
        bench.page.deleteForward(nil)
        bench.check()
        #expect(bench.text == "The ent out.\n")
    }

    @Test("Joining an empty paragraph to the one before keeps the first one, on the page as well")
    func joining() throws {
        let bench = try Bench()
        bench.type("One")
        let first = bench.current.blocks[0].id
        bench.page.insertNewline(nil)
        bench.page.deleteBackward(nil)
        bench.check()
        #expect(bench.current.blocks.map(\.id) == [first])
        bench.page.insertNewline(nil)
        bench.page.insertNewline(nil)
        bench.select(3)
        bench.page.deleteForward(nil)
        bench.check()
        bench.select(3)
        bench.page.deleteForward(nil)
        bench.check()
        #expect(bench.text == "One\n")
    }

    @Test("Text on a dark page is softer than white and still easy to read, and Increase Contrast gets all of it")
    func darkText() throws {
        var paper: NSColor?, white: NSColor?
        try #require(NSAppearance(named: .darkAqua)).performAsCurrentDrawingAppearance {
            paper = NSColor.textBackgroundColor.usingColorSpace(.sRGB)
            white = NSColor.textColor.usingColorSpace(.sRGB)
        }
        func light(_ color: NSColor) -> Double {
            func linear(_ part: CGFloat) -> Double { part <= 0.04045 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(color.redComponent) + 0.7152 * linear(color.greenComponent) + 0.0722 * linear(color.blueComponent)
        }
        func contrast(_ color: NSColor, on paper: NSColor) -> Double { (light(color) + 0.05) / (light(paper) + 0.05) }
        let dark = try #require(paper), soft = try #require(PageColor.wordColor(isDark: true, isHighContrast: false).usingColorSpace(.sRGB))
        // Seven to one is the strictest level of the accessibility guidelines.
        #expect(contrast(soft, on: dark) >= 7)
        #expect(contrast(soft, on: dark) < contrast(try #require(white), on: dark))
        #expect(PageColor.wordColor(isDark: true, isHighContrast: true) == .textColor)
        #expect(PageColor.wordColor(isDark: false, isHighContrast: false) == .textColor)
    }

    @Test("The room the page needs grows with its text")
    func room() {
        let widths = PageLook.sizes.map { PageLook(size: $0).comfortableWidth }
        #expect(widths == widths.sorted() && Set(widths).count == widths.count)
        for (size, width) in zip(PageLook.sizes, widths) {
            #expect(abs(width - PageLook.margin(for: width) * 2 - size * 24) < 2)
        }
    }

    @Test("Nothing can stand after the last paragraph, or remove its end")
    func lastBreak() throws {
        let bench = try Bench()
        bench.type("End")
        bench.page.selectAll(nil)
        #expect(bench.page.selectedRange() == NSRange(location: 0, length: 3))
        bench.select(99)
        #expect(bench.page.selectedRange() == NSRange(location: 3, length: 0))
        bench.page.deleteForward(nil)
        bench.check()
        #expect(bench.text == "End\n")
        bench.page.selectAll(nil)
        bench.page.deleteBackward(nil)
        bench.check()
        #expect(bench.text == "\n")
    }

    @Test("Steady typing is one undo, moving the caret starts another, and undo puts the caret back")
    func undo() throws {
        let bench = try Bench()
        for letter in "Salt and" { bench.type(String(letter)) }
        #expect(bench.session.history.past.count == 1)
        bench.select(4)
        for letter in "ed" { bench.type(String(letter)) }
        #expect(bench.session.history.past.count == 2)
        bench.page.deleteBackward(nil)
        bench.page.deleteBackward(nil)
        #expect(bench.session.history.past.map(\.name) == ["Typing", "Typing", "Delete"])
        #expect(bench.text == "Salt and\n")
        bench.session.undo()
        bench.check()
        #expect(bench.text == "Salted and\n")
        #expect(bench.page.selectedRange() == NSRange(location: 6, length: 0))
        bench.session.undo()
        bench.check()
        #expect(bench.text == "Salt and\n")
        bench.session.undo()
        #expect(bench.text == "\n")
        for _ in 0..<3 { bench.session.redo() }
        bench.check()
        #expect(bench.text == "Salt and\n")
    }

    @Test("Japanese is composed, changed and committed without the page and the project ever differing")
    func composing() throws {
        let bench = try Bench()
        bench.type("港 ")
        for step in ["f", "ふ", "ふn", "ふね", "船"] {
            bench.compose(step)
            bench.check(step)
            #expect(bench.text == "港 \(step)\n")
        }
        #expect(bench.page.hasMarkedText())
        bench.type("船")
        #expect(!bench.page.hasMarkedText())
        bench.check()
        bench.type("が出た。")
        bench.check()
        #expect(bench.text == "港 船が出た。\n")
        // The whole composition is one undo, not one for each step.
        #expect(bench.session.history.past.count == 1)
    }

    @Test("Composing that is given up leaves nothing behind")
    func abandoned() throws {
        let bench = try Bench()
        bench.type("Before after")
        bench.select(7)
        bench.compose("かき")
        bench.compose("")
        bench.check()
        #expect(bench.text == "Before after\n")
        bench.compose("か")
        bench.page.unmarkText()
        bench.check()
        #expect(bench.text == "Before かafter\n")
    }

    @Test("An accent typed as two keys is one letter, exactly as it was typed")
    func accents() throws {
        let bench = try Bench()
        bench.type("caf")
        bench.compose("´")
        bench.type("é")
        bench.check()
        #expect(bench.text.utf8.elementsEqual("café\n".utf8))
        bench.type("e\u{301}")
        bench.check()
        #expect(bench.text.utf8.elementsEqual("cafée\u{301}\n".utf8))
        bench.page.deleteBackward(nil)
        bench.check()
    }

    @Test("Composing in the middle of italic text keeps the italics around it")
    func composingInItalics() throws {
        let bench = try Bench()
        bench.type("one two three")
        bench.select(4, 3)
        bench.page.toggleItalic(nil)
        bench.select(6)
        bench.compose("ü")
        bench.check()
        bench.type("ü")
        bench.check()
        #expect(bench.current.blocks[0].inlines.map(\.plain) == ["one ", "twüo", " three"])
    }

    @Test("Bold and italic: on a selection, off again, and for what is typed next")
    func styles() throws {
        let bench = try Bench()
        bench.type("The Marrow leaked")
        bench.select(4, 6)
        bench.page.toggleItalic(nil)
        bench.check()
        #expect(bench.editor.isOn(.emphasis))
        #expect(!bench.editor.isOn(.strong))
        #expect(bench.current.blocks[0].inlines == [
            .text("The ", .none), .text("Marrow", Marks(styles: [.emphasis])), .text(" leaked", .none),
        ])
        bench.page.toggleItalic(nil)
        #expect(bench.current.blocks[0].inlines == [.text("The Marrow leaked", .none)])
        bench.select(17)
        bench.page.toggleBold(nil)
        #expect(bench.editor.isOn(.strong))
        bench.type("!")
        bench.type("!")
        bench.page.toggleBold(nil)
        bench.type("?")
        bench.check()
        #expect(bench.current.blocks[0].inlines == [
            .text("The Marrow leaked", .none), .text("!!", Marks(styles: [.strong])), .text("?", .none),
        ])
        bench.session.undo()
        bench.check()
    }

    @Test("Between two equal letters, the one that was typed is bold, and the one that was deleted goes", arguments: ["e", "e\u{301}", "ee"])
    func equalLetters(_ typed: String) throws {
        func shown(_ bold: String, _ rest: String) -> [Inline] {
            [.text("an ", .none), .text(ExactString(bold), Marks(styles: [.strong])), .text(ExactString(rest), .none)]
        }
        for isComposed in [false, true] {
            let bench = try Bench()
            bench.type("an eel")
            bench.select(3)
            bench.page.toggleBold(nil)
            if isComposed { bench.compose(typed) }
            bench.type(typed)
            bench.check()
            #expect(bench.current.blocks[0].inlines == shown(typed, "eel"), "\(isComposed)")
            let there = 3 + typed.utf16.count
            bench.select(there)
            bench.page.deleteForward(nil)
            bench.check()
            #expect(bench.current.blocks[0].inlines == shown(typed, "el"), "\(isComposed)")
            bench.session.undo()
            bench.select(there)
            bench.page.deleteBackward(nil)
            bench.check()
            let left = String(typed.dropLast())
            #expect(bench.current.blocks[0].inlines == (left.isEmpty ? [.text("an eel", .none)] : shown(left, "eel")), "\(isComposed)")
        }
    }

    @Test("Deleting across a scene break joins the scenes, and undo brings the second back as it was")
    func acrossScenes() throws {
        let project = try InventedText.novel()
        let chapter = try #require(project.sections.values.first { $0.title == "The crossing" })
        let bench = try Bench(project, section: chapter.id)
        let start = try #require(chapter.position(of: chapter.scenes[1].blocks[0].id))
        bench.select(start)
        bench.page.deleteBackward(nil)
        bench.check()
        #expect(bench.current.scenes.count == 2)
        #expect(bench.editor.sceneStarts.count == 1)
        bench.session.undo()
        bench.check()
        #expect(bench.current == chapter)
        #expect(bench.page.selectedRange().location == start)
    }

    @Test("A new scene begins at the caret, and the caret is in it")
    func sceneBreak() throws {
        let bench = try Bench()
        bench.type("First.")
        bench.editor.addSceneBreak()
        bench.check()
        #expect(bench.current.scenes.count == 2)
        #expect(bench.page.selectedRange().location == 7)
        bench.type("Second. Third.")
        bench.check()
        bench.select(15)
        bench.editor.addSceneBreak()
        bench.check()
        #expect(bench.current.scenes.map(\.words) == ["First.", "Second. ", "Third."])
        #expect(bench.editor.scene == bench.current.scenes[2].id)
        bench.session.undo()
        bench.check()
        #expect(bench.current.scenes.map(\.words) == ["First.", "Second. Third."])
    }

    @Test("Cut and paste moves paragraphs with their identity; pasting again makes new ones")
    func cutAndPaste() throws {
        let project = try InventedText.novel()
        let chapter = try #require(project.sections.values.first { $0.title == "The crossing" })
        let bench = try Bench(project, section: chapter.id)
        let second = chapter.scenes[0].blocks[1]
        let start = try #require(chapter.position(of: second.id))
        bench.select(start, second.length + 1)
        bench.page.cut(nil)
        bench.check()
        #expect(bench.current.block(second.id) == nil)
        bench.select(0)
        #expect(bench.page.readSelection(from: .ofTests))
        bench.check()
        #expect(bench.current.blocks[0] == second)
        #expect(bench.page.readSelection(from: .ofTests))
        bench.check()
        #expect(bench.current.blocks[1].plainText == second.plainText)
        #expect(bench.current.blocks[1].id != second.id)
        // Other apps get the words too.
        #expect(NSPasteboard.ofTests.string(forType: .string) == second.plainText + "\n")
        #expect(NSPasteboard.ofTests.data(forType: .rtf) != nil)
    }

    @Test("Rich text from another app brings its italics and bold, and none of its looks")
    func foreignText() throws {
        let bench = try Bench()
        let text = NSMutableAttributedString(string: "Plain ", attributes: [.font: NSFont(name: "Helvetica", size: 40)!, .foregroundColor: NSColor.red])
        text.append(NSAttributedString(string: "slanted", attributes: [.font: NSFont(name: "Helvetica-Oblique", size: 9)!]))
        text.append(NSAttributedString(string: "\nnext", attributes: [.font: NSFont(name: "Helvetica-Bold", size: 9)!]))
        bench.board.clearContents()
        bench.board.setData(text.rtf(from: NSRange(location: 0, length: text.length))!, forType: .rtf)
        #expect(bench.page.readSelection(from: bench.board))
        bench.check()
        #expect(bench.current.blocks.map(\.inlines) == [
            [.text("Plain ", .none), .text("slanted", Marks(styles: [.emphasis]))], [.text("next", Marks(styles: [.strong]))],
        ])
        #expect(bench.page.selectedRange().location == 18)
    }

    @Test("Text copied for other apps shows where a scene ends")
    func foreignCopy() throws {
        let bench = try Bench()
        bench.type("One.")
        bench.editor.addSceneBreak()
        bench.type("Two.")
        bench.page.selectAll(nil)
        bench.board.clearContents()
        #expect(bench.page.writeSelection(to: bench.board, types: bench.page.writablePasteboardTypes))
        #expect(bench.board.string(forType: .string) == "One.\n\nTwo.")
    }

    @Test("A title is typed above the text, and the chapter's number stays readable")
    func title() throws {
        let bench = try Bench()
        bench.editor.nameOfSection = { _ in "Chapter 1" }
        let field = bench.editor.titleView
        bench.editor.focusTitle()
        field.currentEditor()?.insertText("The crossing")
        #expect(bench.current.title == "The crossing")
        #expect(field.accessibilityLabel() == "Title of Chapter 1")
        bench.session.undo()
        #expect(bench.current.title == "")
        #expect(field.stringValue == "")
    }

    @Test("The small number above a title goes while the title says one itself, and nothing moves")
    func numberInTitle() throws {
        let bench = try Bench()
        bench.editor.nameOfSection = { _ in "Chapter 1" }
        let field = bench.editor.titleView, small = bench.editor.nameView
        bench.editor.focusTitle()
        let text = try #require(field.currentEditor())
        text.insertText("The lamp")
        #expect(small.stringValue == "Chapter 1")
        let place = field.frame.minY
        text.selectAll(nil)
        text.insertText("Chapter 3")
        #expect(small.stringValue == "" && field.accessibilityLabel() == "Title" && field.frame.minY == place)
        #expect(bench.page.accessibilityLabel() == "Text of Chapter 3")
        #expect(bench.current.title == "Chapter 3")
        text.selectAll(nil)
        text.insertText("Seven bells")
        #expect(small.stringValue == "Chapter 1" && field.frame.minY == place)
        #expect(bench.page.accessibilityLabel() == "Text of Chapter 1, Seven bells")
    }

    @Test("In a book in another language the small line is the number alone, in the same place, and VoiceOver says what the sidebar says")
    func numberInAnotherLanguage() throws {
        let english = try Bench(), place = try titled(english)
        #expect(english.editor.nameView.stringValue == "Chapter 1")
        var project = try Bench().session.project
        project.language = "ro"
        let bench = try Bench(project, section: project.outline[.body][0].section)
        #expect(try titled(bench) == place)
        #expect(bench.editor.nameView.stringValue == "1")
        #expect(bench.page.accessibilityLabel() == "Text of Chapter 1, The lamp")
    }

    /// Gives the chapter a title, and says where everything stands then.
    private func titled(_ bench: Bench) throws -> [CGFloat] {
        bench.editor.nameOfSection = { _ in "Chapter 1" }
        bench.editor.focusTitle()
        try #require(bench.editor.titleView.currentEditor()).insertText("The lamp")
        let name = bench.editor.nameView.frame
        return [name.minY, name.height, bench.editor.titleView.frame.minY, bench.page.topMargin]
    }

    @Test("Undo of something in another chapter goes there")
    func undoElsewhere() throws {
        let project = try InventedText.novel()
        let chapters = project.outline[.body][0].children.map(\.section)
        let bench = try Bench(project, section: chapters[0])
        bench.type("Here. ")
        bench.editor.show(chapters[1])
        bench.check()
        bench.session.undo()
        #expect(bench.editor.section == chapters[0])
        bench.check()
        #expect(bench.session.project == project)
    }

    @Test("Undoing a new chapter leaves the page on one that exists")
    func undoSection() throws {
        let bench = try Bench()
        let first = bench.editor.section
        var added: SectionID?
        try bench.session.change("New chapter") { project, ids in
            added = try project.addSection(role: .chapter, ids: &ids)
            return nil
        }
        bench.editor.show(try #require(added))
        bench.type("Gone in a moment.")
        bench.session.undo()
        bench.session.undo()
        #expect(bench.editor.section == first)
        bench.check()
    }

    @Test("Coming back shows the same line in the same place, at any window size and text size")
    func place() throws {
        let project = try InventedText.long(chapters: 2, wordsPerChapter: 6000)
        let bench = try Bench(project)
        let id = bench.editor.section
        bench.select(20_000, 5)
        bench.page.scrollRangeToVisible(NSRange(location: 20_300, length: 0))
        let place = bench.editor.place
        let offset = bench.editor.scrollView.contentView.bounds.minY
        #expect(offset > 1000)
        bench.editor.show(project.outline.all[1])
        #expect(bench.editor.scrollView.contentView.bounds.minY < 100)
        bench.editor.show(id)
        #expect(abs(bench.editor.scrollView.contentView.bounds.minY - offset) < 1)
        #expect(bench.page.selectedRange() == NSRange(location: 20_000, length: 5))

        // Another launch: exactly the same line.
        let same = try Bench(project)
        same.editor.show(id, at: place)
        #expect(same.editor.place == place)

        // And with a narrower window, the line that now holds the same words.
        let later = try Bench(project, size: NSSize(width: 420, height: 500))
        later.editor.show(id, at: place)
        let first = try #require(place.top), found = try #require(later.editor.place.top)
        #expect(found.block == first.block)
        #expect((0..<80).contains(first.offset - found.offset))
        #expect(abs(later.editor.place.topDistance - place.topDistance) < 1)
        // The caret is in view, so with larger letters its line is the one that stays.
        let line = later.editor.placeByCaret
        #expect(line.top == line.caret)
        later.editor.textSize = 26
        later.window.layoutIfNeeded()
        #expect(abs(later.editor.placeByCaret.topDistance - line.topDistance) < 1)
        // Out of view, it is the line at the top.
        later.editor.textSize = 17
        later.page.setSelectedRange(NSRange(location: 0, length: 0))
        let top = later.editor.place.top
        later.editor.textSize = 26
        later.window.layoutIfNeeded()
        let word = later.current.position(of: try #require(top)) ?? 0
        let now = later.current.position(of: try #require(later.editor.place.top)) ?? 0
        // The line holds fewer letters now, but it still starts the view.
        #expect(abs(now - word) < 120)
        later.check()
    }

    @Test("A page at its top stays there when the title needs more lines")
    func topOfThePage() throws {
        let bench = try Bench(try InventedText.novel(), size: NSSize(width: 900, height: 500))
        bench.editor.show(try #require(bench.session.project.sections.values.first { $0.title == "The crossing" }).id)
        bench.window.layoutIfNeeded()
        let clip = bench.editor.scrollView.contentView, height = bench.editor.titleView.frame.height
        #expect(clip.bounds.minY == -clip.contentInsets.top)
        bench.window.setContentSize(NSSize(width: 190, height: 500))
        bench.window.layoutIfNeeded()
        #expect(bench.editor.titleView.frame.height > height)
        #expect(clip.bounds.minY == -clip.contentInsets.top)
    }

    /// Where the lines of the title end, as words.
    private func lines(_ title: PageTitle) -> [String] {
        let text = title.stringValue as NSString
        var lines: [String] = [], last: CGFloat?
        for index in 0..<text.length {
            guard let frame = title.frames(of: index..<(index + 1)).first else { continue }
            if last.map({ frame.minY > $0 + 1 }) ?? true { lines.append("") }
            last = frame.minY
            lines[lines.count - 1] += text.substring(with: NSRange(location: index, length: 1))
        }
        return lines.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    @Test("VoiceOver finds the title on the page, and reads no words twice")
    func spokenTitle() throws {
        let bench = try Bench(try InventedText.novel())
        bench.editor.show(try #require(bench.session.project.sections.values.first { $0.title == "The crossing" }).id)
        bench.window.layoutIfNeeded()
        let title = bench.editor.titleView, spoken = (bench.page.accessibilityChildren() ?? []).compactMap { $0 as? NSTextFieldCell }
        // Not the small line above it, which is part of the title's name, and not the words of an empty page.
        #expect(spoken.map(\.stringValue) == ["The crossing"])
        let middle = bench.window.convertPoint(toScreen: title.convert(NSPoint(x: title.bounds.midX, y: title.bounds.midY), to: nil))
        #expect(bench.page.accessibilityHitTest(middle) as? NSTextFieldCell === spoken.first)
    }

    @Test("VoiceOver finds each kind of project under the pointer, and the page beside them")
    func spokenKinds() throws {
        var ids = IdentityMaker(), project = Project(id: ids.make(), form: .novel)
        let id = try project.addSection(role: .chapter, ids: &ids), bench = try Bench(project, section: id), row = bench.editor.kinds
        func found(at point: NSPoint) -> NSView? {
            let thing = bench.page.accessibilityHitTest(bench.window.convertPoint(toScreen: row.convert(point, to: nil)))
            return (thing as? NSCell)?.controlView ?? thing as? NSView
        }
        for button in row.buttons { #expect(found(at: NSPoint(x: button.frame.midX, y: button.frame.midY)) === button) }
        #expect(found(at: NSPoint(x: row.bounds.maxX - 5, y: row.bounds.midY)) === bench.page)
    }

    @Test("A long word in a title gets smaller before it breaks, and ordinary titles always have the same size")
    func longWordsInTitles() throws {
        func bench(_ title: String, _ width: CGFloat, _ size: CGFloat) throws -> (Bench, PageTitle) {
            let bench = try Bench(try InventedText.novel(), size: NSSize(width: width, height: 500))
            bench.editor.show(try #require(bench.session.project.sections.values.first { $0.title == "The crossing" }).id)
            bench.editor.textSize = size
            let id = bench.editor.section
            try bench.session.change("Title") { project, _ in
                try project.updateSection(id) { $0.title = ExactString(title) }
                return nil
            }
            bench.window.layoutIfNeeded()
            return (bench, try #require(bench.editor.titleView as? PageTitle))
        }
        func size(_ title: PageTitle) -> CGFloat { title.font?.pointSize ?? 0 }

        // Beside a list in the narrowest window, in that window by itself, and with large text.
        for (width, text, long) in [(182.0, 17.0, "The lighthouse"), (380, 17, "An incomprehensible harbour"), (380, 37, "The thunderstorm")] {
            for words in ["The crossing", long] {
                let (bench, title) = try bench(words, width, text)
                #expect(!title.breaksWords && lines(title).joined(separator: " ") == words, "\(words), \(width), \(text): \(lines(title))")
                #expect(size(title) >= text && size(title) <= (text * 1.75).rounded())
                #expect(title.frame.maxY <= bench.page.topMargin)
            }
        }
        // The largest that fits: a little more and the word would be too wide.
        let (_, full) = try bench("The crossing", 380, 17)
        #expect(size(full) == 30)
        let (narrow, title) = try bench("The thunderstorm", 380, 37)
        #expect(size(title) < 65)
        // Dragging the edge of the window changes it little by little.
        var last = size(title)
        for width in stride(from: 380.0, through: 340, by: -4) {
            narrow.window.setContentSize(NSSize(width: width, height: 500))
            narrow.window.layoutIfNeeded()
            #expect(size(title) <= last && last - size(title) < 1.5, "\(width)")
            last = size(title)
        }

        // Too long even at the size of the text: a hyphen, and only in that word.
        let word = "Counterrevolutionaries", (_, broken) = try bench("The \(word) at sea", 182, 26)
        #expect(broken.breaksWords && size(broken) == 26)
        #expect(lines(broken).joined().replacing(" ", with: "").contains(word) && lines(broken).first == "The" && lines(broken).last?.hasSuffix("at sea") == true)
        #expect(broken.stringValue == "The \(word) at sea")
    }

    @Test("The size of a title stays while it is typed, and a long word keeps the caret where it is")
    func typingALongTitle() throws {
        let bench = try Bench(try InventedText.novel(), size: NSSize(width: 380, height: 500))
        bench.editor.show(try #require(bench.session.project.sections.values.first { $0.title == "The crossing" }).id)
        let title = try #require(bench.editor.titleView as? PageTitle), full = title.font?.pointSize
        bench.window.makeFirstResponder(title)
        let field = try #require(bench.window.firstResponder as? NSTextView)
        field.selectAll(nil)
        func type(_ text: String) { for letter in text { field.insertText(String(letter), replacementRange: NSRange(location: NSNotFound, length: 0)) } }
        for letter in "What the harbour kept to itself all winter" {
            type(String(letter))
            #expect(title.font?.pointSize == full)
        }
        type(" incomprehensibilities")
        #expect(title.font.map { $0.pointSize < 30 } == true && !title.breaksWords)
        type("andcounterrevolutionaries")
        #expect(title.breaksWords)
        field.setSelectedRange(NSRange(location: 9, length: 0))
        type("old ")
        #expect(field.selectedRange().location == 13 && title.stringValue.hasPrefix("What the old harbour"))
        #expect(bench.session.project.sections[bench.editor.section]?.title.string == title.stringValue)
        bench.window.makeFirstResponder(bench.page)
        #expect(title.breaksWords && bench.session.project.sections[bench.editor.section]?.title.string == title.stringValue)
    }

    @Test("Nothing is cut off or scrolls sideways, however narrow or wide the window is")
    func widths() throws {
        for width in [240.0, 420, 900, 2600] {
            let bench = try Bench(try InventedText.novel(), size: NSSize(width: width, height: 500))
            bench.editor.show(try #require(bench.session.project.sections.values.first { $0.title == "The crossing" }).id)
            try bench.session.change("Title") { project, _ in
                try project.updateSection(bench.editor.section) { $0.title = InventedText.longTitle }
                return nil
            }
            bench.window.layoutIfNeeded()
            let page = bench.page, title = bench.editor.titleView.frame
            #expect(page.frame.width <= bench.editor.scrollView.contentSize.width + 0.5, "\(width)")
            #expect(title.maxY <= page.topMargin, "\(width)")
            #expect(title.minX >= 0 && title.maxX <= page.frame.width, "\(width)")
            let column = page.textContainer!.size.width
            #expect(page.sideMargin + column <= page.frame.width, "\(width)")
            #expect(abs(page.frame.width - column - 2 * page.sideMargin) <= 1, "\(width)")
        }
    }
}

extension Inline {
    var plain: String { if case .text(let text, _) = self { text.string } else { "\u{FFFC}" } }
}

extension ProjectScene {
    var words: String { blocks.map(\.plainText).joined(separator: "\n") }
}
