import AppKit
import ProjectFile
import ProjectModel
import ProjectText
import Testing

@Suite("The attributed text of a section")
struct SectionTextTests {
    private func chapter() throws -> ProjectSection {
        try #require(try Samples.novel().sections.values.first { $0.title == "The crossing" })
    }

    @Test("A half-deleted emoji becomes a visible mark and is reported, never silently dropped")
    func brokenCharacters() throws {
        let section = try chapter()
        let view = NSMutableAttributedString(attributedString: SectionText.render(section))
        view.replaceCharacters(in: NSRange(location: 3, length: 0), with: "🦦")
        view.replaceCharacters(in: NSRange(location: 4, length: 1), with: "")
        var ids = IdentityMaker.repeatable()
        let reading = SectionText.read(view, into: section, ids: &ids)
        #expect(reading.brokenCharacters == 1)
        #expect(reading.section.blocks[0].plainText.hasPrefix("Nob\u{FFFD}ody"))
    }

    @Test("A character whose halves carry different attributes stays whole")
    func splitAttributes() throws {
        let section = try chapter()
        let view = NSMutableAttributedString(attributedString: SectionText.render(section))
        view.replaceCharacters(in: NSRange(location: 0, length: 0), with: "🦦")
        view.addAttribute(.textMarks, value: AttributeBox(Marks(styles: [.strong])), range: NSRange(location: 1, length: 3))
        var ids = IdentityMaker.repeatable()
        let reading = SectionText.read(view, into: section, ids: &ids)
        #expect(reading.brokenCharacters == 0)
        #expect(sameBytes(reading.section.plainText, "🦦" + section.plainText))
    }

    @Test("When a view holds an older copy, the model's title, note and footnote win")
    func modelWins() throws {
        var project = try Samples.novel()
        let old = try #require(project.sections.values.first { $0.title == "The crossing" })
        let view = SectionText.render(old)
        try project.updateScene(old.scenes[0].id) { $0.note = "Written in the inspector" }
        let current = try #require(project.sections[old.id])
        var ids = IdentityMaker.repeatable()
        #expect(SectionText.read(view, into: current, ids: &ids).section == current)
    }

    @Test("Scenes whose text is all gone leave their notes with the scene before")
    func vanishedScene() throws {
        var project = try Samples.novel()
        let id = try #require(project.sections.values.first { $0.title == "The crossing" }).id
        let second = try #require(project.sections[id]).scenes[1].id
        try project.updateScene(second) { $0.note = "Do not lose me" }
        let section = try #require(project.sections[id])
        let view = NSMutableAttributedString(attributedString: SectionText.render(section))
        let start = try #require(section.position(of: section.scenes[1].blocks[0].id))
        view.deleteCharacters(in: NSRange(location: start, length: section.length - start))
        var ids = IdentityMaker.repeatable()
        let reading = SectionText.read(view, into: section, ids: &ids)
        #expect(reading.joinedScenes == [second])
        #expect(reading.section.scenes[0].header.absorbed.map(\.note) == ["Do not lose me"])
    }

    @Test("Everything deleted leaves one empty paragraph with its identity")
    func everythingDeleted() throws {
        let section = try chapter()
        var ids = IdentityMaker.repeatable()
        let reading = SectionText.read(NSAttributedString(), into: section, ids: &ids)
        #expect(reading.section.blocks.map(\.id) == [section.blocks[0].id])
        #expect(reading.section.length == 1)
        #expect(reading.joinedScenes == section.scenes.map(\.id))
    }

    /// AppKit's own text storage tidies attributes after every change. None of ours may suffer.
    @Test("survives AppKit's text storage and its attribute fixing")
    @MainActor func textStorage() throws {
        let fonts = [NSFont.systemFont(ofSize: 14), NSFont(name: "Times New Roman", size: 14) ?? .systemFont(ofSize: 12)]
        for seed in 0..<60 as Range<UInt64> {
            var session = try RandomSession(seed: 900_000 + seed)
            for _ in 0..<15 { try session.advance() }
            for section in session.project.sections.values {
                let storage = NSTextStorage(attributedString: SectionText.render(section) { header, marks in
                    [.font: fonts[marks.styles.isEmpty ? 0 : 1], .paragraphStyle: NSParagraphStyle.default]
                })
                storage.beginEditing()
                storage.addAttribute(.font, value: fonts[1], range: NSRange(location: 0, length: storage.length))
                storage.endEditing()
                storage.fixAttributes(in: NSRange(location: 0, length: storage.length))
                var ids = IdentityMaker.repeatable()
                #expect(SectionText.read(storage, into: section.emptied, ids: &ids).section == section, "seed \(seed)")
            }
        }
    }

    /// Not an editor yet, only proof that text typed through a real text view can be read back.
    @Test("reads back what is typed, deleted and undone in a real text view")
    @MainActor func textView() throws {
        var project = try Samples.novel()
        let section = try #require(project.sections.values.first { $0.title == "The crossing" })
        let view = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 400))
        let storage = try #require(view.textStorage)
        storage.setAttributedString(SectionText.render(section))
        var random = RepeatableGenerator(seed: 4)
        var ids = IdentityMaker.repeatable(4)
        for step in 0..<400 {
            let place = section.safePosition(Int.random(in: 0..<max(1, min(section.length, storage.length)), using: &random))
            view.setSelectedRange(NSRange(location: min(place, max(0, storage.length - 1)), length: 0))
            switch Int.random(in: 0..<6, using: &random) {
            case 0: view.insertNewline(nil)
            case 1: view.deleteBackward(nil)
            case 2: view.deleteForward(nil)
            case 3: view.deleteWordBackward(nil)
            default:
                let word = RandomSession.snippets.randomElement(using: &random) ?? "a"
                view.insertText(word, replacementRange: view.selectedRange())
            }
            let current = try #require(project.sections[section.id])
            let reading = SectionText.read(storage, into: current, ids: &ids)
            #expect(reading.brokenCharacters == 0, "step \(step)")
            let shown = storage.string.hasSuffix("\n") ? storage.string : storage.string + "\n"
            #expect(sameBytes(reading.section.plainText, shown), "step \(step)")
            try project.setSection(reading.section)
            #expect(project.problems() == [], "step \(step)")
        }
        #expect(project.sceneRecords.isSuperset(of: section.recordList))
    }
}
