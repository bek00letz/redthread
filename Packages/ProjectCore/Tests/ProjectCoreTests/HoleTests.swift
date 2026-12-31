import Foundation
import ProjectModel
import ProjectText
import Testing

@Suite("Holes")
struct HoleTests {
    private var ids = IdentityMaker.repeatable(83)

    private func holes(_ text: String, kind: BlockKind = .paragraph) -> [String] {
        let block = TextBlock(id: BlockID(UUID()), kind: kind, text: ExactString(text)), units = Array(text.utf16)
        return block.holes.map { String(decoding: units[$0], as: UTF16.self) }
    }

    @Test("What stands in brackets is a hole", arguments: [
        ("She wore [what kind of coat].", ["[what kind of coat]"]),
        ("[Name] and [another name] left.", ["[Name]", "[another name]"]),
        // The outer brackets, and only those.
        ("The yard [smells [of what?] and rust] was dark.", ["[smells [of what?] and rust]"]),
        // Somebody is still typing the first one.
        ("The [ yard [smell] was dark.", ["[smell]"]),
        ("The [yard was dark.", []), ("The yard] was dark.", []), ("] and [", []),
        ("Nothing [] or [  ] here.", []),
        ("[?]", ["[?]"]), ("He said […] and left.", ["[…]"]),
        // A list of sources.
        ("As shown before [12] and again [3, 5–7].", []), ("In [1911?] it burned.", ["[1911?]"]),
        // Other ways to write.
        ("彼は［父の名前］を呼んだ。", ["［父の名前］"]), ("Она звала [имя отца].", ["[имя отца]"]),
        ("היא קראה [שם האב].", ["[שם האב]"]), ("A [👩🏽‍🚀 or e\u{301}] here 🌊[b]", ["[👩🏽‍🚀 or e\u{301}]", "[b]"]),
        // Over a line, but never over a paragraph.
        ("One [two\u{2028}three] four", ["[two\u{2028}three]"]),
    ] as [(String, [String])])
    func finding(_ text: String, _ expected: [String]) { #expect(holes(text) == expected) }

    @Test("A direction in brackets is how scripts are written, a hole inside one is a hole")
    func scripts() {
        #expect(holes("[He goes to the window.]", kind: .stageDirection).isEmpty)
        #expect(holes("[beat]", kind: .parenthetical).isEmpty)
        #expect(holes("[He takes [which book?] down.]", kind: .stageDirection) == ["[which book?]"])
        #expect(holes("He takes [which book?] down.", kind: .stageDirection) == ["[which book?]"])
        #expect(holes("[The chase over the roofs]", kind: .action) == ["[The chase over the roofs]"])
    }

    @Test("They don't count, and neither does making or filling one, except for the words that fill it")
    func counting() {
        func block(_ text: String) -> TextBlock { TextBlock(id: BlockID(UUID(uuid: UUID_NULL)), text: ExactString(text)) }
        #expect(block("She wore [what kind of coat] and left.").wordCount == 4)
        #expect(block("[The whole argument]").wordCount == 0)
        #expect(block("As shown [12] before").wordCount == 4)
        func change(_ old: String, _ new: String) -> WordChange { WordChange(from: [block(old)], to: [block(new)]) }
        #expect(change("She wore .", "She wore [what kind of coat].") == WordChange())
        #expect(change("She wore [what kind of coat].", "She wore [whose coat].") == WordChange())
        #expect(change("She wore [what kind of coat].", "She wore an oilskin.") == WordChange(added: 2))
        #expect(change("She wore [what kind of coat].", "She wore .") == WordChange())
    }

    @Test("Whoever reads the story finds every word where it is, and nothing in the holes")
    func reading() {
        let text = "Mara [his father's 👨 name] Penrose left.", block = TextBlock(id: BlockID(UUID()), text: ExactString(text))
        #expect(block.textToRead == "Mara " + String(repeating: "\u{FFFC}", count: 22) + " Penrose left.")
        #expect(block.textToRead.utf16.count == block.plainText.utf16.count)
    }

    @Test("Not a hole: the answer stays with its bracket and nothing else ever gets it")
    mutating func ordinary() throws {
        var project = Project(id: ids.make())
        let chapter = try project.addSection(role: .chapter, ids: &ids), other = try project.addSection(role: .chapter, ids: &ids)
        try project.type("He wrote [sic] and [name].", replacing: 0..<0, in: chapter, ids: &ids)
        #expect(project.holes.map(\.words) == ["sic", "name"] && project.wordCount == 3)
        let before = project
        try project.setHole(false, at: 9, in: chapter)
        #expect(project.holes.map(\.words) == ["name"] && project.wordCount == 4)
        #expect(try project.throughFiles().project == project)

        /// The letters that carry the mark.
        func marked(_ project: Project, _ id: SectionID) -> [String] {
            project.sections[id]!.blocks.flatMap(\.inlines).compactMap { inline in
                if case .text(let text, let marks) = inline, marks.styles.contains(.notAHole) { text.string } else { nil }
            }
        }
        #expect(marked(project, chapter) == ["["])
        // Typed right behind it, right before it, and in its place.
        try project.type("s", replacing: 10..<10, in: chapter, ids: &ids)
        try project.type("[so] ", replacing: 9..<9, in: chapter, ids: &ids)
        #expect(marked(project, chapter) == ["["] && project.holes.map(\.words) == ["so", "name"])
        try project.type("[", replacing: 15..<15, in: chapter, ids: &ids)
        #expect(marked(project, chapter) == ["["])

        // It goes along when it is cut or copied, also into another book.
        let copied = try project.copy(14..<20, in: chapter)
        try project.paste(copied, replacing: 0..<0, in: other, ids: &ids)
        #expect(marked(project, other) == ["["])
        var elsewhere = Project(id: ids.make())
        let page = try elsewhere.addSection(role: .chapter, ids: &ids)
        try elsewhere.paste(try before.copy(9..<14, in: chapter), replacing: 0..<0, in: page, ids: &ids)
        #expect(elsewhere.holes.count == 1)
        try elsewhere.paste(copied, replacing: 0..<0, in: page, ids: &ids)
        #expect(marked(elsewhere, page) == ["["])

        try project.setHole(true, at: 14, in: chapter)
        #expect(marked(project, chapter).isEmpty)
        #expect(project.problems().isEmpty)
    }

    @Test("Letters an older program gave the mark lose it when the book opens")
    func stray() {
        var marks = Marks(styles: [.emphasis, .notAHole])
        let block = TextBlock(header: BlockHeader(id: BlockID(UUID())), inlines: [.text("a [[b] c", marks)])
        marks.styles.remove(.notAHole)
        var bracket = marks
        bracket.styles.insert(.notAHole)
        #expect(block.inlines == [.text("a ", marks), .text("[[", bracket), .text("b] c", marks)])
    }

    @Test("The page shows and gives back the mark on its bracket only")
    mutating func page() throws {
        var project = Project(id: ids.make())
        let chapter = try project.addSection(role: .chapter, ids: &ids)
        try project.type("He wrote [sic].", replacing: 0..<0, in: chapter, ids: &ids)
        try project.setHole(false, at: 9, in: chapter)
        let section = try #require(project.sections[chapter])
        let view = NSMutableAttributedString(attributedString: SectionText.render(section))
        // A text view gives what is typed the attributes of the letter before.
        view.insert(NSAttributedString(string: "x", attributes: view.attributes(at: 9, effectiveRange: nil)), at: 10)
        let read = SectionText.read(view, into: section, ids: &ids).section
        var expected = project
        try expected.type("x", replacing: 10..<10, in: chapter, ids: &ids)
        #expect(read.blocks.map(\.inlines) == expected.sections[chapter]?.blocks.map(\.inlines))
    }

    @Test("In the book's order, with those in footnotes and captions")
    mutating func order() throws {
        var project = Project(id: ids.make())
        let first = try project.addSection(role: .chapter, ids: &ids)
        let note = Footnote(id: ids.make(), content: [TextBlock(id: ids.make(), text: "See [which\u{2028}letter].")])
        let block = TextBlock(header: BlockHeader(id: ids.make()), inlines: [.text("The [yard] ", .none), .footnote(note), .text(" and [gate", .none), .footnote(Footnote(id: ids.make(), content: [])), .text("].", .none)])
        let section = try #require(project.sections[first])
        try project.setSection(ProjectSection(header: section.header, opening: [], scenes: [ProjectScene(id: ids.make(), blocks: [block])]))
        #expect(project.holes.map(\.words) == ["yard", "gate", "which letter"])
        #expect(project.holes.map(\.id.number) == [0, 1, 0] && project.holes[2].block == note.content[0].id)

        let before = project, inNote = project.holes[2]
        try project.setHole(false, inNote)
        #expect(project.holes.map(\.words) == ["yard", "gate"])
        try project.setHole(false, project.holes[1])
        #expect(project.holes.map(\.words) == ["yard"])
        #expect(project.sections[first]?.blocks.map(\.plainText) == before.sections[first]?.blocks.map(\.plainText))
        try project.setHole(true, inNote)
        #expect(project.holes.map(\.words) == ["yard", "which letter"])
    }
}
