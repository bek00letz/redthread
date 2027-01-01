import AppKit
import InventedText
import ProjectModel
import ProjectSession
import Testing
@testable import ProjectEditor

/// Other words are only ever looked at. Whatever the author does next, it is done to their own.
@Suite("Trying other words", .serialized) @MainActor
struct TryingTests {
    private let bench: Bench
    private let id: SectionID

    init() throws {
        let project = try InventedText.long(chapters: 2, wordsPerChapter: 3000)
        id = project.outline.all[0]
        bench = try Bench(project, section: id)
    }

    private var clip: NSClipView { bench.editor.scrollView.contentView }
    /// How far below the top of the window a character is.
    private func height(of position: Int) -> CGFloat { bench.page.frame(of: position).minY - clip.bounds.minY }

    /// A paragraph in the middle of the chapter, and other words for its second to fourth word.
    private func words(_ text: String, paragraph: Int = 30) throws -> TriedWords {
        let own = bench.current, block = own.blocks.filter { $0.length > 60 && $0.inlines.count == 1 }[paragraph], start = try #require(own.position(of: block.id))
        let spaces = Array(block.plainText.utf16).enumerated().filter { $0.element == 0x20 }.map(\.offset), range = (spaces[0] + 1)..<spaces[3]
        var project = bench.session.project
        try project.rename([.init(.block(block.id), was: ExactString(block.plainText), parts: [.init(range, ExactString(text))])])
        let old = (start + range.lowerBound)..<(start + range.upperBound), new = old.lowerBound..<(old.lowerBound + text.utf16.count)
        return TriedWords(try #require(project.sections[id]), insteadOf: own, at: new, was: old, new: text.isEmpty ? [] : [new], going: [old])
    }

    private func select(_ tried: TriedWords) {
        bench.select(tried.ownRange.lowerBound, tried.ownRange.count)
        bench.page.scrollRangeToVisible(NSRange(tried.ownRange))
    }

    private nonisolated static let long = (1...40).map { "word\($0)" }.joined(separator: " ")

    @Test("Short, long and nothing at all stand clean in the same place, and the project hears of none", arguments: ["an old one", long, ""])
    func inPlace(text: String) throws {
        let tried = try words(text), before = bench.session.project, looks = NSAttributedString(attributedString: bench.editor.storage)
        select(tried)
        bench.window.makeFirstResponder(nil)
        let top = clip.bounds.minY, above = height(of: tried.ownRange.lowerBound - 1)
        for _ in 0..<3 {
            #expect(bench.editor.tryOut(tried))
            #expect(bench.editor.storage.string == tried.section.plainText && bench.editor.storage.looks(like: bench.editor.freshText))
            #expect(bench.editor.tintedWords == tried.new && abs(height(of: tried.ownRange.lowerBound - 1) - above) < 1)
            #expect(bench.editor.selection == .init(section: id, range: tried.ownRange), "Everybody else sees what was selected")
            #expect(bench.editor.place.selected == tried.ownRange.count)
            #expect(bench.editor.tryOut(tried, isAsItWas: true))
            #expect(bench.editor.storage.string == tried.own.plainText && bench.editor.tintedWords == [tried.ownRange] && abs(clip.bounds.minY - top) < 1)
        }
        bench.editor.tryOut(tried)
        bench.editor.endTrying()
        #expect(bench.editor.storage.looks(like: looks) && abs(clip.bounds.minY - top) < 1 && bench.page.selectedRange() == NSRange(tried.ownRange))
        #expect(!bench.editor.isTrying && bench.session.project == before)
        bench.check()
    }

    @Test("At the very end of a chapter the page isn't scrolled either")
    func atTheEnd() throws {
        let tried = try words("", paragraph: bench.current.blocks.filter { $0.length > 60 && $0.inlines.count == 1 }.count - 1)
        select(tried)
        clip.scroll(to: clip.constrainBoundsRect(NSRect(origin: NSPoint(x: 0, y: 1_000_000), size: clip.bounds.size)).origin)
        let top = clip.bounds.minY
        for isAsItWas in [false, true, false] {
            bench.editor.tryOut(tried, isAsItWas: isAsItWas)
            #expect(abs(clip.bounds.minY - top) < 1)
        }
        bench.editor.endTrying()
        #expect(abs(clip.bounds.minY - top) < 1)
    }

    @Test("Long ones are shown with the line behind them, and the page goes back to where it was")
    func allInView() throws {
        let tried = try words(Self.long)
        select(tried)
        // The author's words are in the last line of the window.
        clip.scroll(to: NSPoint(x: 0, y: bench.page.frame(of: tried.ownRange.lowerBound).maxY - clip.bounds.height))
        let top = clip.bounds.minY
        bench.editor.tryOut(tried)
        #expect(bench.page.visibleRect.contains(bench.page.frame(of: tried.range.lowerBound)) && bench.page.visibleRect.contains(bench.page.frame(of: tried.range.upperBound + 1)))
        bench.editor.endTrying()
        #expect(abs(clip.bounds.minY - top) < 1)
    }

    enum Way: CaseIterable { case letter, composing, key, click, menu, find, otherChapter, undo, command, accessibility }

    @Test("Whatever the author does with the page is done to their own words", arguments: Way.allCases)
    func goingOn(way: Way) throws {
        let tried = try words(Self.long), own = bench.current.plainText
        select(tried)
        var ended = 0
        bench.editor.onTryingEnded = { ended += 1 }
        bench.editor.tryOut(tried)
        switch way {
        case .letter:
            bench.type("x")
            let text = NSMutableString(string: own)
            text.insert("x", at: tried.ownRange.upperBound)
            #expect(bench.current.plainText == text as String, "It replaces nothing")
        case .composing: bench.compose("´")
        case .key:
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: bench.window.windowNumber, context: nil, characters: "\u{F702}", charactersIgnoringModifiers: "\u{F702}", isARepeat: false, keyCode: 123))
            bench.page.keyDown(with: event)
        case .click:
            bench.window.makeFirstResponder(nil)
            bench.window.makeFirstResponder(bench.page)
            #expect(bench.page.selectedRange() == NSRange(tried.ownRange))
        case .menu:
            let event = try #require(NSEvent.mouseEvent(with: .rightMouseDown, location: NSPoint(x: 300, y: 300), modifierFlags: [], timestamp: 0, windowNumber: bench.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            _ = bench.page.menu(for: event)
        case .find: bench.editor.finishTyping()
        case .otherChapter: bench.editor.show(bench.session.project.outline.all[1])
        case .undo:
            try bench.session.change("Elsewhere") { project, _ in
                try project.updateSection(project.outline.all[1]) { $0.title = "Other" }
                return nil
            }
            #expect(bench.editor.isTrying && ended == 0, "A change somewhere else is no reason")
            bench.session.undo()
        case .command: bench.editor.toggle(.strong)
        case .accessibility:
            #expect(!bench.page.shouldChangeText(in: NSRange(location: tried.range.upperBound, length: 2), replacementString: "x"))
        }
        #expect(!bench.editor.isTrying && ended == 1)
        if ![.letter, .composing].contains(way) { #expect(bench.session.project.sections[id]?.plainText == own) }
        if way != .composing { bench.check() }
    }

