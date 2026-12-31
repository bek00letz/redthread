import AppKit
import InventedText
import ProjectFile
import ProjectModel
import ProjectSession
import Testing
@testable import ProjectEditor

/// A note or a picture as AppKit hands it out. It answers only the older questions, which another program still asks.
@MainActor
struct OwnThing {
    let thing: NSObject

    static func all(on page: WritingView) -> [OwnThing] {
        (page.accessibilityChildren() ?? []).filter { !($0 is NSCell || $0 is NSView) }.compactMap { $0 as? NSObject }.map(OwnThing.init)
    }

    func says(_ what: NSAccessibility.Attribute) -> Any? { thing.perform(NSSelectorFromString("accessibilityAttributeValue:"), with: what.rawValue)?.takeUnretainedValue() }
    var canBePressed: Bool {
        let names = thing.perform(NSSelectorFromString("accessibilityActionNames"))?.takeUnretainedValue() as? [String]
        return names?.contains(NSAccessibility.Action.press.rawValue) == true
    }
    func press() { _ = thing.perform(NSSelectorFromString("accessibilityPerformAction:"), with: NSAccessibility.Action.press.rawValue) }
}

/// What the page answers when it is asked for what stands on it beside the words, without a window. This is not yet what VoiceOver
/// gets: `ScriptTests` in App/UITests reads what arrives in another program.
@MainActor
@Suite("What stands on the page is there for VoiceOver")
struct SpokenPageTests {
    @MainActor private final class Page {
        let session: ProjectSession, editor: SectionEditor, pages: PagesController, folder: URL
        var page: WritingView { editor.page }

