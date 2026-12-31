import AppKit
import InventedText
import ProjectModel
import ProjectSession
import Testing
@testable import ProjectEditor

/// Two pages side by side: what one of them does must not be felt on the other.
@Suite("Two pages", .serialized) @MainActor
struct PagesTests {
    static let wide = NSSize(width: 1300, height: 700)

    /// Two chapters of 6000 words, or the same one twice.
    private func bench(isSame: Bool = false, size: NSSize = wide) throws -> Bench {
        let project = try InventedText.long(chapters: 3, wordsPerChapter: 6000), all = project.outline.all
        return try Bench(project, section: all[0], size: size, beside: isSame ? all[0] : all[1])
    }

    /// Where a character is in the window, measured from the top. Whoever asks for that asks for the lines first.
    private func height(of position: Int, on editor: SectionEditor) -> CGFloat {
        editor.placeLines()
        let line = editor.layout.lineFragmentRect(forGlyphAt: editor.layout.glyphIndexForCharacter(at: position), effectiveRange: nil)
        return line.minY + editor.page.topMargin - editor.scrollView.contentView.bounds.minY
    }

    private func scroll(_ editor: SectionEditor, to position: Int) {
        editor.layout.ensureLayout(for: editor.page.textContainer!)
        editor.page.sizeToFit()
        let clip = editor.scrollView.contentView
        clip.scroll(to: NSPoint(x: 0, y: height(of: position, on: editor) + clip.bounds.minY - 100))
        editor.scrollView.reflectScrolledClipView(clip)
    }

    @Test("Typing above what is read on the other page does not move it")
    func readingStays() throws {
        let bench = try bench(isSame: true), other = try #require(bench.pages.other)
        scroll(other, to: 9000)
        let before = height(of: 9000, on: other)
        #expect(abs(before - 100) < 1)
        bench.select(20)
        for letter in "one more line " { bench.type(String(letter)) }
        bench.page.insertNewline(nil)
        bench.page.insertNewline(nil)
        bench.type("and another")
        #expect(abs(height(of: 9027, on: other) - before) < 1)
        // Taking it all away again brings back the same picture.
        while bench.session.history.past.count > 1, bench.session.undo() {}
        #expect(abs(height(of: 9000, on: other) - before) < 1)
        bench.check()
    }

    @Test("What is typed out of view is there at once for whoever reads, copies or looks for it, and its lines when somebody looks")
    func linesWait() throws {
        let bench = try bench(isSame: true), other = try #require(bench.pages.other)
        scroll(other, to: 9000)
        other.page.setSelectedRange(NSRange(location: 9000, length: 40))
        bench.select(20)
        bench.type("x")
        let before = height(of: 9001, on: other)
        #expect(abs(before - 100) < 1)
        for word in 0..<40 {
            bench.type("lantern\(word) ")
            #expect(other.areLinesWaiting)
            // Every way to the words that does not ask where they are.
            #expect(other.page.accessibilityValue() == bench.text)
            #expect(other.page.accessibilitySelectedText() == (bench.text as NSString).substring(with: other.page.selectedRange()))
            #expect(other.page.accessibilityString(for: NSRange(location: 20, length: 200)) == (bench.text as NSString).substring(with: NSRange(location: 20, length: 200)))
        }
        let copied = NSPasteboard(name: .init("copied-\(UUID().uuidString)"))
        copied.declareTypes([.string], owner: nil)
        #expect(other.page.writeSelection(to: copied, type: .string))
        #expect(copied.string(forType: .string) == (bench.text as NSString).substring(with: other.page.selectedRange()))
        // Copying asked for the lines too. After more letters, so does anyone who asks where something is.
        for look in 0..<9 {
            bench.type("and more ")
            #expect(other.areLinesWaiting)
            switch look {
            case 0: _ = other.page.accessibilityVisibleCharacterRange()
            case 1: _ = other.page.hitTest(NSPoint(x: 10, y: 10))
            case 2: other.page.viewWillDraw()
            case 3: bench.window.setContentSize(NSSize(width: 1290 + look, height: 700)); bench.window.layoutIfNeeded()
            case 4: _ = other.page.characterIndexForInsertion(at: other.page.visibleRect.origin)
            case 5: _ = other.page.accessibilityFrame(for: other.page.selectedRange())
            case 6: other.page.setSelectedRange(NSRange(location: other.page.selectedRange().location, length: 30))
            case 7: other.go(to: other.selection)
            default: bench.pages.turn(to: other)
            }
            #expect(!other.areLinesWaiting, "\(look)")
            #expect(abs(height(of: other.page.selectedRange().location, on: other) - before) < 1, "\(look)")
        }
        bench.check()
    }

