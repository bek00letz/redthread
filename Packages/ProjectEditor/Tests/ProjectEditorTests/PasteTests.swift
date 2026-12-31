import AppKit
import InventedText
import ProjectFile
import ProjectModel
import ProjectSession
import Testing
@testable import ProjectEditor

/// Words and pictures arrive whole, or it is said what stayed behind.
@Suite("Pasting and dropping", .serialized) @MainActor
struct PasteTests {
    /// Everything a reader could see in a project: text, notes, captions and descriptions of pictures.
    private static func words(_ blocks: [TextBlock]) -> String {
        blocks.map { block in
            block.inlines.map { inline in
                switch inline {
                case .text(let text, _): text.string
                case .footnote(let note): "‹" + words(note.content) + "›"
                case .picture(let picture): "«" + picture.alternativeText.string + "|" + words(picture.caption) + "»"
                case .unknown: "¿"
                }
            }.joined()
        }.joined(separator: "\n")
    }

    private static func words(_ project: Project) -> String { project.outline.all.compactMap { project.sections[$0] }.map { words($0.blocks) }.joined(separator: "\n") }

    private func illustrated() throws -> Bench {
        let sample = try InventedText.notesAndPictures()
        return try Bench(sample.project, section: sample.project.outline.all[1], pictures: sample.pictures)
    }

    private func copyAll(_ bench: Bench) {
        bench.page.selectAll(nil)
        bench.board.clearContents()
        _ = bench.page.writeSelection(to: bench.board, types: bench.page.writablePasteboardTypes)
    }

    // MARK: Between two books