    @Test("Taken, the page is what it was while it was tried")
    func taken() throws {
        let tried = try words("an old one")
        select(tried)
        bench.editor.tryOut(tried)
        let text = bench.editor.storage.string, top = clip.bounds.minY
        try bench.session.change("Change wording") { project, _ in
            try project.setSection(tried.section)
            return nil
        }
        #expect(!bench.editor.isTrying && bench.editor.storage.string == text && abs(clip.bounds.minY - top) < 1)
        bench.check()
        #expect(!bench.editor.tryOut(tried), "It is about a text that is gone")
        #expect(bench.editor.storage.string == text)
    }

    @Test("The size of the letters can change meanwhile, and the words stay tried")
    func textSize() throws {
        let tried = try words("an old one")
        select(tried)
        bench.editor.tryOut(tried)
        bench.editor.textSize = 24
        #expect(bench.editor.isTrying && bench.editor.storage.string == tried.section.plainText && bench.editor.storage.looks(like: bench.editor.freshText))
        bench.editor.endTrying()
        bench.check()
        #expect(bench.page.selectedRange() == NSRange(tried.ownRange))
    }

    @Test("VoiceOver says which words are new, and which of the author's would change")
    func spoken() throws {
        let tried = try words("an old one")
        select(tried)
        func said() -> [String] {
            var found: [String] = []
            let text = bench.page.accessibilityAttributedString(for: NSRange(location: 0, length: bench.editor.storage.length))
            text?.enumerateAttribute(.accessibilityAnnotationTextAttribute, in: NSRange(location: 0, length: text?.length ?? 0)) { value, range, _ in
                let words = (value as? [[NSAccessibility.AnnotationAttributeKey: Any]])?.compactMap { $0[.label] as? String } ?? []
                if words.contains("new words") || words.contains("would change") { found.append(words[0] + ": " + (text!.string as NSString).substring(with: range)) }
            }
            return found
        }
        bench.editor.tryOut(tried)
        #expect(said() == ["new words: an old one"])
        bench.editor.tryOut(tried, isAsItWas: true)
        #expect(said() == ["would change: " + (tried.own.plainText as NSString).substring(with: NSRange(tried.ownRange))])
        bench.editor.endTrying()
        #expect(said() == [])
    }