    @Test("Scrolling the other page while lines are waiting goes exactly as far as it was scrolled")
    func scrollingWhileWaiting() throws {
        let bench = try bench(isSame: true), other = try #require(bench.pages.other), clip = other.scrollView.contentView
        scroll(other, to: 9000)
        bench.select(20)
        for word in 0..<40 { bench.type("lantern\(word) ") }
        #expect(other.areLinesWaiting)
        let position = bench.current.length - 1 - (other.storage.length - 1 - 9000) + (bench.text as NSString).range(of: "lantern39 ").upperBound - 20
        clip.scroll(to: NSPoint(x: 0, y: clip.bounds.minY + 60))
        #expect(!other.areLinesWaiting)
        #expect(abs(height(of: position, on: other) - 40) < 1)
    }

    @Test("What is typed in view is seen at once")
    func linesInView() throws {
        let bench = try bench(isSame: true), other = try #require(bench.pages.other)
        scroll(other, to: 9000)
        bench.select(9100)
        bench.type("lantern")
        #expect(!other.areLinesWaiting)
        // A new paragraph far above changes nothing in view.
        bench.select(20)
        bench.page.insertNewline(nil)
        #expect(other.areLinesWaiting)
        bench.check()
    }

    @Test("What is drawn beside the words in view is compared from where the view begins")
    func drawnInView() throws {
        let bench = try bench(isSame: true), starts = bench.editor.shown.drawn.sceneStarts
        let first = try #require(starts.first)
        let part = (first - 10)..<(first + 200), before = bench.editor.shown.drawn(in: part)
        #expect(before.sceneStarts.contains(10))
        bench.select(20)
        bench.type("four")
        #expect(bench.editor.shown.drawn(in: (part.lowerBound + 4)..<(part.upperBound + 4)) == before)
        #expect(bench.editor.shown.drawn(in: part) != before)
    }

    @Test("The lines are placed by themselves once the hands rest")
    func resting() async throws {
        let bench = try bench(isSame: true), other = try #require(bench.pages.other)
        scroll(other, to: 9000)
        bench.select(20)
        bench.type("lantern ")
        #expect(other.areLinesWaiting)
        try await Task.sleep(for: .milliseconds(600))
        #expect(!other.areLinesWaiting && abs(height(of: 9008, on: other) - 100) < 1)
    }

    @Test("Scrolled all the way down, the last lines of a short chapter are still there", arguments: [320, 420, 700, 1200], [17, 26])
    func bottom(_ windowHeight: Int, _ textSize: Int) throws {
        let project = try InventedText.novel()
        let short = try #require(project.sections.values.filter { $0.header.role == .chapter }.min { $0.length < $1.length })
        let bench = try Bench(project, section: short.id, size: NSSize(width: 1300, height: CGFloat(windowHeight)), beside: short.id)
        for editor in bench.pages.pages {
            editor.textSize = CGFloat(textSize)
            // As much as the toolbar and a message cover.
            bench.pages.view.additionalSafeAreaInsets.top = 110
            bench.window.layoutIfNeeded()
            let clip = editor.scrollView.contentView
            let end = clip.constrainBoundsRect(NSRect(origin: NSPoint(x: 0, y: 100_000), size: clip.bounds.size)).origin
            clip.scroll(to: end)
            let last = editor.layout.lineFragmentUsedRect(forGlyphAt: editor.layout.numberOfGlyphs - 1, effectiveRange: nil)
            let shown = last.offsetBy(dx: 0, dy: editor.page.topMargin - clip.bounds.minY)
            #expect(shown.minY >= clip.contentInsets.top && shown.maxY <= clip.bounds.height, "\(shown) under \(clip.contentInsets.top)")
        }
    }

