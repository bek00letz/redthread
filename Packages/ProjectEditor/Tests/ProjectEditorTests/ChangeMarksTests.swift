import AppKit
import InventedText
import ProjectModel
import ProjectSession
import Testing
@testable import ProjectEditor

@Suite("An older version on the page", .serialized) @MainActor
struct ChangeMarksTests {
    private func window(_ editor: SectionEditor) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = editor
        window.setContentSize(NSSize(width: 760, height: 300))
        window.layoutIfNeeded()
        return window
    }

    private func looking(at project: Project) -> SectionEditor {
        let folders = WorkFolders(root: URL.temporaryDirectory.appending(path: "looking-\(UUID().uuidString)"), fileExtension: "project")
        return SectionEditor(
            session: ProjectSession(lookingAt: project, folders: folders), section: project.outline.all[0], clipboard: Clipboard(type: "test.fragment")
        )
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

        editor.marks = marked
        #expect(editor.storage.string == marked.section.plainText)
        #expect(top(editor) == line && abs(editor.place.topDistance - before.topDistance) < 1)
        let stretch = try #require(marked.stretches.first)
        #expect(stretch.mark == .added)
        #expect(editor.layout.temporaryAttribute(.backgroundColor, atCharacterIndex: stretch.range.lowerBound, effectiveRange: nil) != nil)
        #expect(editor.layout.temporaryAttribute(.backgroundColor, atCharacterIndex: stretch.range.upperBound + 1, effectiveRange: nil) == nil)
        // The marks are no part of the words, so nothing that is copied carries them.
        #expect(editor.storage.attribute(.backgroundColor, at: stretch.range.lowerBound, effectiveRange: nil) == nil)

        editor.marks = nil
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
        editor.marks = try #require(MarkedSection(from: old.sections[id], to: new.sections[id]))
        editor.show(id)
        let spoken = try #require(editor.page.accessibilityAttributedString(for: NSRange(location: 0, length: editor.storage.length)))
        var said: [String] = []
        spoken.enumerateAttribute(.accessibilityAnnotationTextAttribute, in: NSRange(location: 0, length: spoken.length)) { value, range, _ in
            guard let notes = value as? [[NSAccessibility.AnnotationAttributeKey: Any]], let word = notes.first?[.label] as? String else { return }
            said.append("\(word): \((spoken.string as NSString).substring(with: range))")
        }
        #expect(said == ["cut: wet to the knee", "added: soaked"])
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
}
