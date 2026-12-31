import AppKit
import InventedText
import ProjectFile
import ProjectModel
import ProjectSession
import Testing
@testable import ProjectEditor

@Suite("An older version on the page", .serialized) @MainActor
struct ChangeMarksTests {
    private func window(_ editor: SectionEditor) -> NSWindow {
        let window = NSWindow.forTest(NSSize(width: 760, height: 300))
        window.contentViewController = editor
        window.setContentSize(NSSize(width: 760, height: 300))
        window.layoutIfNeeded()
        return window
    }

    private func looking(at project: Project, _ section: SectionID? = nil, besides owner: ProjectSession? = nil) -> SectionEditor {
        let folders = WorkFolders(root: URL.temporaryDirectory.appending(path: "looking-\(UUID().uuidString)"), fileExtension: "project")
        return SectionEditor(
            session: ProjectSession(lookingAt: project, folders: folders, besides: owner), section: section ?? project.outline.all[0],
            clipboard: Clipboard(type: "test.fragment")
        )
    }

    private func elements(_ editor: SectionEditor) -> [(position: Int, element: PageElement)] {
        var found: [(Int, PageElement)] = []
        editor.storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: editor.storage.length)) { value, range, _ in
            if let element = value as? PageElement { found.append((range.location, element)) }
        }
        return found
    }

    /// The word at the top of the window.
    private func top(_ editor: SectionEditor) -> WritingPlace.Spot? { editor.place.top }

    @Test("Marks come and go without a change to the project, and the line that is read stays")
    func toggle() throws {
        let old = try InventedText.long(chapters: 1, wordsPerChapter: 1500), id = old.outline.all[0]
        var new = old, ids = IdentityMaker()
        let blocks = try #require(old.sections[id]).blocks
        for block in blocks.prefix(6) {
            let start = try #require(new.sections[id]?.position(of: block.id))
            try new.type("Not that anyone had asked. ", replacing: start..<start, in: id, ids: &ids)
        }
        let marked = try #require(MarkedSection(from: old.sections[id], to: new.sections[id]))
        let editor = looking(at: old), window = window(editor)
        defer { window.close() }
        #expect(!editor.page.isEditable && editor.storage.string == old.sections[id]?.plainText)

        let middle = blocks[blocks.count / 2].id, spot = WritingPlace.Spot(block: middle, offset: 0)
        editor.show(id, at: WritingPlace(section: id, caret: spot, top: spot, topDistance: 20))
        let before = editor.place
        let line = try #require(before.top)

        editor.show(marked)
        #expect(editor.storage.string == marked.section.plainText)
        #expect(top(editor) == line && abs(editor.place.topDistance - before.topDistance) < 1)
        let stretch = try #require(marked.stretches.first)
        #expect(stretch.mark == .added)
        #expect(!editor.page.pieces(of: stretch, editor.look).isEmpty, "The added words are marked")
        // The marks are no part of the words, so nothing that is copied carries them.
        #expect(editor.storage.attribute(.backgroundColor, at: stretch.range.lowerBound, effectiveRange: nil) == nil)

        editor.show(nil)
        #expect(editor.storage.string == old.sections[id]?.plainText)
        #expect(top(editor) == line && abs(editor.place.topDistance - before.topDistance) < 1)
        #expect(editor.session.project == old && !editor.session.hasUnsavedChanges)
    }

    @Test("What was cut and added is said aloud")
    func spoken() throws {
        let old = try InventedText.novel(), id = try #require(old.sections.values.first { $0.title == "The crossing" }).id
        var new = old, ids = IdentityMaker()
        let text = try #require(new.sections[id]).plainText as NSString, range = text.range(of: "wet to the knee")
        try new.type("soaked", replacing: range.location..<range.upperBound, in: id, ids: &ids)
        let editor = looking(at: old), window = window(editor)
        defer { window.close() }
        editor.show(try #require(MarkedSection(from: old.sections[id], to: new.sections[id])))
        editor.show(id)
        let spoken = try #require(editor.page.accessibilityAttributedString(for: NSRange(location: 0, length: editor.storage.length)))
        var said: [String] = []
        spoken.enumerateAttribute(.accessibilityAnnotationTextAttribute, in: NSRange(location: 0, length: spoken.length)) { value, range, _ in
            guard let notes = value as? [[NSAccessibility.AnnotationAttributeKey: Any]], let word = notes.first?[.label] as? String else { return }
            said.append("\(word): \((spoken.string as NSString).substring(with: range))")
        }
        #expect(said.prefix(2) == ["cut: wet to the knee", "added: soaked"])
        // Beside them only the dots before the two other scenes, which are drawn like the marks.
        #expect(said.count == 4 && said.dropFirst(2).allSatisfy { $0.hasPrefix("new scene: ") })
        #expect(editor.showChange(after: true))
        #expect(!editor.showChange(after: true) || editor.page.selectedRange().location > range.location)
    }

    @Test("Nothing can be written while looking")
    func readOnly() throws {
        let old = try InventedText.novel(), editor = looking(at: old), window = window(editor)
        defer { window.close() }
        #expect(throws: (any Error).self) { try editor.session.change("Typing") { project, _ in project.title = "Other"; return nil } }
        #expect(editor.session.project == old)
    }

    @Test("Footnotes, pictures and quotes look as they do while writing")
    func sameLooks() throws {
        for project in [try InventedText.notesAndPictures().project, try InventedText.quotes(), try InventedText.styles()] {
            for id in project.outline.all where project.sections[id] != nil {
                let bench = try Bench(project, section: id), editor = looking(at: project, id), window = window(editor)
                defer { window.close() }
                #expect(editor.storage.looks(like: bench.editor.storage))
                #expect(editor.quoteMarks == bench.editor.quoteMarks && editor.sceneStarts == bench.editor.sceneStarts)
                #expect(editor.letters == bench.editor.letters)
            }
        }
    }

    @Test("The pictures of an older version come from the file of the project")
    func pictures() async throws {
        let sample = try InventedText.notesAndPictures(), root = URL.temporaryDirectory.appending(path: "pictures-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let folders = WorkFolders(root: root, fileExtension: "project"), url = root.appending(path: "Book.project", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var package = ProjectPackage(project: sample.project)
        for data in sample.pictures { _ = try package.addPicture(data, fileExtension: "png") }
        try package.save(to: url)
        let owner = ProjectSession(try OpenedProject.open(url, folders: folders))
        let editor = looking(at: sample.project, sample.project.outline.all[1], besides: owner), window = window(editor)
        defer { window.close() }
        let shelf = try #require(editor.pictures)
        guard case .picture(let picture)? = elements(editor).map(\.element.content).first(where: { $0.label.hasPrefix("Picture, A small") })
        else { return #expect(Bool(false), "The picture is on the page") }
        _ = shelf.state(of: picture.asset)
        try await wait(for: "the picture") { shelf.size(of: picture.asset) != nil || shelf.isUnreadable(picture.asset) }
        #expect(shelf.size(of: picture.asset) == NSSize(width: 1200, height: 640))
        await owner.close()
    }

    @Test("A footnote whose words changed is there twice, each opens its own words, and none can be changed")
    func notes() throws {
        let old = try InventedText.notesAndPictures().project, id = old.outline.all[1]
        var new = old, ids = IdentityMaker()
        let note = try #require(old.sections[id]?.blocks[0].inlines.compactMap { if case .footnote(let note) = $0 { note } else { nil } }.first)
        try new.setFootnote(note.id, to: [TextBlock(id: ids.make(), text: "By the harbour master.")], in: id)
        let marked = try #require(MarkedSection(from: old.sections[id], to: new.sections[id]))
        #expect(marked.stretches.map(\.mark) == [.cut, .added])
        let editor = looking(at: old, id), window = window(editor)
        defer { window.close() }
        editor.show(marked)
        #expect(editor.session.project.problems() == [])
        for (stretch, words) in zip(marked.stretches, ["By whom, nobody has ever said.\n", "By the harbour master.\n"]) {
            #expect(editor.openNote(at: stretch.range.lowerBound))
            let open = try #require(editor.note)
            #expect(open.page.string == words && !open.page.isEditable)
            open.close()
        }
    }

    @Test("What is copied is what is selected, with both texts on the page")
    func copying() throws {
        let old = try InventedText.novel(), id = try #require(old.sections.values.first { $0.title == "The crossing" }).id
        var new = old, ids = IdentityMaker()
        try new.type("Not that anyone had asked. ", replacing: 0..<0, in: id, ids: &ids)
        let editor = looking(at: old, id), window = window(editor)
        defer { window.close() }
        editor.show(try #require(MarkedSection(from: old.sections[id], to: new.sections[id])))
        let range = NSRange(location: 40, length: 60), board = NSPasteboard(name: .init("looking-\(UUID().uuidString)"))
        editor.page.setSelectedRange(range)
        board.clearContents()
        #expect(editor.write(.string, to: board))
        #expect(board.string(forType: .string) == (editor.storage.string as NSString).substring(with: range))
    }

    @Test("Between cut and added words there is room but no character")
    func gap() throws {
        let old = try InventedText.novel(), id = try #require(old.sections.values.first { $0.title == "The crossing" }).id
        var new = old, ids = IdentityMaker()
        let range = (try #require(new.sections[id]).plainText as NSString).range(of: "knee")
        try new.type("soaked", replacing: range.location..<range.upperBound, in: id, ids: &ids)
        let marked = try #require(MarkedSection(from: old.sections[id], to: new.sections[id]))
        let editor = looking(at: old, id), window = window(editor)
        defer { window.close() }
        editor.show(marked)
        #expect(editor.storage.string == marked.section.plainText && editor.storage.string.contains("kneesoaked"))
        try expectRoom(editor, marked)
        #expect(editor.freshText.map { editor.storage.looks(like: $0) } == true, "Opening it again looks the same")
        editor.show(nil)
        #expect(editor.storage.attribute(.changeGap, at: range.upperBound - 1, effectiveRange: nil) == nil)
    }

    /// The second mark begins clear of the first, on the same line.
    private func expectRoom(_ editor: SectionEditor, _ marked: MarkedSection, _ line: SourceLocation = #_sourceLocation) throws {
        try #require(marked.stretches.map(\.mark) == [.cut, .added] && marked.joints.count == 1, sourceLocation: line)
        let joint = marked.joints[0], page = editor.page, first = page.frame(of: joint - 1), second = page.frame(of: joint)
        #expect(abs(first.midY - second.midY) < 1, "Both are on one line", sourceLocation: line)
        let gap = editor.storage.attribute(.changeGap, at: joint - 1, effectiveRange: nil) as? CGFloat
        #expect(gap == ChangeLook.gap(editor.look), sourceLocation: line)
        let added = try #require(page.pieces(of: marked.stretches[1], editor.look).first, sourceLocation: line)
        let cut = page.pieces(of: marked.stretches[0], editor.look).last?.frame.maxX ?? first.maxX - (gap ?? 0)
        #expect(added.frame.minX - cut >= ChangeLook.gap(editor.look) - 1, "There is room between the marks", sourceLocation: line)
    }

    @Test("The highlight is as high as the letters, the same on every line, and ends with the words")
    func highlight() throws {
        let old = try InventedText.novel(), id = try #require(old.sections.values.first { $0.title == "The crossing" }).id
        var new = old, ids = IdentityMaker()
        try new.type(String(repeating: "Not that anyone had asked. ", count: 12), replacing: 0..<0, in: id, ids: &ids)
        let marked = try #require(MarkedSection(from: old.sections[id], to: new.sections[id]))
        let editor = looking(at: old, id), window = window(editor)
        defer { window.close() }
        editor.show(marked)
        let pieces = editor.page.pieces(of: try #require(marked.stretches.first), editor.look), font = PageLook.font(editor.look.size)
        #expect(pieces.count > 2)
        #expect(Set(pieces.map(\.frame.height)) == [(font.ascender - font.descender).rounded()])
        for (piece, next) in zip(pieces, pieces.dropFirst()) { #expect(piece.frame.maxY < next.frame.minY, "The lines stay apart") }
        let edge = editor.page.textContainerOrigin.x + (editor.page.textContainer?.size.width ?? 0)
        #expect(pieces.allSatisfy { $0.frame.maxX <= edge + 1 })
    }

    @Test("A footnote that is still there has the number it has now, and a cut one keeps its old one")
    func numbers() throws {
        let old = try InventedText.notesAndPictures().project, id = old.outline.all[1]
        var new = old, ids = IdentityMaker()
        let note = try #require(old.sections[id]?.blocks[0].inlines.compactMap { if case .footnote(let note) = $0 { note } else { nil } }.first)
        try new.setFootnote(note.id, to: [TextBlock(id: ids.make(), text: "By the harbour master.")], in: id)
        let marked = try #require(MarkedSection(from: old.sections[id], to: new.sections[id], notesBefore: (3, 5)))
        let editor = looking(at: old, id), window = window(editor)
        defer { window.close() }
        func shown() -> [Int] { elements(editor).compactMap { if case .note(_, let number, _) = $0.element.content { number } else { nil } } }
        let before = shown(), count = before.count
        editor.show(marked)
        #expect(shown() == [4, 6] + (0..<(count - 1)).map { 7 + $0 }, "Nothing after the changed one is counted twice")
        #expect(shown() == marked.noteNumbers)
        #expect(elements(editor).first?.element.label.hasPrefix("Cut. Footnote 4") == true)
        try expectRoom(editor, marked)
        editor.show(nil)
        #expect(shown() == before)
    }
}
