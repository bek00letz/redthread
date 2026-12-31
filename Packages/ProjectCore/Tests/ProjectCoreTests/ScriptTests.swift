import Foundation
import ProjectFile
@testable import ProjectModel
import Testing

/// One section of a script, with a caret.
struct Page {
    var project: Project
    var ids = IdentityMaker.repeatable(3)
    var id: SectionID
    var caret = 0

    init(_ form: FormID = .screenplay, _ lines: [(BlockKind, ExactString)] = []) throws {
        project = Project(id: ids.make(), title: "The Salt Ferry", form: form)
        id = try project.addSection(role: ProjectForm.named(form).bodyRoles[0], ids: &ids)
        if lines.isEmpty { return }
        guard let header = project.sections[id]?.header else { return }
        var made: [TextBlock] = []
        for line in lines { made.append(TextBlock(id: ids.make(), kind: line.0, text: line.1)) }
        try project.setSection(ProjectSection(header: header, scenes: [ProjectScene(id: ids.make(), blocks: made)]))
        try project.beginScenes(in: id, ids: &ids)
    }

    var section: ProjectSection { project.sections[id]! }
    /// "cue Ansgar", line by line.
    var lines: [String] { section.blocks.map { "\($0.kind) \($0.plainText)".trimmingCharacters(in: .whitespaces) } }
    var scenes: [String] { section.scenes.map { $0.blocks.first?.plainText ?? "" } }

