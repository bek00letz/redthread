import AppKit
import InventedText
import ProjectModel
import ProjectSession
import Testing
@testable import ProjectEditor

@Suite("Footnotes, pictures and what a newer version made", .serialized) @MainActor
struct PageElementTests {
    private let sample: InventedText.Illustrated
    private let bench: Bench

    init() throws {
        sample = try InventedText.notesAndPictures()
        bench = try Bench(sample.project, section: sample.project.outline.all[1])
    }

    private func elements() -> [(position: Int, element: PageElement)] {
        var found: [(Int, PageElement)] = []
        bench.editor.storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: bench.editor.storage.length)) { value, range, _ in
            if let element = value as? PageElement { found.append((range.location, element)) }
        }
        return found
    }

    private var labels: [String] { elements().map(\.element.content.label) }

    private func position(_ prefix: String) throws -> Int {
        try #require(elements().first { $0.element.content.label.hasPrefix(prefix) }).position
    }

    /// What VoiceOver finds beside the text, without the title.
    private var spokenLabels: [String] {
        OwnThing.all(on: bench.page).compactMap { $0.says(.description) as? String }
    }

    /// Waits for a picture that is read away from the main thread.
    private func until(_ isReady: () -> Bool) async throws {
        try await wait(for: "the picture", until: isReady)
    }

    @Test("Each stand-in on the page can be seen and is spoken, and footnotes are counted through the book")
    func seen() throws {
        bench.check()
        #expect(elements().count == bench.text.count { $0 == "\u{FFFC}" })
        #expect(labels == [
            "Footnote 2, By whom, nobody has ever said.",
            "Picture, A small boat on a calm sea under a low sun, The crossing, as it was remembered.",
            "Footnote 3, They no longer met in the middle, which is how he knew it had been opened.",
            "Picture, The second drawing",
            "Made with a newer version. It is kept as it is.",
        ])
        #expect(spokenLabels == labels, "Each once, in the order of the text")
        for (position, element) in elements() {
            let frame = bench.page.frame(of: position)
            #expect(frame.width > 4 && frame.height > 4, "\(element.content.label)")
        }
    }

    @Test("Deleting one is like deleting a letter, the numbers follow, and undo brings it back whole")
    func deleting() throws {
        let before = bench.current
        let note = try position("Footnote 2")
        bench.select(note + 1)
        bench.page.deleteBackward(nil)
        bench.check()
        #expect(labels.first { $0.hasPrefix("Footnote") }?.hasPrefix("Footnote 2, They") == true)
        bench.session.undo()
        bench.check()
        #expect(bench.current == before)
        bench.select(try position("Picture, A small"), 1)
        bench.type("x")
        bench.check()
        bench.session.undo()
        bench.check()
        #expect(bench.current == before)
    }

    @Test("A footnote deleted in an earlier chapter changes the numbers here")
    func numbers() throws {
        let first = sample.project.outline.all[0]
        try bench.session.change("Delete") { project, ids in
            let length = project.sections[first]!.length
            try project.type("", replacing: 0..<(length - 1), in: first, ids: &ids)
            return nil
        }
        bench.check()
        #expect(labels.filter { $0.hasPrefix("Footnote") }.map { $0.prefix(10) } == ["Footnote 1", "Footnote 2"])
    }

    @Test("A copy inside the project keeps its words, and the original stays itself")
    func copying() throws {
        let note = try position("Footnote 2"), old = bench.current
        bench.select(note, 1)
        bench.board.clearContents()
        for type in bench.editor.clipboard.written { _ = bench.page.writeSelection(to: bench.board, type: type) }
        bench.select(0)
        #expect(bench.page.readSelection(from: bench.board, type: bench.editor.clipboard.type))
        bench.check()
        #expect(labels.prefix(2) == ["Footnote 2, By whom, nobody has ever said.", "Footnote 3, By whom, nobody has ever said."])
        #expect(bench.session.project.problems() == [])
        #expect(bench.current.length == old.length + 1)
    }

    @Test("Typing beside one makes ordinary letters")
    func typingBeside() throws {
        for prefix in ["Footnote 2", "Picture, A small", "Made with"] {
            let place = try position(prefix)
            bench.select(place + 1)
            bench.type("a")
            bench.check(prefix)
            bench.select(place)
            bench.type("b")
            bench.check(prefix)
        }
        #expect(elements().count == 5)
    }

    // MARK: The words of a footnote

    private func openNote() throws -> NoteEditor {
        bench.select(try position("Footnote 2"), 1)
        bench.page.insertNewline(nil)
        return try #require(bench.editor.note)
    }

    private func words(of note: NoteEditor) -> String {
        bench.current.footnote(note.note)?.note.content.map(\.plainText).joined(separator: "\n") ?? ""
    }

    @Test("Every step of composing in a footnote is in the project at once, as one undo, however the note closes", arguments: [false, true])
    func noteComposing(isLeft: Bool) throws {
        let note = try openNote(), before = words(of: note), steps = bench.session.history.past.count
        let end = note.page.string.utf16.count - 1
        note.page.setSelectedRange(NSRange(location: end, length: 0))
        for step in ["か", "かn", "かん"] {
            note.page.setMarkedText(step, selectedRange: NSRange(location: (step as NSString).length, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
            #expect(words(of: note) == before + step)
            #expect(note.page.hasMarkedText(), "The input method goes on")
        }
        if isLeft {
            let section = bench.editor.section
            bench.editor.show(try #require(bench.session.project.outline.all.first { $0 != section }))
            bench.editor.show(section)
            #expect(words(of: note) == before + "かん")
        } else {
            note.page.insertText("漢", replacementRange: NSRange(location: NSNotFound, length: 0))
            #expect(words(of: note) == before + "漢" && !note.page.hasMarkedText())
            #expect(bench.session.history.past.count == steps + 1)
            bench.session.undo()
            #expect(words(of: note) == before && note.page.string == before + "\n")
        }
        note.close()
    }

    @Test("Return opens a selected footnote and changes nothing")
    func opening() throws {
        let before = bench.current
        let note = try openNote()
        #expect(note.page.string == "By whom, nobody has ever said.\n")
        #expect(bench.current == before)
    }

    @Test("Words typed in a footnote are one undo, and the page and VoiceOver hear of them")
    func editing() throws {
        let before = bench.session.project
        let note = try openNote()
        for letter in " Yet." { note.page.insertText(String(letter), replacementRange: NSRange(location: NSNotFound, length: 0)) }
        bench.check()
        #expect(labels.first == "Footnote 2, By whom, nobody has ever said. Yet.")
        #expect(note.page.string == "By whom, nobody has ever said. Yet.\n")
        bench.session.undo()
        #expect(bench.session.project == before)
        #expect(note.page.string == "By whom, nobody has ever said.\n")
        bench.session.redo()
        #expect(note.page.string == "By whom, nobody has ever said. Yet.\n")
        bench.check()
    }

    @Test("A closed footnote is gone, and the page has the keyboard again only if it was left with a key", arguments: [true, false])
    func closing(isByKey: Bool) throws {
        weak var closed: NoteEditor?
        try autoreleasepool {
            let note = try openNote()
            closed = note
            bench.window.makeFirstResponder(nil)
            if isByKey { note.page.doCommand(by: #selector(NSResponder.cancelOperation(_:))) }
            // AppKit only says these for a window on a screen.
            let popover = try #require(note.panel.popover)
            note.panel.popoverWillClose(Notification(name: NSPopover.willCloseNotification, object: popover))
            #expect(bench.editor.note == nil)
            note.panel.popoverDidClose(Notification(name: NSPopover.didCloseNotification, object: popover))
        }
        #expect(bench.editor.note == nil)
        #expect(closed == nil)
        #expect((bench.window.firstResponder === bench.page) == isByKey)
        // Behind the number, so the next letter doesn't replace the footnote.
        #expect(bench.page.selectedRange() == NSRange(location: try position("Footnote 2") + 1, length: 0))
        let count = elements().count
        bench.type("x")
        #expect(elements().count == count)
    }

    @Test("A footnote takes several paragraphs, italic, and rich text from elsewhere")
    func richNote() throws {
        let note = try openNote()
        note.page.insertNewline(nil)
        note.page.insertText("Ask again.", replacementRange: NSRange(location: NSNotFound, length: 0))
        note.page.setSelectedRange(NSRange(location: 0, length: 2))
        note.toggle(.emphasis)
        bench.check()
        let place = try #require(sample.project.sections[bench.editor.section]?.blocks[0].inlines.compactMap {
            if case .footnote(let note) = $0 { note.id } else { nil }
        }.first)
        let content = try #require(bench.current.footnote(place)?.note.content)
        #expect(content.map(\.plainText) == ["By whom, nobody has ever said.", "Ask again."])
        #expect(content[0].inlines.first == .text("By", Marks(styles: [.emphasis])))
        #expect(note.isOn(.emphasis))
        #expect(!note.page.string.contains("\u{FFFC}"))
    }

    // MARK: Pictures

    @Test("A picture is read in the background, fits the column, and the line in view stays where it is")
    func pictures() async throws {
        let shelf = try #require(bench.editor.pictures), data = sample.pictures[0]
        let place = try position("Picture, A small")
        guard case .picture(let picture) = elements()[1].element.content else { return #expect(Bool(false)) }
        shelf.read { { name in
            guard name == picture.asset else { throw CocoaError(.fileNoSuchFile) }
            return data
        } }
        shelf.keep([])
        _ = shelf.state(of: picture.asset)
        let top = bench.page.visibleRect.minY
        try await until { shelf.size(of: picture.asset) != nil }
        #expect(shelf.size(of: picture.asset) == NSSize(width: 1200, height: 640))
        bench.window.layoutIfNeeded()
        let frame = bench.page.frame(of: place), column = try #require(bench.page.textContainer).size.width
        #expect(frame.width <= column + 1)
        // As high as the picture at that width, and its caption.
        #expect(frame.height > column * 640 / 1200)
        #expect(bench.page.visibleRect.minY == top)
        bench.check()
    }

    @Test("A picture that can't be read says so and is not lost")
    func missingPicture() async throws {
        let shelf = try #require(bench.editor.pictures), before = bench.current
        guard case .picture(let picture) = elements()[3].element.content else { return #expect(Bool(false)) }
        _ = shelf.state(of: picture.asset)
        try await until { shelf.isUnreadable(picture.asset) }
        #expect(bench.page.frame(of: elements()[3].position).height < 80, "It says so in a strip")
        #expect(bench.current == before)
        bench.check()
    }

    @Test("A picture that was removed for good says so with its caption, and one that is only missing never does")
    func removedPicture() async throws {
        let shelf = try #require(bench.editor.pictures), before = bench.current
        guard case .picture(let removed) = elements()[1].element.content,
              case .picture(let missing) = elements()[3].element.content else { return #expect(Bool(false), "There are two pictures") }
        shelf.isRemoved = { $0 == removed.asset }
        guard case .removed = shelf.state(of: removed.asset) else { return #expect(Bool(false), "It is known as removed") }
        _ = shelf.state(of: missing.asset)
        try await until { shelf.isUnreadable(missing.asset) }
        #expect(shelf.hasNothingToShow(removed.asset) && !shelf.isUnreadable(removed.asset))
        let spoken = spokenLabels
        #expect(spoken.filter { $0.hasPrefix("This picture was removed. Picture, A small boat") }.count == 1)
        #expect(spoken.contains("Picture, The second drawing"))
        #expect(bench.current == before)
    }

    @Test("A picture is never enlarged, and a high one stays on one page")
    func fitting() {
        #expect(ElementCell.fit(NSSize(width: 100, height: 50), 600) == NSSize(width: 100, height: 50))
        #expect(ElementCell.fit(NSSize(width: 1200, height: 600), 600) == NSSize(width: 600, height: 300))
        #expect(ElementCell.fit(NSSize(width: 600, height: 6000), 600).height <= 780)
    }
}