    @Test("A picture arrives in another book with its file, its description and its caption, by paste and by drop", arguments: [false, true])
    func pictures(_ isDrop: Bool) async throws {
        let one = try illustrated(), two = try Bench()
        var said: [String] = []
        two.editor.onLeftBehind = { said.append($0) }
        copyAll(one)
        let before = two.session.project
        func arrive() {
            if isDrop {
                #expect(two.editor.dragged { two.page.readSelection(from: one.board) })
            } else {
                #expect(two.page.readSelection(from: one.board))
            }
            two.check()
        }
        arrive()
        #expect(Self.words(two.current.blocks).contains(Self.words(one.current.blocks)))
        // One picture of the sample has lost its file in its own book. That one can't arrive, and it is said.
        let gone = one.session.package.missingPictures()
        #expect(gone.count == 1 && two.session.package.missingPictures() == gone)
        #expect(said == ["The file of 1 picture is missing, so only its description is here."])
        for name in one.session.project.pictures.subtracting(gone) {
            #expect(try two.session.package.picture(name) == one.session.package.picture(name))
        }
        #expect(two.session.undoName == (isDrop ? "Move text" : "Paste"))
        #expect(two.session.undo() && two.session.project == before)
        #expect(two.session.redo())

        // Twice there, stored once.
        arrive()
        let folder = FileManager.default.temporaryDirectory.appending(path: "paste-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var package = two.session.package
        try package.save(to: folder.appending(path: "Two"))
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.appending(path: "Two/assets").path).count == 1)
        let opened = try ProjectPackage.open(folder.appending(path: "Two"))
        #expect(opened.project == two.session.project && opened.missingPictures() == gone && opened.checkPictures().isEmpty)
    }

    @Test("A file that isn't the picture it says it is stays out")
    func forged() throws {
        let one = try illustrated(), two = try Bench()
        let fragment = try one.session.project.copy(0..<one.current.length - 1, in: one.current.id)
        one.board.clearContents()
        #expect(one.editor.clipboard.write(fragment, as: one.editor.clipboard.type, to: one.board) { _ in Data("something else".utf8) })
        #expect(two.page.readSelection(from: one.board))
        two.check()
        #expect(two.session.package.missingPictures() == fragment.assets)
    }

    @Test("Random copies between two books: page, project and pictures always agree", arguments: 0..<24 as Range<UInt64>)
    func between(_ seed: UInt64) throws {
        var dice = InventedText.Dice(31_000 + seed)
        let books = [try illustrated(), try Bench(try InventedText.novel())]
        let starts = books.map(\.session.project), gone = books[0].session.package.missingPictures()
        let board = books[0].board
        board.clearContents()
        var taken: Fragment?
        for step in 0..<90 {
            let bench = books[Int.random(in: 0...1, using: &dice)], length = bench.editor.storage.length
            func place() -> Int { bench.safe(Int.random(in: 0..<length, using: &dice)) }
            let action: String
            switch Int.random(in: 0..<12, using: &dice) {
            case 0...3:
                let ends = [place(), place()].sorted()
                guard ends[0] < ends[1] else { continue }
                bench.select(ends[0], ends[1] - ends[0])
                taken = try bench.session.project.copy(ends[0]..<ends[1], in: bench.editor.section)
                board.clearContents()
                #expect(bench.page.writeSelection(to: board, types: bench.page.writablePasteboardTypes))
                let isCut = Int.random(in: 0...3, using: &dice) == 0
                if isCut { bench.type("") }
                action = isCut ? "cut" : "copy"
            case 4...7:
                guard let taken else { continue }
                let at = place()
                bench.select(at)
                let old = Self.words(bench.current.blocks), text = bench.text
                #expect(bench.page.readSelection(from: board))
                // The words of the page: what was there, with what was taken in between.
                let plain = taken.lines.map { line in line.inlines.map { if case .text(let text, _) = $0 { text.string } else { "\u{FFFC}" } }.joined() }.joined(separator: "\n")
                let expected = (text as NSString).replacingCharacters(in: NSRange(location: at, length: 0), with: plain)
                #expect(bench.text.utf16.elementsEqual(expected.utf16), "seed \(seed), step \(step)")
                // And with them every word inside a note or beside a picture.
                let new = Self.words(bench.current.blocks)
                let inside = Self.words(taken.lines.map { TextBlock(header: BlockHeader(id: BlockID(UUID())), inlines: $0.inlines) })
                #expect(new.count == old.count + inside.count, "seed \(seed), step \(step)")
                action = "paste"
            case 8:
                guard let taken else { continue }
                let notes = bench.current.blocks.flatMap(\.inlines).compactMap { if case .footnote(let note) = $0 { note } else { nil } }
                guard let note = notes.randomElement(using: &dice) else { continue }
                let id = bench.editor.section
                try bench.session.change("Paste") { project, ids in
                    try project.paste(taken, replacing: 0..<0, inNote: note.id, of: id, ids: &ids)
                    return nil
                }
                // Nothing brings the files here, so a picture may be without one. Take it back again.
                let content = try #require(bench.current.footnote(note.id)).note.content
                let isFlat = content.allSatisfy { $0.inlines.allSatisfy { if case .footnote = $0 { false } else { true } } }
                #expect(isFlat)
                bench.check("seed \(seed), step \(step), paste in note")
                #expect(bench.session.undo())
                action = "paste in note"
            case 9: if bench.session.history.past.count > 1 { bench.session.undo() }; action = "undo"
            case 10: bench.session.redo(); action = "redo"
            default: bench.select(place()); bench.type("salt "); action = "type"
            }
            bench.check("seed \(seed), step \(step), \(action)")
            #expect(books.allSatisfy { $0.session.package.missingPictures().isSubset(of: gone) }, "seed \(seed), step \(step), \(action)")
        }
        for (bench, start) in zip(books, starts) {
            while bench.session.history.past.count > 1, bench.session.undo() {}
            #expect(bench.session.project == start, "seed \(seed)")
        }
    }

    @Test("Every character arrives and is saved as it is, one by one, typed or pasted", arguments: [
        "e\u{301}\u{301}\u{301}", String(repeating: "\u{301}", count: 500), "\u{200D}", "a\u{FEFF}b", "\u{202E}abc\u{202C}", "\u{E000}\u{10FFFF}",
        "🏳️‍🌈\u{200D}", "\u{1F1E6}", "é e\u{301}", "\u{A0}", "a\u{2028}b", "\t\t", "\u{1100}\u{1161}\u{11A8}", "a\u{0}\u{1}b",
    ])
    func exact(_ text: String) throws {
        for isPaste in [false, true] {
            let bench = try Bench()
            bench.type("AB")
            bench.select(1)
            if isPaste {
                bench.board.clearContents()
                bench.board.setString(text, forType: .string)
                #expect(bench.page.readSelection(from: bench.board))
            } else {
                bench.type(text)
            }
            bench.check()
            let folder = FileManager.default.temporaryDirectory.appending(path: "exact-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: folder) }
            var package = ProjectPackage(project: bench.session.project)
            try package.save(to: folder)
            let saved = try #require(ProjectPackage.open(folder).project.sections[bench.editor.section]).plainText
            // By scalars, because to Swift an A with an accent after it is not an A any more.
            for words in [bench.text, saved, bench.page.string.trimmingCharacters(in: .newlines)] {
                #expect(Array(words.trimmingCharacters(in: .newlines).unicodeScalars) == Array(("A" + text + "B").unicodeScalars), "paste \(isPaste)")
            }
        }
    }

    @Test("A line break alone is pasted too, however the other app writes it", arguments: ["\n", "\r", "\r\n", "\u{2029}"])
    func lineBreak(_ text: String) throws {
        for hasLooks in [false, true] {
            let bench = try Bench()
            bench.type("AB")
            bench.select(1)
            bench.board.clearContents()
            if hasLooks { bench.board.setData(Data(#"{\rtf1\ansi\par}"#.utf8), forType: .rtf) }
            bench.board.setString(text, forType: .string)
            #expect(bench.page.readSelection(from: bench.board))
            #expect(bench.text == "A\nB\n")
            bench.check()
        }
    }

    // MARK: From other apps

    private struct Arrived {
        var text: String
        var words: String
        var said: String
        var bench: Bench
    }

    private func arrive(_ contents: [(NSPasteboard.PasteboardType, Data)]) throws -> Arrived {
        let bench = try Bench()
        var said = ""
        bench.editor.onLeftBehind = { said += $0 }
        bench.board.clearContents()
        for (type, data) in contents { #expect(bench.board.setData(data, forType: type)) }
        #expect(bench.page.readSelection(from: bench.board))
        bench.check()
        return Arrived(text: bench.text, words: Self.words(bench.current.blocks), said: said, bench: bench)
    }

    @Test("Rich text from a word processor: every word arrives, or it is said what didn't", arguments: [
        (#"Before{\super\chftn{\footnote\pard\plain {\super\chftn} NOTEWORDS {\i here}.}} after."#, "Before‹NOTEWORDS here.› after.", ""),
        (#"Before{\footnote\ftnalt AN {\b END} NOTE\par SECOND\par}."#, "Before‹AN END NOTE\nSECOND›.", ""),
        (#"Start\par\trowd\cellx3000\cellx6000 CELLONE\intbl\cell CELLTWO\intbl\cell\row\pard End"#, "Start\nCELLONE\nCELLTWO\nEnd", ""),
        (#"Text{\*\atnid AB}{\*\atnauthor Ann}\chatn{\*\annotation{\*\atnref 1}COMMENTWORDS} more"#, "Text more", "1 comment didn’t come across. It’s still in the original."),
        (#"Seen {\v HIDDEN WORDS} seen"#, "Seen  seen", "1 hidden passage didn’t come across. It’s still in the original."),
        (#"Seen\v HIDDEN {\b WORDS}\v0  seen"#, "Seen seen", "1 hidden passage didn’t come across. It’s still in the original."),
        (#"Keep {\deleted GONEWORDS}rest"#, "Keep rest", "1 deleted passage didn’t come across. It’s still in the original."),
        (#"One {\shp{\*\shpinst\shpleft1{\sp{\sn shapeType}{\sv 202}}{\shptxt \pard BOXWORDS\par MORE\par}}{\shprslt{\*\do\dptxbx{\dptxbxtext BOXWORDS\par}}}}line\par two"#, "One line\nBOXWORDS\nMORE\ntwo", ""),
        (#"{\shp{\*\shpinst{\sp{\sn gtextUNICODE}{\sv LETTERING}}}}x"#, "x\nLETTERING", ""),
        (#"{\shp{\*\shpinst{\sp{\sn shapeType}{\sv 5}}}}x"#, "x", "1 drawing or chart didn’t come across. It’s still in the original."),
        (#"{\field{\*\fldinst HYPERLINK "http://example.org"}{\fldrslt LINKWORDS{\footnote NOTE}}} x"#, "LINKWORDS‹NOTE› x", ""),
        (#"{\field{\*\fldinst FORMDROPDOWN{\*\formfield{\fftype2\ffres1{\*\ffname D}{\*\ffl north}{\*\ffl south}}}}{\fldrslt }}."#, "south.", "1 drop-down list didn’t come across. It’s still in the original."),
        (#"{\mmath{\*\moMath{\*\moMathPr{\mctrlPr\f0}}{\mr\mscr0 x=1}}} is so"#, "x=1 is so", ""),
        (#"{\header PAGE HEAD}Text{\*\newthing UNHEARD OF}{\*\generator Nobody;}{\*\atrfstart 5}"#, "Text", "1 page header or footer and 1 unknown item didn’t come across. They’re still in the original."),
        (#"\'e9\u1071?{\uc1\u8212\'97}{\f1\'c0}"#, "éЯ—А", ""),
        (#"{\*\shppict{\pict\pngblip 89504e47}}{\nonshppict{\pict\wmetafile8 0100}}."#, ".", "1 unreadable picture didn’t come across. It’s still in the original."),
    ])
    func rich(_ rtf: String, _ words: String, _ said: String) throws {
        let whole = #"{\rtf1\ansi\ansicpg1252\deff0{\fonttbl{\f0 Times New Roman;}{\f1\fcharset204 Times New Roman;}}{\info{\title NOBODY SEES}}"# + rtf + "}"
        let result = try arrive([(.rtf, Data(whole.utf8))])
        #expect(result.words == words)
        #expect(result.said == said)
    }

    @Test("Pictures arrive from rich text, from a page and by themselves")
    func foreignPictures() throws {
        let picture = InventedText.drawing(width: 40, height: 30), name = try #require(AssetName(data: picture, fileExtension: "png"))
        let digits = picture.map { String(format: "%02x", $0) }.joined()
        let rich = #"{\rtf1\ansi A {\*\shppict{\pict{\*\picprop{\sp{\sn wzDescription}{\sv A small boat}}}\pngblip "# + digits + "}}{\\nonshppict{\\pict\\wmetafile8 01}} B}"
        let binary = Data(#"{\rtf1\ansi A {\pict\pngblip\bin\#(picture.count) "#.utf8) + picture + Data("} B}".utf8)
        let attachment = NSTextAttachment()
        attachment.fileWrapper = FileWrapper(regularFileWithContents: picture)
        attachment.fileWrapper?.preferredFilename = "boat.png"
        let shown = NSMutableAttributedString(string: "A ")
        shown.append(NSAttributedString(attachment: attachment))
        shown.append(NSAttributedString(string: " B"))
        let flat = try #require(shown.rtfd(from: NSRange(location: 0, length: shown.length)))
        let page = Data("<meta charset='utf-8'>A <img alt=\"A small boat\" src=\"data:image/png;base64,\(picture.base64EncodedString())\"> B".utf8)
        for (type, data, words) in [
            (.rtf, Data(rich.utf8), "A «A small boat|» B"), (.rtf, binary, "A «|» B"), (.init("com.apple.flat-rtfd"), flat, "A «|» B"),
            (.html, page, "A «A small boat|» B"), (.png, picture, "«|»"),
        ] as [(NSPasteboard.PasteboardType, Data, String)] {
            let result = try arrive([(type, data)])
            #expect(result.words == words && result.said.isEmpty, "\(type.rawValue)")
            #expect(try result.bench.session.package.picture(name) == picture, "\(type.rawValue)")
        }
    }

    @Test("Where the same text is offered twice, the one with its notes is taken, and pictures only the other has are named")
    func twice() throws {
        let attachment = NSTextAttachment()
        attachment.fileWrapper = FileWrapper(regularFileWithContents: InventedText.drawing(width: 40, height: 30))
        attachment.fileWrapper?.preferredFilename = "boat.png"
        let shown = NSMutableAttributedString(string: "Salt water")
        let words = NSRange(location: 0, length: shown.length)
        let flatType = NSPasteboard.PasteboardType("com.apple.flat-rtfd")
        let noted = Data(#"{\rtf1\ansi Salt{\footnote From the sea.} water}"#.utf8)
        let text = try arrive([(flatType, try #require(shown.rtfd(from: words))), (.rtf, noted)])
        #expect(text.words == "Salt‹From the sea.› water" && text.said.isEmpty)
        shown.append(NSAttributedString(attachment: attachment))
        let all = NSRange(location: 0, length: shown.length), flat = try #require(shown.rtfd(from: all))
        let both = try arrive([(flatType, flat), (.rtf, noted)])
        #expect(both.words == "Salt‹From the sea.› water" && both.said == "1 unreadable picture didn’t come across. It’s still in the original.")
        let same = try arrive([(flatType, flat), (.rtf, try #require(shown.rtf(from: all)))])
        #expect(same.words == "Salt water«|»" && same.said.isEmpty)
    }

    @Test("A web page brings its words, its italics and nothing that would have to be fetched")
    func page() throws {
        let html = """
            <meta charset='utf-8'><style>p { color: red }</style><script>var x = "NEVER"</script><b style="font-weight:normal"><h2>The tide</h2>\
            <p>It came  in\n <em>slowly</em>, and <span style="font-weight:700">took</span> the chairs.<br>All of them.</p>\
            <ul><li>one</li><li>two</li></ul><table><tr><td>left</td><td>right</td></tr></table><img src="https://example.org/a.png" alt="A chair"><img src="https://example.org/dot.gif" width="1" height="1"></b>
            """
        let result = try arrive([(.html, Data(html.utf8)), (.string, Data("not this".utf8))])
        #expect(result.words == "The tide\nIt came in slowly, and took the chairs.\u{2028}All of them.\none\ntwo\nleft\nright")
        #expect(result.said == "1 linked picture didn’t come across. It’s still in the original.")
        #expect(result.bench.current.blocks[1].inlines.compactMap { if case .text(let text, let marks) = $0, marks != .none { text.string } else { nil } } == ["slowly", "took"])
        #expect(result.bench.current.blocks[1].inlines.contains(.text("took", Marks(styles: [.strong]))))
    }

    @Test("A copied picture is the picture, also when a page with a link to it is offered first")
    func linked() throws {
        let picture = InventedText.drawing(width: 40, height: 30)
        let result = try arrive([(.html, Data("<img src=\"https://example.org/a.png\">".utf8)), (.png, picture)])
        #expect(result.words == "«|»" && result.said.isEmpty)
        let alone = try arrive([(.html, Data("<img src=\"https://example.org/a.png\">".utf8))])
        #expect(alone.words == "" && alone.said == "1 linked picture didn’t come across. It’s still in the original.")
    }

    // MARK: Into a footnote

    private func openNote(_ bench: Bench, _ body: (NoteEditor, FootnoteID) throws -> Void) throws {
        var position = 0
        for block in bench.current.blocks {
            for inline in block.inlines {
                if case .footnote(let note) = inline {
                    #expect(bench.editor.openNote(at: position))
                    let editor = try #require(bench.editor.note)
                    try body(editor, note.id)
                    editor.close()
                    return
                }
                position += inline.length
            }
            position += 1
        }
        Issue.record("no footnote")
    }

    @Test("A footnote takes everything: a note in brackets, a picture as a picture, a heading as a paragraph")
    func intoNote() throws {
        let one = try illustrated(), two = try illustrated()
        one.select(0)
        one.editor.setElement(try #require(ProjectForm.named(one.session.project.form).elements.first { $0.kind == .heading }))
        #expect(one.current.blocks[0].kind == .heading)
        copyAll(one)
        try openNote(two) { editor, note in
            var said: [String] = []
            two.editor.onLeftBehind = { said.append($0) }
            let before = two.session.project
            editor.page.setSelectedRange(NSRange(location: 0, length: 0))
            #expect(editor.page.readSelection(from: one.board))
            let content = try #require(two.current.footnote(note)).note.content
            #expect(Self.words(content) == """
                The chart had been drawn from memory [By whom, nobody has ever said.], and memory had moved the lighthouse a little to the left.
                «A small boat on a calm sea under a low sun|The crossing, as it was remembered.»
                Ansgar folded it along the old lines. [They no longer met in the middle, which is how he knew it had been opened.] On the back there had once been a second drawing.
                «The second drawing|»
                Whatever stood beside it was not in his hand: ¿ and then nothing more.By whom, nobody has ever said.
                """)
            #expect(content.allSatisfy { $0.kind == .paragraph })
            #expect(said == ["The file of 1 picture is missing, so only its description is here."])
            #expect(editor.page.string == content.map(\.plainText).joined(separator: "\n") + "\n")
            #expect(two.session.project.problems().isEmpty)
            #expect(two.session.undoName == "Paste" && two.session.undo() && two.session.project == before)
            #expect(editor.page.string == "By whom, nobody has ever said.\n")
        }
    }

    @Test("The titles and notes of whole scenes are named where they can't go, and come along where they can")
    func scenes() throws {
        let project = try InventedText.novel()
        let one = try Bench(project, section: project.sections.values.first { $0.title == "The crossing" }?.id), two = try illustrated()
        let scene = one.current.scenes[1].id
        try one.session.change("Name") { project, _ in
            try project.updateScene(scene) { $0.title = "Low water"; $0.note = "She lies here." }
            return nil
        }
        copyAll(one)
        var said: [String] = []
        two.editor.onLeftBehind = { said.append($0) }
        try openNote(two) { editor, _ in #expect(editor.page.readSelection(from: one.board)) }
        #expect(said == ["2 scene titles and 1 note about a scene didn’t come across. They’re still in the original."])
        #expect(two.page.readSelection(from: one.board))
        two.check()
        #expect(said.count == 1)
        #expect(two.current.scenes.contains { $0.header.record.title == "Low water" && $0.header.record.note == "She lies here." })
    }

    @Test("What is copied in a footnote brings its pictures and looks along")
    func outOfNote() throws {
        let bench = try illustrated()
        copyAll(bench)
        try openNote(bench) { editor, note in
            #expect(editor.page.readSelection(from: bench.board))
            editor.page.selectAll(nil)
            let other = try Bench()
            other.board.clearContents()
            #expect(editor.page.writeSelection(to: other.board, types: editor.page.writablePasteboardTypes))
            #expect(other.page.readSelection(from: other.board))
            other.check()
            #expect(Self.words(other.current.blocks).hasPrefix(Self.words(try #require(bench.current.footnote(note)).note.content)))
            #expect(other.session.package.missingPictures().count == 1)
        }
    }

    @Test("Plain text has the words of notes and captions in brackets, for every place that takes nothing else")
    func plain() throws {
        let one = try illustrated(), two = try Bench()
        copyAll(one)
        two.editor.pastePlain(from: one.board)
        two.check()
        #expect(two.text.contains("from memory [By whom, nobody has ever said.], and memory"))
        #expect(two.text.contains("[The crossing, as it was remembered.]") && two.text.contains("[The second drawing]"))
    }

    @Test("Without its looks, text from another app still has its notes, and its own way with lists where nothing is missing")
    func plainFromElsewhere() throws {
        func arrive(_ rtf: String, _ string: String, inNote: Bool = false) throws -> (String, String) {
            let bench = try inNote ? illustrated() : Bench()
            var said = ""
            bench.editor.onLeftBehind = { said += $0 }
            bench.board.clearContents()
            bench.board.setData(Data((#"{\rtf1\ansi "# + rtf + "}").utf8), forType: .rtf)
            bench.board.setString(string, forType: .string)
            bench.editor.pastePlain(from: bench.board)
            bench.check()
            return (bench.text, said)
        }
        let noted = try arrive(#"Salt{\footnote From the sea.} water"#, "Salt water")
        #expect(noted.0.hasPrefix("Salt [From the sea.] water") && noted.1.isEmpty)
        let listed = try arrive(#"{\pntext\bullet\tab}one\par two{\*\annotation hm}"#, "•\tone\n•\ttwo")
        #expect(listed.0.hasPrefix("•\tone\n•\ttwo") && listed.1 == "1 comment didn’t come across. It’s still in the original.")
    }
}