    /// Typed letter by letter, as the page does it.
    mutating func type(_ text: String) throws {
        for letter in text {
            if project.isClosingShown(String(letter), at: caret..<caret, in: id) { continue }
            try project.type(String(letter), replacing: caret..<caret, in: id, ids: &ids)
            caret += String(letter).utf16.count
            if let sign = project.sign(before: caret, in: id) { caret = try project.follow(sign, before: caret, in: id, ids: &ids) }
        }
    }
    mutating func press(_ keys: String) throws {
        for key in keys {
            if key == "⏎" { caret = try project.splitBlock(at: caret, in: id, ids: &ids) }
            else if key == "⇥" { #expect(try project.turnLine(at: caret, in: id, ids: &ids)) }
            else { try type(String(key)) }
        }
    }
    mutating func set(_ kind: BlockKind, line: Int) throws {
        let at = section.position(of: section.blocks[line].id)!
        try project.setElement(ProjectForm.named(project.form).element(kind)!, at..<at, in: id, ids: &ids)
    }
    mutating func go(to line: Int, _ offset: Int = 0) { caret = section.position(of: section.blocks[line].id)! + offset }
}

@Suite("Writing a script")
struct ScriptTests {
    @Test("A scene is written with letters, Return and Tab")
    func scene() throws {
        var page = try Page()
        try page.press("int. ferry - night⏎Fog over the water.⏎⇥Ansgar⏎⇥quietly⏎I always stand.⏎Ilse⏎Then stand.⏎⏎He does.⏎ext. shore - dawn⏎")
        #expect(page.lines == [
            "scene-heading int. ferry - night", "action Fog over the water.", "cue Ansgar", "parenthetical quietly", "dialogue I always stand.",
            "cue Ilse", "dialogue Then stand.", "action He does.", "scene-heading ext. shore - dawn", "action",
        ])
        #expect(page.scenes == ["int. ferry - night", "ext. shore - dawn"])
        #expect(page.project.problems() == [])
    }

    @Test("Every row of the table: Return, Return in an empty line, Tab in an empty line", arguments: [FormID.screenplay, .stagePlay])
    func table(_ form: FormID) throws {
        let telling: BlockKind = form == .screenplay ? .action : .stageDirection
        let rows: [(BlockKind, BlockKind, BlockKind, BlockKind?)] = [
            (.sceneHeading, telling, telling, nil), (telling, telling, telling, .cue), (.cue, .dialogue, telling, telling),
            (.dialogue, .cue, telling, .parenthetical), (.parenthetical, .dialogue, .dialogue, .dialogue),
        ] + (form == .screenplay ? [(.transition, .sceneHeading, .action, nil)] : [])
        for (kind, next, emptied, tabbed) in rows {
            var full = try Page(form, [(telling, "Fog."), (kind, "Salt")])
            full.go(to: 1, 4)
            try full.press("⏎")
            #expect(full.section.blocks.map(\.kind) == [telling, kind, next], "\(kind)")
            var empty = try Page(form, [(telling, "Fog."), (kind, "")])
            empty.go(to: 1)
            var tab = empty
            try empty.press("⏎")
            // An empty direction is the end of the way: Return begins another line there, as in any text.
            #expect(empty.section.blocks.map(\.kind) == (kind == telling ? [telling, telling, telling] : [telling, emptied]), "\(kind)")
            #expect(tab.project.kindByTab(at: tab.caret, in: tab.id) == tabbed)
            #expect(try tab.project.turnLine(at: tab.caret, in: tab.id, ids: &tab.ids) == (tabbed != nil))
            #expect(tab.section.blocks[1].kind == tabbed ?? kind)
        }
    }

    @Test("Tab is an ordinary Tab in a line with words, and everywhere in a book")
    func ordinaryTab() throws {
        var page = try Page(.screenplay, [(.action, "Fog.")])
        for caret in 0...4 { #expect(try !page.project.turnLine(at: caret, in: page.id, ids: &page.ids)) }
        for kind: BlockKind in [.paragraph, .cue, .dialogue, .action] {
            var book = try Page(.novel, [(kind, "")])
            #expect(try !book.project.turnLine(at: 0, in: book.id, ids: &book.ids))
            #expect(book.lines == [kind.name.string])
            try book.type("int. (")
            #expect(book.lines == ["\(kind) int. ("])
        }
    }

    @Test("Return inside a heading or a name goes on with what comes next, and inside a line both halves are said")
    func insideALine() throws {
        var page = try Page(.screenplay, [(.sceneHeading, "int. ferry Fog."), (.cue, "Ansgar I stand."), (.dialogue, "Always. Here.")])
        page.go(to: 2, 7)
        try page.press("⏎")
        page.go(to: 1, 6)
        try page.press("⏎")
        page.go(to: 0, 10)
        try page.press("⏎")
        #expect(page.section.blocks.map(\.kind) == [.sceneHeading, .action, .cue, .dialogue, .dialogue, .dialogue])
        #expect(page.section.scenes.count == 1)
    }

    @Test("Signs work only at the start of a line, and a bracket only in an empty one")
    func signs() throws {
        var page = try Page(.screenplay, [(.action, ""), (.dialogue, "I stand."), (.dialogue, "")])
        try page.type("They point. ")
        #expect(page.lines[0] == "action They point.")
        page.go(to: 1)
        try page.type("(")
        #expect(page.lines[1] == "dialogue (I stand.")
        page.go(to: 2)
        try page.type("(to Ilse (softly))")
        #expect(page.lines[2] == "parenthetical to Ilse (softly)")
        for sign in ["INT.", "Ext.", "I/E.", "int/ext."] {
            var page = try Page(.screenplay, [(.action, "")])
            try page.type("\(sign) ferry")
            #expect(page.lines == ["scene-heading \(sign) ferry"])
        }
        // Whoever answers nobody types it where a name would stand.
        var name = try Page(.screenplay, [(.dialogue, "Yes."), (.cue, "")])
        name.go(to: 1)
        try name.type("(beat)")
        #expect(name.lines[1] == "parenthetical beat")
    }

    @Test("What was a mistake is put right without touching a letter, and her line goes along")
    func mistakes() throws {
        var page = try Page(.screenplay, [(.action, "Ilse"), (.action, "I have green eyes."), (.action, "Fog.")])
        let words = page.section.plainText
        try page.set(.cue, line: 0)
        #expect(page.section.blocks.map(\.kind) == [.cue, .dialogue, .action])
        try page.set(.parenthetical, line: 1)
        #expect(page.section.blocks.map(\.kind) == [.cue, .parenthetical, .action])
        try page.set(.dialogue, line: 1)
        try page.set(.transition, line: 0)
        #expect(page.section.blocks.map(\.kind) == [.transition, .action, .action])
        try page.set(.cue, line: 0)
        try page.set(.dialogue, line: 0)
        #expect(page.section.blocks.map(\.kind) == [.dialogue, .dialogue, .action])
        #expect(page.section.plainText == words)
        // An empty name is about to be typed. What stands below is nobody's line yet.
        var empty = try Page(.screenplay, [(.action, ""), (.action, "Fog.")])
        try empty.set(.cue, line: 0)
        #expect(empty.lines == ["cue", "action Fog."])
    }

    @Test("Several lines at once become what was chosen, and nothing below them")
    func severalLines() throws {
        var page = try Page(.screenplay, [(.action, "Ilse"), (.action, "Ansgar"), (.action, "Fog.")])
        let element = try #require(ProjectForm.named(.screenplay).element(.cue))
        try page.project.setElement(element, 0..<8, in: page.id, ids: &page.ids)
        #expect(page.section.blocks.map(\.kind) == [.cue, .cue, .action])
    }

    @Test("A heading begins a scene, and taking it back joins them again, but not where the author said something")
    func headings() throws {
        var page = try Page(.screenplay, [(.sceneHeading, "int. ferry"), (.action, "Fog."), (.action, "ext. shore"), (.action, "Gulls.")])
        let before = page.section
        try page.set(.sceneHeading, line: 2)
        #expect(page.scenes == ["int. ferry", "ext. shore"])
        #expect(page.section.scenes[0].id == before.scenes[0].id)
        var kept = page
        try page.set(.action, line: 2)
        #expect(page.section.scenes.map(\.id) == before.scenes.map(\.id) && page.section.blocks == before.blocks)
        let second = kept.section.scenes[1].id
        try kept.project.updateScene(second) { $0.note = "Gulls everywhere." }
        try kept.set(.action, line: 2)
        #expect(kept.section.scenes.map(\.id) == [before.scenes[0].id, second])
        // In a book a page of script stays in its chapter.
        var book = try Page(.novel, [(.paragraph, "Fog."), (.paragraph, "ext. shore")])
        let heading = ProjectForm.TextElement(.sceneHeading, next: .action)
        try book.project.setElement(heading, 6..<6, in: book.id, ids: &book.ids)
        #expect(book.section.scenes.count == 1 && book.section.blocks[1].kind == .sceneHeading)
    }

    @Test("New scene begins with a heading, wherever the caret is")
    func newScene() throws {
        let lines: [(BlockKind, ExactString)] = [(.sceneHeading, "int. ferry"), (.action, "Fog. Gulls."), (.action, "")]
        for (line, offset, expected) in [
            (1, 11, ["scene-heading int. ferry", "action Fog. Gulls.", "scene-heading", "action"]),
            (1, 5, ["scene-heading int. ferry", "action Fog.", "scene-heading", "action Gulls.", "action"]),
            (1, 0, ["scene-heading int. ferry", "scene-heading", "action Fog. Gulls.", "action"]),
            (2, 0, ["scene-heading int. ferry", "action Fog. Gulls.", "scene-heading"]),
            (0, 0, ["scene-heading", "scene-heading int. ferry", "action Fog. Gulls.", "action"]),
        ] {
            var page = try Page(.screenplay, lines)
            page.go(to: line, offset)
            page.caret = try page.project.beginScene(at: page.caret, in: page.id, ids: &page.ids)
            #expect(page.lines == expected)
            #expect(page.section.scenes.count == 2 && page.section.scenes.allSatisfy { $0.blocks[0].kind == .sceneHeading })
            try page.type("ext. shore")
            #expect(page.lines.contains("scene-heading ext. shore"))
        }
    }

    @Test("An empty line above a heading can go without the scene losing its title")
    func emptyLineAbove() throws {
        var page = try Page(.screenplay, [(.sceneHeading, "int. ferry"), (.action, "Fog."), (.action, ""), (.sceneHeading, "ext. shore")])
        let scenes = page.section.scenes.map(\.id)
        try page.project.updateScene(scenes[1]) { $0.title = "Home" }
        page.go(to: 3)
        try page.project.type("", replacing: page.caret - 1..<page.caret, in: page.id, ids: &page.ids)
        #expect(page.lines == ["scene-heading int. ferry", "action Fog.", "scene-heading ext. shore"])
        #expect(page.section.scenes.map(\.id) == scenes && page.section.scenes[1].title == "Home")
    }

    @Test("What is pasted begins its scenes as well")
    func pasted() throws {
        let from = try Page(.novel, [(.paragraph, "Fog."), (.sceneHeading, "int. ferry"), (.action, "Salt."), (.sceneHeading, "ext. shore")])
        var page = try Page(.screenplay, [(.action, "Gulls.")])
        let fragment = try from.project.copy(0..<from.section.length - 1, in: from.id)
        try page.project.paste(fragment, replacing: 6..<6, in: page.id, ids: &page.ids)
        #expect(page.scenes == ["Gulls.Fog.", "int. ferry", "ext. shore"])
    }

    @Test("After any keys every heading begins a scene, no letter is lost and the files hold it", arguments: [FormID.screenplay, .stagePlay])
    func anyKeys(_ form: FormID) throws {
        var dice = RepeatableGenerator(seed: 5), page = try Page(form)
        let rules = ProjectForm.named(form)
        for step in 0..<3000 {
            let length = page.section.length
            page.caret = page.section.safePosition(Int.random(in: 0..<length, using: &dice))
            let words = page.section.plainText.filter { $0 != "\n" }
            var isSame = true
            switch Int.random(in: 0..<9, using: &dice) {
            case 0, 1:
                try page.type(["int. ", "salt", "(", ")", "🧂 é"].randomElement(using: &dice)!)
                isSame = false
            case 2, 3: page.caret = try page.project.splitBlock(at: page.caret, in: page.id, ids: &page.ids)
            case 4: _ = try page.project.turnLine(at: page.caret, in: page.id, ids: &page.ids)
            case 5: page.caret = try page.project.beginScene(at: page.caret, in: page.id, ids: &page.ids)
            case 6, 7:
                let end = page.section.safePosition(min(length - 1, page.caret + Int.random(in: 0...20, using: &dice)))
                try page.project.setElement(rules.elements.randomElement(using: &dice)!, page.caret..<max(page.caret, end), in: page.id, ids: &page.ids)
            default:
                let end = page.section.safePosition(min(length - 1, page.caret + Int.random(in: 0...6, using: &dice)))
                try page.project.type("", replacing: page.caret..<max(page.caret, end), in: page.id, ids: &page.ids)
                isSame = false
            }
            if isSame { #expect(page.section.plainText.filter { $0 != "\n" } == words, "step \(step)") }
            #expect(page.section.headingInsideScene == nil, "step \(step)")
            #expect(page.caret < page.section.length)
        }
        #expect(page.project.problems() == [])
        #expect(try page.project.throughFiles().project == page.project)
    }
}

@Suite("What a project is")
struct ChangingFormTests {
    @Test("An empty page waits for what the form begins with, and nobody has touched the project yet")
    func empty() throws {
        var page = try Page(.novel)
        page.project.title = ""
        let new = page.project
        for form in [FormID.screenplay, .stagePlay, .screenplay] {
            try page.project.setForm(form, ids: &page.ids)
            #expect(page.section.blocks.map(\.kind) == [.sceneHeading])
            #expect(page.section.header.role == ProjectForm.named(form).bodyRoles[0])
            #expect(page.project.isUntouched && page.project.hasNoWords)
        }
        try page.project.setForm(.novel, ids: &page.ids)
        #expect(page.project == new)
    }

    @Test("Changing it changes no word, and a novel comes back as it was", arguments: [FormID.screenplay, .stagePlay])
    func written(_ form: FormID) throws {
        var project = try Samples.novel(), ids = IdentityMaker.repeatable(9)
        let novel = project
        try project.setForm(form, ids: &ids)
        #expect(project.form == form && project.problems() == [])
        for (id, section) in novel.sections {
            #expect(project.sections[id]?.blocks == section.blocks)
            #expect(project.sections[id]?.scenes == section.scenes)
        }
        #expect(!project.sections.values.contains { $0.header.role == .chapter && project.outline.zone(of: $0.id) == .body })
        #expect(try project.throughFiles().project == project)
        try project.setForm(.novel, ids: &ids)
        #expect(project == novel)
    }

    @Test("A play has acts and a film may have them, so they stay acts")
    func acts() throws {
        var project = try Samples.stagePlay(), ids = IdentityMaker.repeatable(9)
        let play = project
        try project.setForm(.screenplay, ids: &ids)
        #expect(project.sections.mapValues(\.header) == play.sections.mapValues(\.header))
        // What a play calls a stage direction is action there. Nothing else is another line than before.
        for (id, section) in play.sections where play.outline.zone(of: id) == .body {
            #expect(project.sections[id]?.blocks.map(\.inlines) == section.blocks.map(\.inlines))
            #expect(project.sections[id]?.blocks.map(\.kind) == section.blocks.map { $0.kind == .stageDirection ? .action : $0.kind })
        }
        var back = project
        try back.setForm(.stagePlay, ids: &ids)
        #expect(back.sections == play.sections && project.problems() == [])
        // And a new act begins with its setting.
        let act = try project.addSection(role: .act, ids: &ids)
        #expect(project.sections[act]?.blocks.map(\.kind) == [.sceneHeading])
    }
}

@Suite("Capitals and brackets of the page")
struct ShownWordsTests {
    func shown(_ kind: BlockKind, _ text: ExactString, _ language: LanguageTag = "en", _ form: FormID = .screenplay) -> String {
        ProjectForm.named(form).shown(TextBlock(id: BlockID(UUID()), kind: kind, text: text), language: language).plainWords
    }

    @Test("Names, headings and transitions stand in capitals, asides in brackets, and a book shows what was typed")
    func kinds() {
        #expect(shown(.cue, "Ansgar (o.s.)") == "ANSGAR (O.S.)")
        #expect(shown(.sceneHeading, "int. ferry - night") == "INT. FERRY - NIGHT")
        #expect(shown(.sceneHeading, "The deck of a ferry.", "en", .stagePlay) == "The deck of a ferry.")
        #expect(shown(.parenthetical, "quietly") == "(quietly)")
        #expect(shown(.parenthetical, "to Ilse (softly)") == "(to Ilse (softly))")
        for typed: ExactString in ["(quietly)", " (to Ilse (softly))"] { #expect(shown(.parenthetical, typed) == typed.string) }
        #expect(shown(.parenthetical, "(a) and (b)") == "((a) and (b))")
        for kind: BlockKind in [.cue, .parenthetical, .sceneHeading] { #expect(shown(kind, "Ansgar", "en", .novel) == "Ansgar") }
    }

    @Test("Every letter keeps its place, in every language")
    func places() {
        #expect(shown(.cue, "Groß ŉ ﬁ Zoë é ангел άνθρωπος 🧂") == "GROß ŉ ﬁ ZOË É АНГЕЛ ΆΝΘΡΩΠΟΣ 🧂")
        #expect(shown(.cue, "İnci ile ışık", "tr") == "İNCİ İLE IŞIK")
        for value in 0x20..<0x2_0000 {
            guard let scalar = Unicode.Scalar(value) else { continue }
            for capitals in [Capitals("en"), Capitals("tr")] where capitals.of(scalar).utf16.count != scalar.utf16.count { Issue.record("\(value)") }
        }
    }

    @Test("A hole can be in a name, and its brackets are the author's")
    func holes() {
        let name = TextBlock(id: BlockID(UUID()), kind: .cue, text: "[who?]"), aside = TextBlock(id: BlockID(UUID()), kind: .parenthetical, text: "[quietly]")
        #expect(name.holes == [0..<6])
        #expect(aside.holes == [])
        #expect(TextBlock(id: BlockID(UUID()), kind: .parenthetical, text: "to [whom?]").holes == [3..<10])
        #expect(TextBlock(id: BlockID(UUID()), kind: .cue, text: "Ilse (o.s.)").holes == [])
    }
}
