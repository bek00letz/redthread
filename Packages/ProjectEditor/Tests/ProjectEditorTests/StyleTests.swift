import AppKit
import InventedText
import ProjectModel
import ProjectSession
import Testing
@testable import ProjectEditor

@Suite("Headings, letters, verse and other languages", .serialized) @MainActor
struct StyleTests {
    private func element(_ kind: BlockKind, _ level: Int? = nil, _ form: FormID = .novel) throws -> ProjectForm.TextElement {
        try #require(ProjectForm.named(form).elements.first { $0.kind == kind && $0.level == level })
    }

    private func item(_ value: Any, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: "", action: action, keyEquivalent: "")
        item.representedObject = value
        return item
    }

    @Test("Return after a heading goes back to ordinary text, also after an empty one")
    func heading() throws {
        let bench = try Bench()
        bench.page.setTextElement(item(try element(.heading, 1), #selector(WritingView.setTextElement(_:))))
        bench.check()
        bench.type("Low water")
        bench.page.insertNewline(nil)
        bench.type("The tide went out.")
        bench.check()
        #expect(bench.current.blocks.map(\.kind) == [.heading, .paragraph])
        bench.page.insertNewline(nil)
        bench.editor.setElement(try element(.heading, 2))
        bench.page.insertNewline(nil)
        bench.check()
        #expect(bench.current.blocks.map(\.kind) == [.heading, .paragraph, .heading, .paragraph])
        #expect(bench.current.blocks.map(\.header.level) == [1, nil, 2, nil])
    }

    /// The styles behind Aa are items of the Format menu that no menu shows.
    @Test("An item outside the menu shows its state and does the same, and bold chosen before typing survives")
    func outsideTheMenu() throws {
        let bench = try Bench()
        bench.type("Low water")
        let heading = item(try element(.heading, 1), #selector(TextStyling.setTextElement(_:)))
        let bold = item(0, #selector(TextStyling.toggleBold(_:)))
        #expect(bench.editor.update(heading) && heading.state == .off)
        bench.select(4, 5)
        bench.editor.choose(heading)
        bench.check()
        #expect(bench.editor.update(heading) && heading.state == .on)
        #expect(bench.current.blocks.map(\.kind) == [.heading])
        #expect(bench.page.selectedRange() == NSRange(location: 4, length: 5))

        bench.select(9, 0)
        bench.editor.choose(bold)
        // Opening the styles again ends what was being typed.
        bench.editor.finishTyping()
        #expect(bench.editor.update(bold) && bold.state == .on)
        bench.type("!")
        bench.check()
        #expect(bench.editor.isOn(.strong))
    }

    @Test("A new scene never takes selected words away. They begin it.")
    func sceneFromSelection() throws {
        let bench = try Bench()
        bench.type("The lamp was out. The boat was gone.")
        let before = bench.session.project
        bench.select(18, 8)
        bench.editor.addSceneBreak()
        bench.check()
        #expect(bench.current.scenes.map { $0.blocks.map(\.plainText) } == [["The lamp was out. "], ["The boat was gone."]])
        #expect(bench.page.selectedRange() == NSRange(location: 19, length: 0))
        bench.session.undo()
        #expect(bench.session.project == before)
    }

    @Test("The place of the caret and of the selection is on the page, and seen, also for one longer than the window")
    func placeOfSelection() throws {
        let project = try InventedText.novel()
        let bench = try Bench(project, section: project.sections.values.first { $0.title == "The crossing" }?.id)
        func place() -> NSRect {
            let place = bench.editor.showSelection()
            #expect(place.area === bench.page)
            #expect(place.area.visibleRect.insetBy(dx: -1, dy: -1).contains(place.rect), "\(place.rect)")
            return place.rect
        }
        bench.select(4, 0)
        let caret = place()
        bench.select(4, 6)
        let words = place()
        #expect(abs(words.minY - caret.minY) < 6 && words.width > 10 && caret.width < 3)
        // A popover takes an empty place for the whole page.
        #expect(!caret.isEmpty)
        bench.select(bench.current.length - 2, 0)
        #expect(place().minY > caret.minY)
        bench.page.selectAll(nil)
        #expect(place().height > 0)
    }

    @Test("Whoever shows the styles hears of bold chosen for the next letter")
    func boldForTheNextLetter() throws {
        let bench = try Bench()
        var heard = 0
        bench.editor.onNextMarks = { heard += 1 }
        bench.page.toggleBold(nil)
        #expect(heard == 1 && bench.editor.isOn(.strong))
        bench.type("a")
        #expect(bench.editor.isOn(.strong))
        bench.check()
    }

    @Test("The app's own items stand below Paste in the menu of a right click")
    func rightClick() throws {
        let bench = try Bench(), menu = NSMenu()
        for (title, action) in [("Cut", #selector(NSText.cut(_:))), ("Paste", #selector(NSText.paste(_:))), ("Font", nil)] {
            menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        }
        bench.editor.pageMenuItems = { [NSMenuItem(title: "Ours", action: nil, keyEquivalent: "")] }
        let event = try #require(NSEvent.mouseEvent(
            with: .rightMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
            eventNumber: 0, clickCount: 1, pressure: 1
        ))
        #expect(bench.editor.textView(bench.page, menu: menu, for: event, at: 0)?.items.map(\.title) == ["Cut", "Paste", "", "Ours", "Font"])
        bench.editor.firstMenuItems = { [NSMenuItem(title: "First", action: nil, keyEquivalent: "")] }
        bench.editor.pageMenuItems = { [] }
        #expect(bench.editor.textView(bench.page, menu: menu, for: event, at: 0)?.items.map(\.title) == ["First", "", "Cut", "Paste", "", "Ours", "Font"])
    }

    @Test("Every style of every form has a sample that fits in a list")
    func samples() throws {
        let look = PageLook(size: 15)
        for form in ProjectForm.all {
            for element in form.elements {
                let sample = look.sample(of: element, in: LanguageTag(name: "en"))
                // A scene heading or a name shows its capitals here as well.
                #expect(sample.text.string.localizedCaseInsensitiveContains(element.title))
                #expect(sample.text.size().width + sample.indent < 170, "\(element.title)")
                #expect(sample.text.size().height < 40, "\(element.title)")
            }
        }
    }

    @Test("Return in verse makes a new line of verse, and only the last line has a gap below it")
    func verse() throws {
        let bench = try Bench()
        bench.type("The rain has one idea")
        bench.editor.setElement(try element(.verse))
        bench.page.insertNewline(nil)
        bench.type("and says it to the roof.")
        bench.page.insertNewline(nil)
        bench.editor.setElement(try element(.paragraph))
        bench.type("Nobody answered.")
        bench.check()
        #expect(bench.current.blocks.map(\.kind) == [.verse, .verse, .paragraph])
        func gap(_ position: Int) -> CGFloat {
            (bench.editor.storage.attribute(.paragraphStyle, at: position, effectiveRange: nil) as? NSParagraphStyle)?.paragraphSpacing ?? -1
        }
        #expect(gap(0) == 0)
        #expect(gap(30) > 0)
    }

    @Test("A style goes to every paragraph the selection touches, is one undo, and keeps the selection")
    func selection() throws {
        let project = try InventedText.novel()
        let bench = try Bench(project, section: project.sections.values.first { $0.title == "The crossing" }?.id)
        let first = bench.current.blocks[0], second = bench.current.blocks[1]
        bench.select(5, first.length + 1 + 10 - 5)
        let selected = bench.page.selectedRange(), quote = try element(.quote)
        bench.editor.setElement(quote)
        bench.check()
        #expect(bench.current.blocks.prefix(3).map(\.kind) == [.quote, .quote, .paragraph])
        #expect(bench.page.selectedRange() == selected)
        #expect(bench.editor.state(of: quote) == .on)
        #expect(bench.session.undoName == "Quote")
        // Up to the very beginning of the next paragraph does not touch that one.
        bench.select(0, first.length + 1 + second.length + 1)
        #expect(bench.editor.state(of: quote) == .on)
        bench.page.selectAll(nil)
        #expect(bench.editor.state(of: quote) == .mixed)
        bench.session.undo()
        bench.check()
        #expect(bench.session.project == project)
        #expect(bench.page.selectedRange() == selected)
    }

    @Test("Every element of every form has a name, and no two in one form look or sound the same", arguments: ProjectForm.all)
    func names(_ form: ProjectForm) {
        #expect(Set(form.elements.map(\.title)).count == form.elements.count)
        let look = PageLook()
        let looks = form.elements.filter { ![.action, .letter].contains($0.kind) }.map { element in
            look.attributes(BlockHeader(id: BlockID(UUID()), kind: element.kind, level: element.level), .none, startsScene: false) as NSDictionary
        }
        #expect(Set(looks).count == looks.count)
    }

    @Test("A letter has one line down its side, however many paragraphs it has")
    func letter() throws {
        let bench = try Bench()
        let letter = try element(.letter)
        bench.type("Before.")
        bench.page.insertNewline(nil)
        bench.editor.setElement(letter)
        bench.type("Do not come.")
        bench.page.insertNewline(nil)
        bench.type("The chair is taken.")
        #expect(bench.current.blocks.map(\.kind) == [.paragraph, .letter, .letter])
        #expect(bench.editor.letters == [8..<41])
        bench.page.insertNewline(nil)
        bench.editor.setElement(try element(.paragraph))
        #expect(bench.editor.letters == [8..<41])
        bench.check()
    }

    // MARK: Scene breaks

    @Test("Three asterisks and Return make a scene break, and one undo brings them back")
    func asterisks() throws {
        let bench = try Bench()
        bench.type("First.")
        bench.page.insertNewline(nil)
        for _ in 0..<3 { bench.type("*") }
        let typed = bench.session.project
        bench.page.insertNewline(nil)
        bench.check()
        #expect(bench.current.scenes.map(\.words) == ["First.", ""])
        #expect(bench.page.selectedRange().location == 7)
        bench.type("Second.")
        bench.check()
        #expect(bench.text == "First.\nSecond.\n")
        bench.session.undo()
        #expect(bench.session.undoName == "New scene")
        bench.session.undo()
        bench.check()
        #expect(bench.session.project == typed)
        #expect(bench.page.selectedRange().location == 10)
    }

    @Test("Between two paragraphs, the text below becomes the new scene")
    func asterisksBetween() throws {
        let bench = try Bench()
        bench.type("Above.\nBelow.")
        bench.select(6)
        bench.page.insertNewline(nil)
        bench.type("***")
        bench.page.insertNewline(nil)
        bench.type("Here.")
        bench.check()
        #expect(bench.current.scenes.map(\.words) == ["Above.", "Here.\nBelow."])
    }

    @Test("Asterisks among words, or with the caret elsewhere, stay asterisks")
    func otherAsterisks() throws {
        for (words, caret) in [("**", 2), ("****", 4), ("a ***", 5), ("***", 1), ("***", 0)] {
            let bench = try Bench()
            bench.type(words)
            bench.select(caret)
            bench.page.insertNewline(nil)
            bench.check()
            #expect(bench.current.scenes.count == 1, "\(words) at \(caret)")
            #expect(bench.text.filter { $0 == "*" }.count == words.filter { $0 == "*" }.count)
        }
    }

    // MARK: Languages

    @Test("Words are marked as another language, and marking them as the usual one takes it off")
    func language() throws {
        let bench = try Bench()
        bench.type("She said bonne nuit and left.")
        bench.select(9, 10)
        bench.page.setTextLanguage(item(LanguageTag(name: "fr"), #selector(WritingView.setTextLanguage(_:))))
        bench.check()
        #expect(bench.current.blocks[0].inlines[1] == .text("bonne nuit", Marks(language: "fr")))
        #expect(bench.editor.state(of: "fr") == .on)
        #expect(bench.editor.state(of: "en") == .off)
        bench.page.selectAll(nil)
        #expect(bench.editor.state(of: "fr") == .mixed)
        #expect(bench.editor.state(of: "en") == .mixed)
        bench.editor.setLanguage("en")
        bench.check()
        #expect(bench.current.blocks[0].inlines == [.text("She said bonne nuit and left.", .none)])
    }

    @Test("A language chosen without a selection is that of the words typed next")
    func nextLanguage() throws {
        let bench = try Bench()
        bench.type("Then ")
        bench.editor.setLanguage("fr")
        #expect(bench.editor.state(of: "fr") == .on)
        bench.page.toggleItalic(nil)
        for letter in "adieu" { bench.type(String(letter)) }
        bench.editor.setLanguage("en")
        bench.page.toggleItalic(nil)
        bench.type(", he said")
        bench.check()
        #expect(bench.current.blocks[0].inlines == [
            .text("Then ", .none), .text("adieu", Marks(styles: [.emphasis], language: "fr")), .text(", he said", .none),
        ])
    }

    @Test("Words in another language are not judged by the spelling of this one")
    func spelling() throws {
        let bench = try Bench()
        bench.type("Teh lampe zzxq")
        bench.select(4, 10)
        // A language no spelling checker knows, so what is left is only what the page decides.
        bench.editor.setLanguage("tlh")
        let results = [NSRange(location: 0, length: 3), NSRange(location: 4, length: 5)].map(NSTextCheckingResult.spellCheckingResult(range:))
        let kept = bench.editor.textView(
            bench.page, didCheckTextIn: NSRange(location: 0, length: 14), types: NSTextCheckingResult.CheckingType.spelling.rawValue,
            results: results, orthography: NSOrthography(dominantScript: "Latn", languageMap: [:]), wordCount: 3
        )
        #expect(kept.map(\.range) == [NSRange(location: 0, length: 3)])
        #expect(SectionEditor.spelling(of: "pt-BR", among: ["en", "pt_PT", "pt_BR"]) == "pt_BR")
        #expect(SectionEditor.spelling(of: "pt", among: ["en", "pt_PT"]) == "pt_PT")
        #expect(SectionEditor.spelling(of: "tlh", among: ["en"]) == nil)
    }

    @Test("Languages in use come first, and none is listed twice")
    func choices() throws {
        var project = try InventedText.novel(), ids = IdentityMaker(InventedText.Dice(5))
        let chapter = try project.addSection(role: .chapter, ids: &ids)
        try project.type("Noapte bună", replacing: 0..<0, in: chapter, ids: &ids)
        try project.setLanguage("ro", 0..<11, in: chapter)
        let choices = LanguageChoices(project, in: chapter, preferred: ["en-GB", "ro", "fr-FR"], checked: ["en", "en_AU", "fr", "fr_CA", "ro", "de"])
        #expect(choices.usual == "en")
        #expect(choices.likely == ["ro", "fr"])
        #expect(Set(choices.others) == ["de", "fr-CA"])
    }

    // MARK: Things that go

    @Test("When the section on the page is deleted, the page shows its neighbour, and undo returns to it")
    func deletedSection() throws {
        let project = try InventedText.novel()
        let chapters = project.outline[.body][0].children.map(\.section)
        let bench = try Bench(project, section: chapters[1])
        bench.select(8)
        let row = try #require(Contents(project).item(.section(chapters[1])))
        try bench.session.delete(row, at: bench.editor.selection)
        #expect(bench.editor.section == chapters[2])
        bench.check()
        bench.session.undo()
        #expect(bench.editor.section == chapters[1])
        #expect(bench.page.selectedRange().location == 8)
        bench.check()
    }
}
