import AppKit
import InventedText
import ProjectFile
import ProjectModel
import ProjectSession
import ProjectText
import Testing
@testable import ProjectEditor

/// A session with a real page in a real window, without an app around it.
@MainActor
final class Bench {
    let session: ProjectSession
    /// The page with the keyboard.
    var editor: SectionEditor { pages.writing }
    let pages: PagesController
    let window: NSWindow
    let board: NSPasteboard
    var canvas: NSBitmapImageRep?
    private let folder: URL

    init(_ project: Project? = nil, section: SectionID? = nil, size: NSSize = NSSize(width: 760, height: 700), beside: SectionID? = nil, pictures: [Data] = []) throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "editor-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let folders = WorkFolders(root: folder, fileExtension: "project")
        // Another project each time, because two open ones never share a journal. Its edits repeat exactly.
        var fresh = IdentityMaker()
        session = ProjectSession(
            try OpenedProject.new(folders: folders, language: "en", ids: &fresh), ids: IdentityMaker(InventedText.Dice(99))
        )
        if let project {
            let files = pictures.compactMap { data in AssetName(data: data, fileExtension: "png").map { ($0, data) } }
            try session.change("Sample", bringing: Dictionary(files) { first, _ in first }) { current, _ in
                current = project
                return nil
            }
        }
        let first = section ?? session.project.outline.all[0]
        let clipboard = Clipboard(type: "test.fragment")
        let editor = SectionEditor(session: session, section: first, clipboard: clipboard)
        pages = PagesController(editor)
        board = NSPasteboard(name: NSPasteboard.Name("editor-\(UUID().uuidString)"))
        window = .forTest(size, [.titled, .resizable])
        window.contentViewController = pages
        window.setContentSize(size)
        window.layoutIfNeeded()
        if let beside {
            pages.add(SectionEditor(session: session, section: beside, clipboard: clipboard))
            pages.showOther(true)
            window.layoutIfNeeded()
        }
        for editor in pages.pages {
            // The runner's own settings must not decide what a test types.
            editor.page.isAutomaticQuoteSubstitutionEnabled = false
            editor.page.isAutomaticDashSubstitutionEnabled = false
            editor.page.isAutomaticSpellingCorrectionEnabled = false
            editor.page.isAutomaticTextReplacementEnabled = false
        }
        window.makeFirstResponder(editor.page)
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    var page: WritingView { editor.page }
    var current: ProjectSection { session.project.sections[editor.section]! }
    var text: String { current.plainText }

    func select(_ location: Int, _ length: Int = 0) { page.setSelectedRange(NSRange(location: location, length: length)) }
    func type(_ text: String) { page.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0)) }
    func compose(_ text: String) {
        page.setMarkedText(
            text, selectedRange: NSRange(location: (text as NSString).length, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0)
        )
    }

    /// The page and the project agree: the same words byte for byte, the same looks as if it were opened now,
    /// and reading the page back without help from the model gives the same section. Both pages, if there are two.
    func check(_ comment: @autoclosure () -> String = "", _ place: SourceLocation = #_sourceLocation) {
        for editor in pages.pages { check(editor, comment(), place) }
    }

    private func check(_ editor: SectionEditor, _ comment: @autoclosure () -> String, _ place: SourceLocation) {
        let storage = editor.storage, page = editor.page
        guard let current = session.project.sections[editor.section] else {
            Issue.record("the page shows a chapter that is gone: \(comment())", sourceLocation: place)
            return
        }
        let text = current.plainText
        #expect(storage.string.utf8.elementsEqual(text.utf8), "words: \(comment())", sourceLocation: place)
        #expect(session.project.problems() == [], "\(comment())", sourceLocation: place)
        #expect(page.selectedRange().upperBound < storage.length, "caret: \(comment())", sourceLocation: place)
        if page.hasMarkedText() { return }
        #expect(storage.looks(like: editor.freshText), "looks: \(comment())", sourceLocation: place)
        var ids = IdentityMaker(InventedText.Dice(1))
        let bare = ProjectSection(header: current.header)
        let reading = SectionText.read(storage, into: bare, ids: &ids)
        #expect(reading.section == current, "meaning: \(comment())", sourceLocation: place)
        #expect(reading.brokenCharacters == 0, "\(comment())", sourceLocation: place)
    }
}

extension NSAttributedString {
    /// The same letters with the same attributes. Where a font lacks a letter, AppKit shows it in another font.
    /// That is allowed for such letters only, and for the spaces beside them.
    func looks(like other: NSAttributedString?) -> Bool {
        guard let other, string.utf16.elementsEqual(other.string.utf16) else { return false }
        func bare(_ text: NSAttributedString) -> NSAttributedString {
            let copy = NSMutableAttributedString(attributedString: text), all = NSRange(location: 0, length: text.length)
            for key in [NSAttributedString.Key.font, NSAttributedString.Key("NSOriginalFont")] { copy.removeAttribute(key, range: all) }
            return copy
        }
        guard bare(self).isEqual(to: bare(other)) else { return false }
        let text = string as NSString
        var position = 0
        while position < length {
            let letter = text.rangeOfComposedCharacterSequence(at: position)
            position = letter.upperBound
            guard let shown = attribute(.font, at: letter.location, effectiveRange: nil) as? NSFont,
                  let meant = other.attribute(.font, at: letter.location, effectiveRange: nil) as? NSFont
            else { return false }
            if shown == meant { continue }
            let piece = text.substring(with: letter)
            if piece.unicodeScalars.allSatisfy({ $0.properties.isWhitespace || $0.properties.isDefaultIgnorableCodePoint }) { continue }
            var units = Array(piece.utf16), glyphs = [CGGlyph](repeating: 0, count: units.count)
            if CTFontGetGlyphsForCharacters(meant, &units, &glyphs, units.count) { return false }
        }
        return true
    }
}

/// Waits for something that happens by itself, and says so if it never does. It counts how often it looked and not how
/// long it took: hundreds of tests share the main thread, and on a busy Mac seconds pass without a single look.
@MainActor func wait(
    for what: String, _ place: SourceLocation = #_sourceLocation, until isTrue: () throws -> Bool
) async throws {
    for _ in 0..<10_000 {
        if try isTrue() { return }
        try await Task.sleep(for: .milliseconds(5))
    }
    try #require(try isTrue(), "\(what)", sourceLocation: place)
}