        init(_ project: Project? = nil, at index: Int = 0) throws {
            folder = FileManager.default.temporaryDirectory.appending(path: "spoken-\(UUID().uuidString)", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var fresh = IdentityMaker()
            session = ProjectSession(try OpenedProject.new(folders: WorkFolders(root: folder, fileExtension: "project"), language: "en", ids: &fresh))
            if let project { try session.change("Sample") { current, _ in current = project; return nil } }
            editor = SectionEditor(session: session, section: session.project.outline.all[index], clipboard: Clipboard(type: "test.fragment"))
            pages = PagesController(editor)
            pages.view.frame = NSRect(x: 0, y: 0, width: 760, height: 700)
            pages.view.layoutSubtreeIfNeeded()
        }

        deinit { try? FileManager.default.removeItem(at: folder) }

        func type(_ text: String) { page.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0)) }
    }

    /// The view behind a thing in the tree. AppKit hands out the cells of controls.
    private func view(_ thing: Any) -> NSView? { (thing as? NSCell)?.controlView ?? thing as? NSView }

    /// Everything on the page, one inside the other, in the order VoiceOver goes through it.
    private func things(on page: WritingView) -> [NSView] {
        func inside(_ things: [Any]) -> [NSView] {
            things.flatMap { thing in [view(thing)].compactMap(\.self) + inside((thing as? any NSAccessibilityProtocol)?.accessibilityChildren() ?? []) }
        }
        return inside(page.accessibilityChildren() ?? [])
    }

    @Test("The kinds of project are found below the text of an empty page, with the chosen one, and pressed there")
    func kinds() throws {
        let bench = try Page(), editor = bench.editor, row = editor.kinds
        #expect(things(on: bench.page) == [editor.titleView, row] + row.buttons, "The title, then the row and what is in it, and nothing that is only for the eye")
        #expect(row.accessibilityRole() == .radioGroup && row.accessibilityLabel() == "Kind of project")
        #expect(row.buttons.map { $0.accessibilityRole() } == [.radioButton, .radioButton, .radioButton])
        #expect(row.buttons.map { $0.accessibilityLabel() } == ["Novel", "Screenplay", "Stage play"])
        func chosen() -> [Int?] { row.buttons.map { $0.accessibilityValue() as? Int } }
        #expect(chosen() == [1, 0, 0])
        #expect(bench.page.accessibilityPlaceholderValue() == "Start writing")
        #expect(bench.page.accessibilityHelp() == "Below the text: Novel, Screenplay, Stage play")
        // Out again, from a button to the page.
        #expect(row.accessibilityParent() as? NSView === bench.page && row.buttons.allSatisfy { $0.cell?.accessibilityParent() as? NSView === row })

        // AppKit's answer to this is false without a window, also when it was pressed.
        _ = row.buttons[1].cell?.accessibilityPerformPress()
        #expect(bench.session.project.form == .screenplay && chosen() == [0, 1, 0])
        #expect(bench.page.accessibilityPlaceholderValue() == "INT. KITCHEN - NIGHT")

        bench.type("F")
        #expect(things(on: bench.page) == [editor.titleView], "Gone with the first letter, and not when it has faded")
        #expect(bench.page.accessibilityPlaceholderValue() == nil && bench.page.accessibilityHelp() == nil)
    }

    @Test("Whatever is put on the page is found, unless it says that it is only for the eye")
    func everything() throws {
        let bench = try Page(), known = Set(things(on: bench.page).map(ObjectIdentifier.init))
        for view in bench.page.subviews where !view.isHidden {
            let isForTheEye = (view as? NSControl)?.isSpoken == false
            // The caret is AppKit's own.
            if !(view is NSControl || view is KindRow) { continue }
            #expect(known.contains(ObjectIdentifier(view)) != isForTheEye, "\(type(of: view))")
        }
        let button = QuietButton("Something new")
        bench.page.put(button, above: false)
        #expect(things(on: bench.page).last === button)
        button.isHidden = true
        #expect(things(on: bench.page).last !== button)
    }

    /// Notes what it is asked. A question it doesn't support would be kept by AppKit as an error.
    private final class Listener: NSView {
        var asked: Set<String> = []
        override func isAccessibilityHidden() -> Bool { asked.insert("hidden"); return super.isAccessibilityHidden() }
        override func isAccessibilityEnabled() -> Bool { asked.insert("enabled"); return super.isAccessibilityEnabled() }
        override func isAccessibilityFocused() -> Bool { asked.insert("focused"); return super.isAccessibilityFocused() }
        override func accessibilityLabel() -> String? { asked.insert("label"); return super.accessibilityLabel() }
        override func accessibilityTitle() -> String? { asked.insert("title"); return super.accessibilityTitle() }
        override func accessibilityValue() -> Any? { asked.insert("value"); return super.accessibilityValue() }
        override func accessibilityHelp() -> String? { asked.insert("help"); return super.accessibilityHelp() }
        override func accessibilityIdentifier() -> String { asked.insert("identifier"); return super.accessibilityIdentifier() }
        override func accessibilityWindow() -> Any? { asked.insert("window"); return super.accessibilityWindow() }
    }

    /// One question too many, and AppKit throws away the whole answer: no title, no notes and no pictures for anybody.
    @Test("Whoever asks for what is on the page asks the things themselves nothing more")
    func quiet() throws {
        let bench = try Page(), listener = Listener(frame: NSRect(x: 0, y: 0, width: 40, height: 40))
        listener.setAccessibilityElement(true)
        bench.page.put(listener, above: false)
        listener.asked = []
        _ = NSAccessibility.unignoredChildren(from: [listener])
        let needed = listener.asked
        listener.asked = []
        #expect(bench.page.accessibilityChildren()?.last as? NSView === listener)
        #expect(listener.asked == needed)
        _ = bench.page.accessibilityHitTest(.zero)
        #expect(listener.asked == needed)
        listener.alphaValue = 0
        #expect(bench.page.accessibilityChildren()?.last as? NSView !== listener, "What has faded isn't there")
    }

    @Test("The name in grey is there for whoever asks again")
    func offer() throws {
        var ids = IdentityMaker(InventedText.Dice(5)), project = Project(id: ids.make(), form: .screenplay)
        let id = try project.addSection(role: .script, ids: &ids), lines: [(BlockKind, ExactString)] = [(.cue, "Ansgar"), (.dialogue, "No."), (.cue, "Ilse"), (.dialogue, "Yes.")]
        try project.setSection(ProjectSection(header: project.sections[id]!.header, scenes: [ProjectScene(id: ids.make(), blocks: lines.map { TextBlock(id: ids.make(), kind: $0.0, text: $0.1) })]))
        let bench = try Page(project)
        bench.page.setSelectedRange(NSRange(location: bench.editor.storage.length - 1, length: 0))
        bench.page.insertNewline(nil)
        #expect(bench.editor.offered != nil && bench.page.accessibilityHelp() == "Ansgar, Tab to take")
        bench.type("M")
        #expect(bench.page.accessibilityHelp() == nil)
    }

    @Test("Every note and picture is there once, as what it is, in the order of the text, and pressing it is a click")
    func elements() throws {
        let bench = try Page(InventedText.notesAndPictures().project, at: 1), page = bench.page, storage = bench.editor.storage
        // Never shown. Without one nothing has a place on the screen.
        let window = NSWindow.forTest(bench.pages.view.frame.size)
        window.contentView = bench.pages.view
        bench.pages.view.layoutSubtreeIfNeeded()
        func found() -> [OwnThing] { OwnThing.all(on: page) }
        func places() -> [Int] { (0..<storage.length).filter { storage.attribute(.attachment, at: $0, effectiveRange: nil) is PageElement } }
        func cells() -> [NSTextAttachmentCellProtocol?] { places().map { (storage.attribute(.attachment, at: $0, effectiveRange: nil) as? PageElement)?.attachmentCell } }

        #expect(found().count == places().count)
        #expect(found().map { $0.says(.role) as? String } == ["AXButton", "AXImage", "AXButton", "AXImage", "AXStaticText"])
        let frames = found().map { NSRect(origin: ($0.says(.position) as? NSPoint) ?? .zero, size: ($0.says(.size) as? NSSize) ?? .zero) }
        for (index, frame) in frames.enumerated() { #expect(!frame.isEmpty && !frames[..<index].contains(frame), "\(index)") }
        #expect(found().allSatisfy { ($0.says(.enabled) as? Bool) == true && $0.canBePressed })

        // Typing before and beside them leaves the same ones, and VoiceOver where it was.
        let before = cells()
        bench.page.setSelectedRange(NSRange(location: 0, length: 0))
        bench.type("Fog. ")
        bench.page.setSelectedRange(NSRange(location: places()[0], length: 0))
        bench.type("x")
        #expect(zip(before, cells()).allSatisfy { $0 === $1 } && before.count == cells().count)

        found()[1].press()
        #expect(page.selectedRange() == NSRange(location: places()[1], length: 1), "A picture is selected")
        // Pressing a note opens a panel, which is tested in a real window.
        #expect(bench.page.accessibilityAttributedString(for: NSRange(location: places()[0], length: 1))?.attribute(.accessibilityAttachment, at: 0, effectiveRange: nil) != nil, "The text says where it stands")
    }

    @Test("The dots between two scenes are said with the paragraph after them")
    func scenes() throws {
        var ids = IdentityMaker(InventedText.Dice(5)), project = Project(id: ids.make(), form: .novel)
        let id = try project.addSection(role: .chapter, ids: &ids)
        func scene(_ lines: (BlockKind, ExactString)...) -> ProjectScene { ProjectScene(id: ids.make(), blocks: lines.map { TextBlock(id: ids.make(), kind: $0.0, text: $0.1) }) }
        let scenes = [scene((.paragraph, "Fog.")), scene((.paragraph, "Salt."), (.paragraph, "Rain.")), scene((.sceneHeading, "int. ferry"), (.cue, "Ansgar"))]
        try project.setSection(ProjectSection(header: project.sections[id]!.header, scenes: scenes))
        let bench = try Page(project), all = NSRange(location: 0, length: bench.editor.storage.length)
        #expect(bench.editor.spokenLines(in: all).map(\.1) == ["new scene", "new scene, scene heading", "name"])
        let text = try #require(bench.page.accessibilityAttributedString(for: all)), place = (text.string as NSString).range(of: "Salt.").location
        let notes = text.attribute(.accessibilityAnnotationTextAttribute, at: place, effectiveRange: nil) as? [[NSAccessibility.AnnotationAttributeKey: Any]]
        #expect(notes?.first?[.label] as? String == "new scene")
    }
}
