import Foundation
import ProjectModel
import Testing
@testable import WordFiles

/// Scripts as Fountain files, out and in. Every script here is invented.
@Suite("Fountain")
struct FountainTests {
    typealias Line = (kind: BlockKind, words: String)

    /// The lines of a file, and what is said about it.
    private func read(_ text: String) throws -> (lines: [Line], project: Project, report: WordReport) {
        let manuscript = try WordManuscript.readFountain(Data(text.utf8))
        var ids = IdentityMaker.repeatable(7)
        let made = try manuscript.makeProject(manuscript.structure(), ids: &ids)
        #expect(made.project.problems() == [] && made.project.form == .screenplay)
        return (Self.lines(made.project), made.project, made.report)
    }

    private static func lines(_ project: Project) -> [Line] {
        project.outline.sections(in: .body).flatMap { project.sections[$0]!.blocks }.map { ($0.kind, $0.plainText) }
    }

    private func same(_ lines: [Line], _ others: [Line]) -> Bool { lines.elementsEqual(others) { $0.kind == $1.kind && ExactString($0.words) == ExactString($1.words) } }

    private func script(_ lines: [Line], form: FormID = .screenplay) throws -> Project {
        var ids = IdentityMaker.repeatable(3), project = Project(id: ids.make(), form: form)
        let id = try project.addSection(role: ProjectForm.named(form).bodyRoles[0], ids: &ids)
        let blocks = lines.map { TextBlock(id: ids.make(), kind: $0.kind, text: ExactString($0.words)) }
        try project.setSection(ProjectSection(header: project.sections[id]!.header, scenes: [ProjectScene(id: ids.make(), blocks: blocks)]))
        return project
    }

    // MARK: Coming in