    @Test("The column stays where it is when something comes beside the page, and no further out than there is room", arguments: [1100.0, 760, 380])
    func column(width: Double) throws {
        bench.window.setContentSize(NSSize(width: width, height: 700))
        bench.window.layoutIfNeeded()
        let tried = try words("an old one"), middle = bench.page.sideMargin
        select(tried)
        let line = height(of: tried.ownRange.lowerBound)
        bench.editor.holdsColumn = true
        bench.window.setContentSize(NSSize(width: width - 190, height: 700))
        bench.window.layoutIfNeeded()
        let room = bench.page.frame.width, column = bench.page.textContainer!.size.width
        #expect(bench.page.sideMargin <= middle + 1 && bench.page.sideMargin + column <= room)
        #expect(bench.page.sideMargin == middle || bench.page.sideMargin + column >= room - PageLook.margin(for: room) - 1, "It moves only where it has to")
        #expect(abs(height(of: tried.ownRange.lowerBound) - line) < 1)
        bench.window.setContentSize(NSSize(width: width, height: 700))
        bench.window.layoutIfNeeded()
        bench.editor.holdsColumn = false
        #expect(bench.page.sideMargin == middle && abs(height(of: tried.ownRange.lowerBound) - line) < 1)
    }

    @Test("Below the page, in a narrow or low window, nothing breaks another way and the words and their neighbours are in view", arguments: [NSSize(width: 380, height: 640), NSSize(width: 460, height: 420), NSSize(width: 700, height: 1100)])
    func below(size: NSSize) throws {
        let tried = try words("an old one"), host = PageHost()
        bench.window.contentView = nil
        host.show(bench.editor)
        bench.window.contentViewController = host
        bench.window.setContentSize(size)
        bench.window.layoutIfNeeded()
        select(tried)
        let strip = NSView(), width = bench.page.frame.width, place = host.view.convert(bench.editor.view.bounds, from: bench.editor.view)
        #expect(place == host.view.bounds)
        func neighbours() -> Bool {
            let lines = bench.page.frame(of: tried.ownRange.lowerBound).union(bench.page.frame(of: tried.ownRange.upperBound))
            return lines.minY - lines.height / 2 >= clip.bounds.minY - 1 && lines.maxY + 4 <= clip.bounds.maxY + 1
        }
        host.showBelow(strip)
        bench.window.layoutIfNeeded()
        bench.editor.showWithNeighbours(tried.ownRange)
        #expect(strip.frame.height < size.height / 2 && strip.frame.width == size.width)
        #expect(bench.editor.view.frame.minY == strip.frame.maxY && bench.page.frame.width == width, "It covers nothing, and no line breaks another way")
        #expect(neighbours())
        // The window grows and shrinks, and another chapter comes.
        bench.window.setContentSize(NSSize(width: size.width + 40, height: size.height + 60))
        bench.window.layoutIfNeeded()
        #expect(bench.editor.view.frame.minY == strip.frame.maxY && bench.editor.view.frame.maxY == host.view.bounds.maxY && strip.frame.width == size.width + 40)
        host.show(bench.editor)
        #expect(strip.superview === host.view && bench.editor.view.frame.minY == strip.frame.maxY)
        bench.window.setContentSize(size)
        host.showBelow(nil)
        bench.window.layoutIfNeeded()
        #expect(strip.superview == nil && bench.editor.view.frame == host.view.bounds && bench.page.frame.width == width)
    }

    /// Whoever is around the page, as the window's controller is in the app.
    private final class Around: NSView {
        var escapes = 0
        override func cancelOperation(_ sender: Any?) { escapes += 1 }
    }

    @Test("Escape on the page puts the author's own words back, selected, and reaches whoever is around it. A letter that is composed comes first")
    func escape() throws {
        let tried = try words("an old one"), around = Around(frame: bench.window.contentLayoutRect), own = bench.current.plainText
        bench.window.contentView = around
        bench.editor.view.frame = around.bounds
        around.addSubview(bench.editor.view)
        bench.window.makeFirstResponder(bench.page)
        select(tried)
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: bench.window.windowNumber,
            context: nil, characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53
        ))
        bench.editor.tryOut(tried)
        bench.page.keyDown(with: event)
        #expect(!bench.editor.isTrying && around.escapes == 1 && bench.page.selectedRange() == NSRange(tried.ownRange))
        // After a click the words are back already.
        bench.page.setSelectedRange(NSRange(location: tried.ownRange.upperBound, length: 0))
        bench.page.keyDown(with: event)
        #expect(around.escapes == 2 && bench.current.plainText == own)
        bench.check()
        bench.compose("´")
        bench.page.keyDown(with: event)
        #expect(around.escapes == 2, "It is about the letter")
    }
}