    @Test("The words on the capsule have the same room on both sides, in every size and language", arguments: [
        "Open beside", "Open here", "Als zweite Seite daneben öffnen", "開く", "Открыть рядом", "افتح بجانبها", "fjord Yy",
    ], [13, 17, 26, 40])
    func capsule(_ words: String, _ textSize: Int) throws {
        let pill = PillLabel()
        pill.show(words, textSize: CGFloat(textSize))
        pill.frame.size = pill.size(in: 2000)
        pill.appearance = NSAppearance(named: .aqua)
        let map = try #require(pill.bitmapImageRepForCachingDisplay(in: pill.bounds))
        pill.cacheDisplay(in: pill.bounds, to: map)
        // A letter brings a little room of its own along, most of all in Japanese, so it is not the same to the point.
        let scale = CGFloat(map.pixelsWide) / pill.bounds.width, edge = Int(pill.bounds.height / 2 * scale)
        func isWord(_ x: Int) -> Bool {
            (0..<map.pixelsHigh).contains { y in (map.colorAt(x: x, y: y)?.usingColorSpace(.sRGB)?.redComponent ?? 0) > 0.85 && (map.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.9 }
        }
        let columns = (0..<map.pixelsWide).filter(isWord)
        let left = CGFloat(try #require(columns.first)) / scale, right = CGFloat(map.pixelsWide - 1 - (try #require(columns.last))) / scale
        #expect(edge > 0 && abs(left - right) <= max(2.5, CGFloat(textSize) * 0.16), "\(left) and \(right)")
        #expect(min(left, right) >= 11)
        // With less room it stays inside, and ends in an ellipsis.
        #expect(pill.size(in: 40).width == 40)
    }

    @Test("Letters typed on one side leave the caret and the selection of the other on the same words")
    func otherCaret() throws {
        let bench = try bench(isSame: true), other = try #require(bench.pages.other)
        other.page.setSelectedRange(NSRange(location: 60, length: 5))
        let words = (other.storage.string as NSString).substring(with: other.page.selectedRange())
        bench.select(10)
        bench.type("lamp ")
        #expect((other.storage.string as NSString).substring(with: other.page.selectedRange()) == words)
        #expect(other.page.selectedRange() == NSRange(location: 65, length: 5))
        #expect(bench.page.selectedRange() == NSRange(location: 15, length: 0))
        bench.check()
    }

    /// What takes the end of a chapter away while a caret is in it.
    enum Loss: CaseIterable { case lastScene, lastParagraph, lastWords, everything }

    @Test("When the end of a chapter goes, the caret or the selection there stays in the text, and typing, deleting and undo go on from there", arguments: Loss.allCases, [true, false])
    func endGoes(_ loss: Loss, onOther: Bool) throws {
        let project = try InventedText.novel(), first = try #require(project.outline.all.first { project.sections[$0]?.title == "The crossing" })
        for typed in ["x", "\n", ""] {
            // AppKit moves only what a change touches. A selection that ends right before what goes is not touched, and yet it
            // would hold the last line break afterwards, which nobody can type over.
            for place in ["before", "across", "beginning", "inside", "end", "selected"] where loss != .everything || !["before", "across"].contains(place) {
                let bench = try Bench(project, section: first, size: Self.wide, beside: first)
                let reader = onOther ? try #require(bench.pages.other) : bench.editor
                let section = bench.current, end = section.length - 1
                let scene = try #require(section.scenes.last), paragraph = try #require(section.blocks.last)
                let start: Int = switch loss {
                case .lastScene: try #require(section.position(of: scene.blocks[0].id))
                case .lastParagraph: try #require(section.position(of: paragraph.id))
                case .lastWords: end - 5
                case .everything: 0
                }
                let selected: NSRange = switch place {
                case "before": NSRange(location: start - 5, length: 5)
                case "across": NSRange(location: start - 5, length: 8)
                case "beginning": NSRange(location: start, length: 0)
                case "inside": NSRange(location: start + 2, length: 0)
                case "end": NSRange(location: end, length: 0)
                default: NSRange(location: start, length: end - start)
                }
                reader.page.setSelectedRange(selected)
                let what: Comment = "\(loss), \(place), \(typed.debugDescription)"
                try bench.session.change("Loss") { project, ids in
                    switch loss {
                    case .lastScene: _ = try project.deleteScene(scene.id, ids: &ids)
                    case .lastWords: try project.type("", replacing: start..<end, in: first, ids: &ids)
                    case .lastParagraph: try project.type("", replacing: (start - 1)..<end, in: first, ids: &ids)
                    case .everything: try project.type("", replacing: 0..<end, in: first, ids: &ids)
                    }
                    return nil
                }
                bench.check("\(what)")
                let lost = bench.session.project
                let last = bench.current.length - 1, low = min(selected.location, last)
                // A selection of which only a part is left is a caret, as everywhere on the Mac.
                let expected = place == "across" ? NSRange(location: last, length: 0) : NSRange(location: low, length: min(selected.upperBound, last) - low)
                #expect(reader.page.selectedRange() == expected, what)
                // The author goes to that page with the keyboard and writes on.
                bench.window.makeFirstResponder(reader.page)
                bench.pages.keyboardMoved(to: reader.page)
                if typed == "\n" { bench.page.insertNewline(nil) } else if typed.isEmpty { bench.page.deleteBackward(nil) } else { bench.type(typed) }
                bench.check("\(what)")
                // Without a selection, deleting takes the letter before the caret, if there is one.
                let isDeleting = typed.isEmpty && expected.length == 0 && expected.location > 0
                let part = isDeleting ? NSRange(location: expected.location - 1, length: 1) : expected
                #expect(bench.text == (lost.sections[first]!.plainText as NSString).replacingCharacters(in: part, with: typed), what)
                if bench.session.project != lost { bench.session.undo() }
                #expect(bench.session.project == lost, what)
                bench.session.undo()
                #expect(bench.session.project.sections[first] == section, what)
                bench.check("\(what), undone")
            }
        }
    }

    @Test("Undo goes to the page the change was made on, and the other stays where it is")
    func undo() throws {
        let bench = try bench(), left = bench.editor, right = try #require(bench.pages.other)
        var turns = 0
        bench.pages.onTurn = { turns += 1 }
        bench.type("Here. ")
        bench.window.makeFirstResponder(right.page)
        bench.pages.keyboardMoved(to: right.page)
        #expect(bench.editor === right && bench.pages.other === left && turns == 1)
        bench.select(0)
        bench.type("There. ")
        bench.session.undo()
        #expect(bench.editor === right)
        #expect(right.section != left.section)
        bench.session.undo()
        #expect(bench.editor === left && turns == 2)
        #expect(bench.window.firstResponder === left.page)
        #expect(right.section == bench.session.project.outline.all[1])
        bench.session.redo()
        bench.session.redo()
        #expect(bench.editor === right)
        bench.check()
    }

    @Test("Undo in a chapter neither page shows takes only the page with the keyboard there")
    func undoElsewhere() throws {
        let bench = try bench(), all = bench.session.project.outline.all
        bench.editor.show(all[2])
        bench.type("Far away. ")
        bench.editor.show(all[0])
        bench.session.undo()
        #expect(bench.editor.section == all[2] && bench.pages.other?.section == all[1])
        bench.check()
    }

    @Test("When the other page's chapter is deleted, it shows the nearest one, and nobody's place changes here")
    func deleted() throws {
        let bench = try bench(), all = bench.session.project.outline.all
        let item = ContentsItem.ID.section(all[1])
        func find(_ items: [ContentsItem]) -> ContentsItem? {
            for each in items { if each.id == item { return each } else if let inside = find(each.children) { return inside } }
            return nil
        }
        let found = try #require(find(Contents(bench.session.project).zones))
        try bench.session.delete(found, at: bench.editor.selection)
        #expect(bench.editor.section == all[0])
        #expect(bench.pages.other.map { $0.section != all[1] } == true)
        bench.check()
    }

    @Test("The words stay where they are while the second page comes and goes", arguments: [0, 9000])
    func comingAndGoing(_ caret: Int) throws {
        let bench = try bench(size: PagesTests.wide), writing = bench.editor
        bench.pages.showOther(false)
        bench.select(caret)
        if caret > 0 { scroll(writing, to: caret) }
        let title = writing.titleView.frame.minY - writing.scrollView.contentView.bounds.minY
        let before = height(of: caret, on: writing)
        for _ in 0..<5 {
            bench.pages.showOther(true)
            bench.window.layoutIfNeeded()
            // At the top the title holds still, and the text follows it.
            if caret == 0 {
                #expect(abs(writing.titleView.frame.minY - writing.scrollView.contentView.bounds.minY - title) < 1)
            } else {
                #expect(abs(height(of: caret, on: writing) - before) < 1)
            }
            bench.pages.showOther(false)
            bench.window.layoutIfNeeded()
            #expect(abs(height(of: caret, on: writing) - before) < 1)
        }
    }

    @Test("A window made narrower and wider again in many steps ends with both pages exactly where they were")
    func resizing() throws {
        let bench = try bench(), left = bench.editor, right = try #require(bench.pages.other)
        bench.select(9000)
        scroll(left, to: 9000)
        scroll(right, to: 12_000)
        let before = height(of: 9000, on: left)
        let line = try #require(right.place.top), distance = right.place.topDistance
        for width in Array(stride(from: 1290, through: 940, by: -10)) + Array(stride(from: 940, through: 1300, by: 10)) {
            bench.window.setContentSize(NSSize(width: CGFloat(width), height: 700))
            bench.window.layoutIfNeeded()
            #expect(abs(height(of: 9000, on: left) - before) < 1, "\(width)")
        }
        #expect(right.place.top == line)
        #expect(abs(right.place.topDistance - distance) < 1)
    }

    @Test("Two pages stand side by side with a line between them, and each has a button that closes it, always in the same place")
    func standing() throws {
        let bench = try bench(), left = bench.editor, right = try #require(bench.pages.other)
        let slots = bench.pages.view.subviews.compactMap { $0 as? PageSlot }
        #expect(slots.map(\.frame.width) == [650, 649] && slots.map(\.frame.minX) == [0, 651])
        #expect(slots.map(\.strip.isWritten) == [true, false])
        let buttons = slots.map(\.strip.closing.frame)
        #expect(buttons[0] == buttons[1])
        #expect(slots[0].strip.closing.accessibilityLabel()?.hasPrefix("Close left page") == true)
        #expect(slots[1].strip.closing.accessibilityLabel()?.hasPrefix("Close right page") == true)
        #expect(left.page.accessibilityLabel()?.hasSuffix(", left page") == true)
        #expect(right.page.accessibilityLabel()?.hasSuffix(", right page") == true)
        bench.pages.turn(to: right)
        #expect(slots.map(\.strip.isWritten) == [false, true])
        #expect(slots.map(\.strip.closing.frame) == buttons && slots.allSatisfy { !$0.strip.closing.isHidden && $0.strip.closing.alphaValue == 1 })
        var closed: [SectionEditor] = []
        bench.pages.onClose = { closed.append($0) }
        for slot in slots { slot.strip.closing.performClick(nil) }
        #expect(closed.map(ObjectIdentifier.init) == [left, right].map(ObjectIdentifier.init))
        bench.pages.removeOther()
        bench.window.layoutIfNeeded()
        #expect(bench.editor === right && bench.pages.other == nil && !bench.pages.isOtherShown)
        #expect(bench.pages.view.subviews == [slots[1]] && slots[1].frame == bench.pages.view.bounds)
        #expect(right.page.accessibilityLabel()?.hasSuffix("page") == false)
        bench.check()
    }

    @Test("Where there is room for one, going to the other exchanges them, and both keep their place")
    func exchange() throws {
        let bench = try bench(), left = bench.editor, right = try #require(bench.pages.other)
        scroll(right, to: 5000)
        let before = height(of: 5000, on: right)
        bench.pages.showOther(false)
        #expect(right.view.window == nil && left.view.window != nil)
        bench.type("Still here. ")
        bench.pages.turn(to: right)
        #expect(right.view.window != nil && left.view.window == nil)
        #expect(bench.editor === right && bench.pages.other === left)
        bench.pages.showOther(true)
        bench.window.layoutIfNeeded()
        #expect(abs(height(of: 5000, on: right) - before) < 1)
        let slots = bench.pages.view.subviews.compactMap { $0 as? PageSlot }.sorted { $0.frame.minX < $1.frame.minX }
        #expect(slots.first?.page === left && slots.last?.page === right)
        bench.check()
    }

    @Test("The chapter's name is above the page once its title is out of view")
    func names() throws {
        let bench = try bench(), other = try #require(bench.pages.other)
        let strip = try #require(bench.pages.view.subviews.compactMap { $0 as? PageSlot }.first { $0.page === other }?.strip)
        #expect(strip.name.alphaValue == 0)
        let names = Contents(bench.session.project)
        other.nameOfSection = { names.name(of: $0) }
        bench.type("Any change. ")
        scroll(other, to: 5000)
        #expect(strip.name.alphaValue == 1 && strip.name.stringValue == other.heading && !other.heading.isEmpty)
        #expect(strip.closing.accessibilityLabel() == "Close right page, \(other.heading)")
    }

    @Test("VoiceOver finds the titles of both pages, tells them apart, and hears no name twice", arguments: [false, true])
    func spokenTitles(_ isSame: Bool) throws {
        let bench = try bench(isSame: isSame), names = Contents(bench.session.project)
        for page in bench.pages.pages { page.nameOfSection = { names.name(of: $0) } }
        bench.type("Any change. ")
        let slots = bench.pages.view.subviews.compactMap { $0 as? PageSlot }
        for (slot, side) in zip(slots, ["left page", "right page"]) {
            let title = slot.page.titleView
            let spoken = (slot.page.page.accessibilityChildren() ?? []).compactMap { $0 as? NSTextFieldCell }
            #expect(spoken.count == 1 && spoken.first === title.cell)
            #expect(title.accessibilityLabel()?.hasSuffix(", \(side)") == true)
            #expect(slot.page.page.accessibilityLabel()?.hasSuffix(", \(side)") == true)
            let middle = bench.window.convertPoint(toScreen: title.convert(NSPoint(x: title.bounds.midX, y: title.bounds.midY), to: nil))
            #expect(slot.page.page.accessibilityHitTest(middle) as? NSTextFieldCell === title.cell)
            // The strip repeats the name for the eye only.
            #expect(!slot.strip.name.isSpoken)
            #expect(slot.strip.closing.accessibilityLabel()?.hasPrefix("Close \(side), ") == true)
        }
    }

    @Test("The line between the pages goes where it is dragged, never too far, and says where it is")
    func sharing() throws {
        let bench = try bench(), pages = bench.pages
        pages.leastWidth = { 460 }
        var chosen = 0
        pages.onShare = { chosen += 1 }
        func left() -> CGFloat {
            bench.window.layoutIfNeeded()
            return pages.view.subviews.compactMap { $0 as? PageSlot }.map(\.frame.width).first ?? 0
        }
        pages.divider.onDrag(700)
        #expect(left() == 700)
        pages.divider.onDrag(5000)
        #expect(left() == 839)
        pages.divider.onDrag(-20)
        #expect(left() == 460)
        #expect(pages.divider.accessibilityValue() as? Int == 35)
        #expect(pages.divider.accessibilityPerformIncrement())
        #expect(left() > 500)
        pages.divider.onEven()
        #expect(left() == 650 && chosen == 5)
    }

    @Test("A chapter can be dropped on the right half of one page, and on either of two")
    func zones() throws {
        let bench = try bench(), pages = bench.pages
        #expect(pages.zone(at: 100)?.name == "Open here" && pages.zone(at: 100)?.frame.width == 650)
        #expect(pages.zone(at: 1200)?.frame.minX == 651)
        pages.removeOther()
        #expect(pages.zone(at: 100) == nil)
        #expect(pages.zone(at: 1200)?.name == "Open beside" && pages.zone(at: 1200)?.frame.minX == 650)
    }
}