    @Test("every kind of line, and what is only for whoever writes")
    func reading() throws {
        let file = try read("""
            Title: The _late_ ferry
            Credit: Written by
            Author: Orsolya Venn
            Draft date: spring
            Colour: blue

            FADE IN:

            # The first evening

            = Ilse waits, and nobody comes.

            INT. FERRY HOUSE - NIGHT #12A#
            Rain on the window. [[Is it autumn?]]
            The lamp *smokes*.

            ILSE (O.S.)
            (quietly)
            Who left the **lamp** on?
              
            Somebody did.

            @McAllen ^
            ~Row, row, over the water

            !BANG.

            > THE END <

            /* A scene nobody needs.

            INT. CELLAR - DAY */

            CUT TO:

            ===

            .The quay
            ... and then nothing.
            """)
        #expect(file.project.title == "The late ferry" && file.project.author == "Orsolya Venn")
        #expect(same(file.lines, [
            (.action, "FADE IN:"), (.sceneHeading, "INT. FERRY HOUSE - NIGHT"), (.action, "Rain on the window. \u{2028}The lamp smokes."),
            (.cue, "ILSE (O.S.)"), (.parenthetical, "quietly"), (.dialogue, "Who left the lamp on?"), (.dialogue, ""), (.dialogue, "Somebody did."),
            (.cue, "McAllen"), (.dialogue, "Row, row, over the water"), (.action, "BANG."), (.action, "THE END"), (.transition, "CUT TO:"),
            (.sceneHeading, "The quay"), (.action, "... and then nothing."),
        ]), "\(file.lines)")
        func said(_ subject: WordReport.Subject) -> [String] { file.report[subject]?.items.map(\.text) ?? [] }
        #expect(said(.scriptNotes) == ["Is it autumn?"] && said(.synopses) == ["Ilse waits, and nobody comes."])
        #expect(said(.scriptSections) == ["The first evening"] && said(.sceneNumbers) == ["12A"] && said(.documentDetails) == ["Colour: blue"])
        #expect(said(.setAside) == ["A scene nobody needs.\n\nINT. CELLAR - DAY"])
        #expect([.dualDialogue, .lyrics, .alignment, .pageBreaks].allSatisfy { file.report.count($0) == 1 })
        #expect(file.report[.scriptNotes]?.items.first?.place?.near.hasPrefix("Rain on the window.") == true)
        #expect(file.report.lines(.leftOut).reduce(0) { $0 + $1.count } == 6)
        // Every heading begins a scene, and says so.
        #expect(file.project.sections[file.project.outline.sections(in: .body)[0]]?.scenes.count == 3)
        // What stands on the title page beside title and name is a page of its own.
        let page = try #require(file.project.outline.sections(in: .front).first.flatMap { file.project.sections[$0] })
        #expect(page.header.role == .titlePage && page.title == "The late ferry" && page.blocks.map(\.plainText) == ["Written by", "Orsolya Venn", "spring"])
    }

    @Test("bold, italics and underline, and signs that are only letters", arguments: [
        ("*a* **b** ***c*** _d_", "a b c d", ["a": "i", "b": "b", "c": "ib", "d": "u"]),
        ("_*a*_ **b *c* b**", "a b c b", ["a": "iu", "b": "b", "c": "ib"]),
        ("2 * 3 * 4", "2 * 3 * 4", [:]), ("a *b", "a *b", [:]), (#"\*a\* and \_b\_"#, "*a* and _b_", [:]),
        ("****", "****", [:]), ("__x__", "__x__", [:]), ("*a ***b**", "*a *b", ["b": "b"]), (#"C:\tide"#, #"C:\tide"#, [:]),
        ("*a***b**", "ab", ["a": "i", "b": "b"]), ("_two words_", "two words", ["t": "u", "w": "u", "o": "u", " ": "u", "r": "u", "d": "u", "s": "u"]),
    ])
    func emphasis(_ raw: String, _ words: String, _ looks: [String: String]) {
        let letters = Fountain.read(raw)
        #expect(letters.words == words)
        for letter in letters {
            let look = [(Fountain.Look.italic, "i"), (.bold, "b"), (.underline, "u")].filter { letter.look.contains($0.0) }.map(\.1).joined()
            let expected = looks[String(letter.scalar)] ?? (letter.isSpace ? look : "")
            #expect(look == expected, "\(letter.scalar) in \(raw)")
        }
    }

    @Test("a file without a title page, and one that only looks as if it had one")
    func titlePage() throws {
        #expect(try same(read("FADE IN:\n\nRain.").lines, [(.action, "FADE IN:"), (.action, "Rain.")]))
        #expect(try same(read("Ilse: she waits.").lines, [(.action, "Ilse: she waits.")]))
        let plain = try read("Title:\n    THE LATE\n    FERRY\nAuthors:\n    Orsolya Venn\n    Tam Okoro\n\nRain.")
        #expect(plain.project.title == "THE LATE FERRY" && plain.project.author == "Orsolya Venn, Tam Okoro" && plain.lines.count == 1)
        #expect(plain.project.outline.sections(in: .front) == [] && !plain.report.hasLosses)
        // Written by the app, a first line like that is no title page either.
        let file = FountainExport.make(from: try script([(.action, "Title: she reads it aloud.")])).text
        #expect(try same(read(file).lines, [(.action, "Title: she reads it aloud.")]), "\(file)")
    }

    @Test("acts begin where the file says so")
    func acts() throws {
        let file = try read("# Act 1\n\nINT. BOAT - DAY\n\nRain.\n\n===\n\n# Act Two: The tide\n\n## A sequence\n\nEXT. QUAY - DAY\n\nSun.\n")
        let acts = file.project.outline.sections(in: .body).compactMap { file.project.sections[$0] }
        #expect(acts.map(\.header.role) == [.act, .act] && acts.map(\.title) == ["", "Act Two: The tide"] && acts.map(\.scenes.count) == [1, 1])
        #expect(file.report[.scriptSections]?.items.map(\.text) == ["A sequence"] && file.report.count(.pageBreaks) == 0)
    }

    @Test("other line ends, older letters, and files that are none")
    func files() throws {
        let words: [Line] = [(.sceneHeading, "INT. CAFÉ - DAY"), (.action, "Rain.")]
        for end in ["\n", "\r\n", "\r"] { #expect(try same(read(["INT. CAFÉ - DAY", "", "Rain.", ""].joined(separator: end)).lines, words)) }
        for data in ["\u{FEFF}INT. CAFÉ - DAY\n\nRain.".data(using: .utf8), "INT. CAFÉ - DAY\n\nRain.".data(using: .utf16), "INT. CAFÉ - DAY\n\nRain.".data(using: .windowsCP1252)] {
            let manuscript = try WordManuscript.readFountain(#require(data))
            #expect(manuscript.paragraphs.map(\.text) == words.map(\.words))
        }
        #expect(throws: WordFileError.empty) { try WordManuscript.readFountain(Data(" \n\n".utf8)) }
        #expect(throws: WordFileError.empty) { try WordManuscript.readFountain(Data()) }
        #expect(throws: WordFileError.notFountain) { try WordManuscript.readFountain(Data([0x50, 0x4B, 3, 4, 0, 0, 1])) }
    }

    @Test("one broken place is one broken place, and is named")
    func broken() throws {
        let text = "Title: Éva\n\nINT. CAFÉ - DAY\n\nÉva’s naïve café – señor.\n\nILSE\nNo\u{1}.\n"
        func data(_ encoding: String.Encoding, _ damage: [UInt8]) throws -> Data {
            let parts = text.components(separatedBy: "\u{1}")
            return try #require(parts[0].data(using: encoding)) + damage + #require(parts[1].data(using: encoding))
        }
        for (encoding, damage) in [(.utf8, [0xC3]), (.utf8, [0xE2, 0x80]), (.utf8, [0xE9]), (.utf16LittleEndian, [0x00, 0xD8]), (.utf16BigEndian, [0xDC, 0x00]), (.utf32LittleEndian, [0, 0, 0x22, 0])] as [(String.Encoding, [UInt8])] {
            let file = try WordManuscript.readFountain(data(encoding, damage))
            #expect(file.paragraphs.map(\.text) == ["INT. CAFÉ - DAY", "Éva’s naïve café – señor.", "ILSE", "No\u{FFFD}."], "\(encoding)")
            #expect(file.title == "Éva")
            let line = try #require(file.report[.brokenLetters])
            #expect(line.count == 1 && line.outcome == .leftOut && line.items.map(\.place?.near) == ["No\u{FFFD}."])
            #expect(line.sentence == "1 letter in the file is damaged and could not be read. In its place stands \u{FFFD}.")
            #expect(file.report[.guessedLetters] == nil)
        }
        // A zero, in every kind that has one byte for A.
        for encoding in [String.Encoding.utf8, .windowsCP1252, .ascii] {
            let words = encoding == .ascii ? "Rain on the window, and nobody there to see any of it." : "Rain on the café, and nobody there to see the señor."
            let file = try WordManuscript.readFountain(#require(words.data(using: encoding)) + [0])
            #expect(file.paragraphs.map(\.text) == [words + "\u{FFFD}"] && file.report.count(.brokenLetters) == 1, "\(encoding)")
        }
        // The last letter of a file that was cut off.
        #expect(try WordManuscript.readFountain(#require("Rain é".data(using: .utf16LittleEndian)).dropLast()).paragraphs.map(\.text) == ["Rain \u{FFFD}"])
        #expect(try WordManuscript.readFountain(Data("Éva waits.".utf8)).report[.brokenLetters] == nil)
    }

    @Test("wide files are read with and without the sign they begin with")
    func wide() throws {
        for words in ["Éva’s “naïve” café. 🧂", "Она ждёт у окна.", "彼女は 待っている"] {
            for encoding in [String.Encoding.utf8, .utf16, .utf16LittleEndian, .utf16BigEndian, .utf32, .utf32LittleEndian, .utf32BigEndian] {
                let file = try WordManuscript.readFountain(#require("INT. CAFÉ - DAY\n\n\(words)\n".data(using: encoding)))
                #expect(file.paragraphs.map(\.text) == ["INT. CAFÉ - DAY", words] && file.report[.guessedLetters] == nil, "\(encoding)")
            }
        }
    }

    @Test("files of old Macs and Windows are read as they were meant, and the app says that it had to work it out")
    func older() throws {
        func named(_ name: CFStringEncodings) -> String.Encoding { .init(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(name.rawValue))) }
        let western = [
            "INT. CAFÉ - DAY", "Éva’s “naïve” café.", "It’s late. Don’t.", "“Yes,” she says.", "She waits—no, runs.", "INT. KÜCHE - TAG", "Ein schönes Mädchen geht über die Straße.",
            "El niño corre. ¿Dónde está mamá?", "« Été », dit-il. Ça va, garçon ? Où êtes-vous ?", "À bientôt, chère Zoë…",
        ]
        let mac = ["Ona czeka. Żółć, gęś i łódź. Już idę."], cyrillic = ["ИНТ. КУХНЯ - ДЕНЬ", "Она ждёт у окна."]
        let files: [([String], [String.Encoding])] = [
            (western, [.windowsCP1252, .macOSRoman]), (mac + ["Ő már várta a hűvös esőt."], [.windowsCP1250, named(.macCentralEurRoman)]), (cyrillic, [.windowsCP1251, named(.macCyrillic)]),
            (["彼女は窓のそばで待っている。"], [.shiftJIS]), (["Η θάλασσα είναι ήρεμη."], [.windowsCP1253]),
        ]
        for (lines, encodings) in files {
            for encoding in encodings {
                // Each alone, so that nothing else in the file helps.
                for line in lines {
                    let file = try WordManuscript.readFountain(#require(("!" + line + "\n").data(using: encoding)))
                    #expect(file.paragraphs.map(\.text) == [line], "\(encoding)")
                    #expect(file.report.count(.guessedLetters) == 1)
                }
            }
        }
        // With only this letter nothing but the ends of the lines tells.
        #expect(try WordManuscript.readFountain(#require("Wie schön.\r\rRegen.\r".data(using: .macOSRoman))).paragraphs.map(\.text) == ["Wie schön.", "Regen."])
        // A byte that stands for no letter there.
        let damaged = try WordManuscript.readFountain(#require("Éva’s café, a señor, naïve.".data(using: .windowsCP1252)) + [0x81])
        #expect(damaged.paragraphs.map(\.text) == ["Éva’s café, a señor, naïve.\u{FFFD}"] && damaged.report.count(.brokenLetters) == 1)
    }

    @Test("signs that nobody closes don't hold anybody up", .timeLimit(.minutes(1)))
    func endless() throws {
        for sign in ["[[", "/*", "*a", "_", "\\", "#", "(", "Title:\n "] {
            let text = "Rain.\n\n" + String(repeating: sign, count: 100_000) + "\n\n]] */ q"
            #expect(try read(text).lines.first?.words == "Rain.")
        }
    }

    /// Files full of signs in the wrong places. Every word in them is different, and each has to turn up.
    @Test("nothing is lost in silence", arguments: 0..<8)
    func nothingLost(_ batch: Int) throws {
        for seed in UInt64(batch * 250)..<UInt64(batch * 250 + 250) {
            var dice = Dice(seed), count = 0, text = dice.chance(30) ? "Title: qtitle\nContact:\n  qcontact\n\n" : ""
            let signs = ["*", "**", "_", "[[", "]]", "/*", "*/", "#", "=", "~", "!", "@", ".", ">", "<", "^", "(", ")", "\\", "TO:", "INT. ", "Key: ", "#1#", "  ", "\n", "\n\n", "\n  \n", "\r\n", "\u{2028}"]
            for _ in 0..<dice.roll(60) {
                if dice.chance(45) { text += dice.pick(signs) } else {
                    count += 1
                    text += dice.pick(["", " "]) + (dice.chance(30) ? "Q\(count)X" : "q\(count)x") + dice.pick(["", " ", "\n", "\n\n"])
                }
            }
            guard count > 0 else { continue }
            let file = try read(text), project = file.project
            let there = (project.outline.sections(in: .front) + project.outline.sections(in: .body)).flatMap { id in
                [project.sections[id]!.title.string] + project.sections[id]!.blocks.map(\.plainText)
            } + [project.title.string, project.author.string] + file.report.lines.flatMap { $0.items.map(\.text) }
            let all = there.joined(separator: "\n").lowercased()
            let lost = (1...count).filter { !all.contains("q\($0)x") }
            #expect(lost.isEmpty, "seed \(seed): \(lost)\n\(text.debugDescription)")
            if !lost.isEmpty { return }
        }
    }

    // MARK: Out and in again

    /// Scripts of every kind of line, with words that are signs elsewhere, and looks that begin and end anywhere.
    private struct RandomScript {
        var dice: Dice, ids: IdentityMaker
        let form: FormID
        private var telling: BlockKind { ProjectForm.named(form).telling }

        init(_ seed: UInt64, _ form: FormID) { (dice, ids, self.form) = (Dice(seed), .repeatable(seed), form) }

        private static let words = [
            "the", "tide", "Ilse", "ILSE", "INT.", "ext.", "EXT/INT.", "est", "TO:", "a*star", "*", "**two**", "_low_", "_", "(aside)", "(", ")", "[which", "door]", "[[no", "note]]",
            "/*", "*/", "and/or", "//", "back\\slash", "\\", "\\\\", "\\*", "Straße", "É", "e\u{301}", "\u{301}", "23", "...", ".", "@home", "#1", "#5#", "> on", "<", ">", "=", "===", "!", "~", "^",
            "Title:", "你好", "🌊", "  ", "\u{A0}",
        ]

        private mutating func words(_ most: Int = 7, breaks: Bool = false) -> [Inline] {
            var inlines: [Inline] = [], styles: Set<InlineStyle> = []
            for index in 0..<(1 + dice.roll(most)) {
                if index > 0 { inlines.append(.text(ExactString(breaks && dice.chance(12) ? "\u{2028}" : dice.pick([" ", " ", " ", ""])), Marks(styles: styles))) }
                if dice.chance(35) { styles = Set([.emphasis, .strong, .underline].filter { _ in dice.chance(40) }) }
                inlines.append(.text(ExactString(dice.pick(Self.words)), Marks(styles: styles)))
            }
            return inlines
        }

        /// - Parameter isFine: whether Fountain has a way to say it. What it can't hold has a test of its own.
        private mutating func block(_ kind: BlockKind, breaks: Bool = false, _ isFine: (String) -> Bool = { _ in true }) -> TextBlock {
            while true {
                let block = TextBlock(header: BlockHeader(id: ids.make(), kind: kind), inlines: words(breaks: breaks)), text = block.plainText
                let lines = text.components(separatedBy: "\u{2028}")
                if lines.contains(where: Fountain.isBlank) { continue }
                if breaks || text == text.trimmingCharacters(in: .whitespacesAndNewlines), isFine(text) { return block }
            }
        }

        private mutating func scene(isFirst: Bool) -> ProjectScene {
            var blocks: [TextBlock] = isFirst && dice.chance(40) ? [] : [block(.sceneHeading)]
            for _ in 0..<(1 + dice.roll(5)) {
                switch dice.roll(4) {
                case 0: blocks.append(block(form == .screenplay ? .transition : telling))
                case 1:
                    if dice.chance(20), blocks.last.map({ $0.length > 0 }) == true { blocks.append(TextBlock(id: ids.make(), kind: telling)) }
                    blocks.append(block(telling, breaks: true))
                default:
                    blocks.append(block(.cue))
                    for _ in 0..<dice.roll(4) {
                        if dice.chance(25) { blocks.append(block(.parenthetical) { Fountain.isAside("(\($0))") && !ProjectForm.isInBrackets($0) }) }
                        if dice.chance(10) { blocks.append(TextBlock(id: ids.make(), kind: .dialogue)) }
                        blocks.append(block(.dialogue) { !Fountain.isAside($0) })
                    }
                }
            }
            return ProjectScene(id: ids.make(), blocks: blocks)
        }

        mutating func make() throws -> Project {
            func line(_ inlines: [Inline]) -> ExactString { ExactString(TextBlock(header: BlockHeader(id: BlockID(UUID())), inlines: inlines).plainText.split(whereSeparator: \.isWhitespace).joined(separator: " ")) }
            var project = Project(id: ids.make(), title: dice.chance(70) ? line(words()) : "", author: dice.chance(70) ? line(words()) : "", form: form)
            let hasActs = dice.chance(40)
            for _ in 0..<(hasActs ? 1 + dice.roll(3) : 1) {
                let id = try project.addSection(role: hasActs ? .act : .script, title: hasActs && dice.chance(50) ? line(words()) : "", ids: &ids)
                let scenes = (0..<(1 + dice.roll(3))).map { scene(isFirst: $0 == 0) }
                try project.setSection(ProjectSection(header: project.sections[id]!.header, scenes: scenes))
            }
            return project
        }
    }

    /// Everything Fountain holds. A space in bold looks like any other, so its looks don't count.
    private struct Kept: Equatable, CustomStringConvertible {
        var lines: [String] = []
        var description: String { lines.joined(separator: "\n") }

        init(_ project: Project) {
            lines = ["title \(project.title.string.unicodeScalars.map(\.value))", "author \(project.author.string.unicodeScalars.map(\.value))"]
            for id in project.outline.sections(in: .body) {
                let section = project.sections[id]!
                lines.append("\(section.header.role.name.string): \(section.title.string.unicodeScalars.map(\.value))")
                for scene in section.scenes {
                    lines.append("scene")
                    lines += scene.blocks.map { block in
                        block.kind.name.string + ": " + block.inlines.map { inline in
                            guard case .text(let words, let marks) = inline else { return "?" }
                            let look = Fountain.Look(marks.styles).rawValue
                            return words.string.unicodeScalars.map { $0.properties.isWhitespace ? "\($0.value) " : "\($0.value)/\(look) " }.joined()
                        }.joined()
                    }
                }
            }
        }
    }

    @Test("a script comes back word for word, with its looks", arguments: [FormID.screenplay, .stagePlay], 0..<4)
    func roundTrip(_ form: FormID, _ batch: Int) throws {
        for seed in UInt64(batch * 500)..<UInt64(batch * 500 + 500) {
            var maker = RandomScript(seed, form)
            let project = try maker.make(), file = FountainExport.make(from: project)
            #expect(project.problems() == [])
            let manuscript = try WordManuscript.readFountain(file.data)
            var ids = IdentityMaker.repeatable(seed)
            let made = try manuscript.makeProject(manuscript.structure(), ids: &ids)
            var back = made.project
            // A file never says which of the two it is. The author does, and then it is a play again.
            try back.setForm(form, ids: &ids)
            let before = Kept(project), after = Kept(back)
            #expect(before == after, "seed \(seed)\n\(zip(before.lines, after.lines).first { $0 != $1 } ?? ("", ""))\n\(file.text)")
            #expect(!made.report.hasLosses && file.report.lines.isEmpty, "seed \(seed): \(made.report.lines.map(\.sentence)) \(file.report.lines.map(\.sentence))")
            if before != after || made.report.hasLosses || !file.report.lines.isEmpty { return }
            #expect(FountainExport.make(from: back).text == file.text, "The second file is another one")
        }
    }

    @Test("what Fountain can't hold, and what becomes of it", arguments: [
        ("a line that stands in round brackets as a whole", [(.cue, "Ilse"), (.dialogue, "(Nobody.)")], [(.cue, "Ilse"), (.parenthetical, "Nobody.")]),
        ("a line without a name", [(.dialogue, "Who is there?")], [(.action, "Who is there?")]),
        ("an aside without a name", [(.parenthetical, "quietly")], [(.action, "(quietly)")]),
        ("a stage direction and a paragraph", [(.stageDirection, "She sits."), (.paragraph, "It rained.")], [(.action, "She sits."), (.action, "It rained.")]),
        ("a broken line in a speech", [(.cue, "Ilse"), (.dialogue, "No.\u{2028}Yes.")], [(.cue, "Ilse"), (.dialogue, "No."), (.dialogue, "Yes.")]),
        ("a broken line in a heading", [(.sceneHeading, "INT. BOAT\u{2028}- DAY"), (.action, "Rain.")], [(.sceneHeading, "INT. BOAT - DAY"), (.action, "Rain.")]),
        ("an empty line inside an action", [(.action, "Rain.\u{2028}\u{2028}Sun.")], [(.action, "Rain."), (.action, "Sun.")]),
        ("brackets the author typed", [(.cue, "Ilse"), (.parenthetical, "(quietly)")], [(.cue, "Ilse"), (.parenthetical, "quietly")]),
    ] as [(String, [Line], [Line])])
    func cannotHold(_ name: String, _ lines: [Line], _ expected: [Line]) throws {
        let back = try read(FountainExport.make(from: script(lines)).text).lines
        #expect(same(back, expected), "\(name): \(back)")
    }

    @Test("a file others can read: signs only where they are needed")
    func looksUsual() throws {
        var project = try script([
            (.sceneHeading, "int. boat - night"), (.action, "Rain."), (.cue, "ILSE"), (.parenthetical, "quietly"), (.dialogue, "Who's there?"),
            (.cue, "Tam"), (.dialogue, "Me."), (.action, "BANG."), (.transition, "CUT TO:"), (.sceneHeading, "The quay"), (.transition, "Fade out."),
        ])
        (project.title, project.author) = ("The late ferry", "Orsolya Venn")
        #expect(FountainExport.make(from: project).text == """
            Title: The late ferry
            Author: Orsolya Venn

            int. boat - night

            Rain.

            ILSE
            (quietly)
            Who's there?

            @Tam
            Me.

            BANG.

            CUT TO:

            .The quay

            > Fade out.

            """)
    }

    @Test("the author's own title page")
    func ownTitlePage() throws {
        var project = try script([(.action, "Rain.")]), ids = IdentityMaker.repeatable(9)
        (project.title, project.author) = ("The late ferry", "Orsolya Venn")
        let page = try project.addSection(role: .titlePage, title: "THE LATE FERRY", in: .front, ids: &ids)
        let words = ["A play for", "two voices", "Orsolya Venn", "Third draft"]
        try project.setSection(ProjectSection(header: project.sections[page]!.header, opening: words.map { TextBlock(id: ids.make(), text: ExactString($0)) }, scenes: []))
        let text = FountainExport.make(from: project).text
        #expect(text.hasPrefix("Title: THE LATE FERRY\nCredit:\n    A play for\n    two voices\nAuthor: Orsolya Venn\nNotes: Third draft\n\nRain."), "\(text)")
        let back = try read(text).project, front = try #require(back.outline.sections(in: .front).first.flatMap { back.sections[$0] })
        #expect(front.blocks.map(\.plainText) == words && back.title == "THE LATE FERRY" && back.author == "Orsolya Venn")
    }

    /// The books the Word files are tested with: every kind of text there is, footnotes and pictures too.
    @Test("no word of any book is missing from its file, or it is said", arguments: 0..<4)
    func anyBook(_ batch: Int) throws {
        for seed in UInt64(batch * 50)..<UInt64(batch * 50 + 50) {
            var maker = RandomProject(seed: seed)
            var project = try maker.make()
            project.form = [.novel, .screenplay, .stagePlay][Int(seed % 3)]
            let file = FountainExport.make(from: project)
            let manuscript = try WordManuscript.readFountain(file.data)
            var there = Array(manuscript.paragraphs.map(\.text).joined(separator: "\n").unicodeScalars.filter { !$0.properties.isWhitespace })[...]
            var footnotes = 0, pictures = 0
            for id in [OutlineZone.front, .body, .back].flatMap(project.outline.sections(in:)) {
                guard let section = project.sections[id], section.header.role != .titlePage else { continue }
                for block in section.blocks {
                    for inline in block.inlines {
                        switch inline {
                        case .text(let words, _):
                            for scalar in words.string.unicodeScalars where !scalar.properties.isWhitespace {
                                guard let place = there.firstIndex(of: scalar) else {
                                    Issue.record("seed \(seed) lacks \(words.string)")
                                    return
                                }
                                there = there[(place + 1)...]
                            }
                        case .footnote: footnotes += 1
                        case .picture: pictures += 1
                        case .unknown: break
                        }
                    }
                }
            }
            #expect(file.report.count(.footnotesWithoutPlace) >= footnotes && file.report.count(.picturesWithoutPlace) >= pictures)
        }
    }
}
