import Foundation
import ProjectModel

// Small examples of every form in the brief. All of the text was invented for these tests.

struct Sample {
    var project: Project
    var ids: IdentityMaker

    init(_ form: FormID, _ title: ExactString, seed: UInt64) {
        ids = .repeatable(seed)
        project = Project(id: ids.make(), title: title, language: "en", form: form)
    }

    /// Replaces a section's text. Every inner list is one scene; without scenes everything is opening.
    mutating func write(
        _ section: SectionID, opening: [TextBlock] = [], scenes: [(ExactString, [TextBlock])] = []
    ) throws {
        guard let header = project.sections[section]?.header else { throw EditError.noSuchSection }
        let built = scenes.map { title, blocks in ProjectScene(id: ids.make(), title: title, blocks: blocks) }
        try project.setSection(ProjectSection(header: header, opening: opening, scenes: built))
    }

    mutating func block(_ kind: BlockKind, _ text: ExactString, language: LanguageTag? = nil) -> TextBlock {
        TextBlock(id: ids.make(), kind: kind, text: text, language: language)
    }

    mutating func rich(_ inlines: [Inline]) -> TextBlock {
        TextBlock(header: BlockHeader(id: ids.make()), inlines: inlines)
    }

    mutating func footnote(_ text: ExactString) -> Inline {
        let content = block(.paragraph, text)
        return .footnote(Footnote(id: ids.make(), content: [content]))
    }

    mutating func picture(_ number: Int, _ placement: PicturePlacement, _ words: ExactString) -> Inline {
        // Not a real file's fingerprint; tests that save pictures add real ones.
        let digits = String(number, radix: 16)
        let name = AssetName(String(repeating: "0", count: 64 - digits.count) + digits + ".png")!
        let caption = block(.paragraph, words)
        return .picture(Picture(
            id: ids.make(), asset: name, placement: placement, alternativeText: words, caption: [caption]
        ))
    }
}

enum Samples {
    static func make(_ form: FormID) throws -> Project? {
        switch form {
        case .novel: try novel()
        case .novella: try novella()
        case .shortStory: try shortStory()
        case .storyCollection: try collection()
        case .memoir: try memoir()
        case .essays: try essays()
        case .narrativeNonfiction: try nonfiction()
        case .childrensBook: try childrensBook()
        case .verse: try verse()
        case .screenplay: try screenplay()
        case .stagePlay: try stagePlay()
        default: nil
        }
    }

    static func novel() throws -> Project {
        var sample = Sample(.novel, "The Salt Ferry", seed: 101)
        let dedication = try sample.project.addSection(role: .dedication, in: .front, ids: &sample.ids)
        try sample.write(dedication, opening: [sample.block(.paragraph, "For whoever kept the lamp lit.")])
        let part = try sample.project.addSection(role: .part, title: "Low water", ids: &sample.ids)
        let first = try sample.project.addSection(role: .chapter, title: "The crossing", inside: part, ids: &sample.ids)
        let second = try sample.project.addSection(role: .chapter, title: "Ильза", inside: part, ids: &sample.ids)
        let note = sample.footnote("A korv is a flat boat with no keel.")
        try sample.write(
            first,
            opening: [sample.block(.epigraph, "Nobody owns the tide.")],
            scenes: [
                ("On deck", [
                    sample.rich([
                        .text("The ", .none), .text("Marrow", Marks(styles: [.emphasis])),
                        .text(" was a korv", .none), note, .text(", and it leaked.", .none),
                    ]),
                    sample.rich([
                        .text("“", .none), .text("Noapte bună", Marks(language: "ro")),
                        .text(",” she said, and went below.", .none),
                    ]),
                ]),
                ("", [
                    sample.block(.letter, "Dear Ansgar,"),
                    sample.block(.letter, "The harbour is shut. Do not come."),
                    sample.block(.verse, "Three bells for the drowned,"),
                    sample.block(.verse, "and one for the door."),
                ]),
            ]
        )
        try sample.write(second, scenes: [
            ("Arrival", [sample.block(.paragraph, "Ильза считала чаек.", language: "ru"), sample.rich([sample.picture(1, .ornament, "A gull")])]),
            ("", [TextBlock(id: sample.ids.make())]),
        ])
        if let planned = sample.project.sections[second]?.scenes.last {
            try sample.project.updateScene(planned.id) { $0.note = "She finds the ledger. Rain." }
        }
        let loose = try sample.project.addSection(role: .loose, title: "Cut: the auction", in: .unplaced, ids: &sample.ids)
        try sample.write(loose, scenes: [("Auction", [sample.block(.paragraph, "Lot nine was a door with no house.")])])

        let ilse = sample.project.addItem("Ilse", foundAs: .person, ids: &sample.ids)
        try sample.project.updateItem(ilse) { $0.otherNames = [.init("Ильза", language: "ru")] }
        let harbour = sample.project.addItem("The harbour", foundAs: .place, ids: &sample.ids)
        let lamp = sample.project.addItem("The lamp room", foundAs: .place, ids: &sample.ids)
        try sample.project.setContainer(lamp, within: harbour)
        let ledger = sample.project.addItem("Who has the ledger?", foundAs: .openQuestion, ids: &sample.ids)
        let clue = sample.project.addKind(
            name: "Clue", icon: "magnifyingglass", color: .custom(.init("#E8C9D4")!), ids: &sample.ids
        )
        try sample.project.assignKind(clue, to: .item(ledger))
        if let block = sample.project.sections[first]?.scenes.first?.blocks.first,
           let passage = sample.project.passage(in: block.id, 0..<10) {
            sample.project.addDecision(.onPurpose, about: [.item(ledger)], passages: [passage], ids: &sample.ids)
        }
        return sample.project
    }

    /// The marked novel with every answer format 1.2 added.
    static func answered() throws -> Project {
        var ids = IdentityMaker.repeatable(130)
        var project = try marked()
        let world = project.worlds[0].id, ilse = Subject.item(project.items[0].id), stranger = Subject.item(ids.make())
        let blocks = project.outline.all.compactMap { project.sections[$0] }.flatMap(\.blocks).filter { $0.length > 8 }
        func words(_ number: Int, _ range: Range<Int>) -> Passage { project.passage(in: blocks[number].id, range)! }
        project.addDecision(.fact, about: [ilse], passages: [words(0, 0..<3)], answer: "looks", names: ["Ilse"], in: world, ids: &ids)
        project.addDecision(.notAbout, about: [stranger], passages: [words(1, 0..<6)], names: ["Marrow"], in: world, ids: &ids)
        project.addDecision(.misread, passages: [words(1, 7..<11)], ids: &ids)
        project.addDecision(.stillFits, passages: [words(0, 4..<8), words(2, 0..<5)], ids: &ids)
        for kind in [.timeAnchor, .realHistory, .notADate] as [Decision.Kind] {
            project.addDecision(kind, passages: [words(3, 0..<4)], ids: &ids)
        }
        project.addDecision(.countedFrom, passages: [words(3, 0..<4), words(4, 0..<3)], ids: &ids)
        project.addDecision(.sameTime, passages: [words(3, 0..<4), words(4, 0..<3)], ids: &ids)
        project.addDecision(.born, about: [ilse], answer: "1902-05", names: ["Ilse"], in: world, isReal: true, ids: &ids)
        project.addDecision(.born, about: [stranger], answer: "1877", names: ["Marrow"], in: world, ids: &ids)
        project.addDecision(.later, passages: [words(2, 0..<5)], answer: Decision.Kind.fact.name, comesBack: "2031-04-02", ids: &ids)
        project.addDecision(.neverAsk, answer: Decision.Kind.sameThing.name, names: ["Ilse", "Marrow"], in: world, ids: &ids)
        return project
    }

    /// The novel with everything format 1.1 added.
    static func marked() throws -> Project {
        var ids = IdentityMaker.repeatable(120)
        var project = try novel()
        let world = project.worlds[0].id
        let chapters = project.sections.values.filter { $0.header.role == .chapter }.sorted { $0.title.string < $1.title.string }
        let tide = project.addLabel(name: "Check the tide", color: .custom(.init("#A0C4E8")!), at: 1, ids: &ids)
        try project.updateLabel(tide) { $0.extras["later"] = .number("1.50") }
        try project.setLabel(tide, of: .scene(chapters[0].scenes[0].id))
        try project.setLabel(project.labels[2].id, of: .section(chapters[1].id))
        project.wordTarget = 90_000
        project.dayTarget = 400
        try project.updateSection(chapters[0].id) { $0.wordTarget = 3500 }
        project.addDecision(.sameThing, names: ["Ilse", "Ильза"], in: world, ids: &ids)
        project.addDecision(.isA, answer: Finding.place.name, names: ["Marrow"], in: world, ids: &ids)
        return project
    }

    static func novella() throws -> Project {
        var sample = Sample(.novella, "Eleven Windows", seed: 102)
        for (title, text) in [("One", "The house had eleven windows and ten rooms."), ("Two", "He counted again from the garden.")] as [(ExactString, ExactString)] {
            let chapter = try sample.project.addSection(role: .chapter, title: title, ids: &sample.ids)
            try sample.write(chapter, scenes: [("", [sample.block(.paragraph, text)])])
        }
        return sample.project
    }

    /// One unbroken piece: a single section, no title, no scene.
    static func shortStory() throws -> Project {
        var sample = Sample(.shortStory, "The Spare Key", seed: 103)
        let story = try sample.project.addSection(role: .story, ids: &sample.ids)
        try sample.write(story, opening: [
            sample.block(.paragraph, "The key fitted every lock in the street but hers."),
            sample.block(.paragraph, "By Thursday the neighbours had begun to knock."),
        ])
        return sample.project
    }

    /// Two separate worlds, each with its own Anna.
    static func collection() throws -> Project {
        var sample = Sample(.storyCollection, "Small Weather", seed: 104)
        let first = try sample.project.addSection(role: .story, title: "Hail", ids: &sample.ids)
        let second = try sample.project.addSection(role: .story, title: "Fog", ids: &sample.ids)
        try sample.write(first, scenes: [("", [sample.block(.paragraph, "Anna sold umbrellas and hated rain.")])])
        try sample.write(second, scenes: [("", [sample.block(.paragraph, "Anna, who was nine, had never seen the hill.")])])
        for section in [first, second] {
            sample.project.addItem("Anna", foundAs: .person, in: sample.project.world(of: section), ids: &sample.ids)
        }
        return sample.project
    }

    static func memoir() throws -> Project {
        var sample = Sample(.memoir, "A Year of Bread", seed: 105)
        let prologue = try sample.project.addSection(role: .prologue, title: "Flour", ids: &sample.ids)
        try sample.write(prologue, scenes: [("", [sample.block(.paragraph, "I learned to bake the winter the oven broke.")])])
        let chapter = try sample.project.addSection(role: .chapter, title: "January", ids: &sample.ids)
        try sample.write(chapter, scenes: [("", [
            sample.rich([.text("My aunt kept a list", .none), sample.footnote("The list is lost. This is from memory."), .text(" of every loaf.", .none)]),
        ])])
        return sample.project
    }

    /// Headings instead of scenes.
    static func essays() throws -> Project {
        var sample = Sample(.essays, "On Ordinary Doors", seed: 106)
        let essay = try sample.project.addSection(role: .essay, title: "Hinges", ids: &sample.ids)
        var heading = BlockHeader(id: sample.ids.make(), kind: .heading)
        heading.level = 2
        try sample.write(essay, opening: [
            sample.block(.paragraph, "A door is a wall that has agreed to negotiate."),
            TextBlock(header: heading, inlines: [.text("What hinges know", .none)]),
            sample.block(.quote, "Oil is cheaper than patience."),
            sample.rich([.text("See the ", .none), .text("catalogue", Marks(link: "https://example.com/doors?a=1&b=2")), .text(".", .none)]),
        ])
        return sample.project
    }

    static func nonfiction() throws -> Project {
        var sample = Sample(.narrativeNonfiction, "The Bridge Nobody Ordered", seed: 107)
        let chapter = try sample.project.addSection(role: .chapter, title: "The invoice", ids: &sample.ids)
        try sample.write(chapter, scenes: [("The office", [
            sample.rich([.text("The invoice arrived on a Monday.", .none), sample.footnote("Town archive, box 4 (invented).")]),
            sample.rich([sample.picture(2, .inText, "The invoice, stained")]),
        ])])
        let notes = try sample.project.addSection(role: .notes, title: "Sources", in: .back, ids: &sample.ids)
        try sample.write(notes, opening: [sample.block(.paragraph, "All sources here are made up.")])
        return sample.project
    }

    /// Laid out by the spread: a picture and a few words on each.
    static func childrensBook() throws -> Project {
        var sample = Sample(.childrensBook, "Otter Loses a Button", seed: 108)
        for (number, words) in ["Otter had four buttons.", "Now Otter had three. 🦦"].enumerated() {
            let spread = try sample.project.addSection(role: .spread, ids: &sample.ids)
            try sample.write(spread, opening: [
                sample.rich([sample.picture(10 + number, .spread, "Otter by the river")]),
                sample.block(.paragraph, ExactString(words)),
            ])
        }
        return sample.project
    }

    static func verse() throws -> Project {
        var sample = Sample(.verse, "Tin Roof Hours", seed: 109)
        let poem = try sample.project.addSection(role: .poem, title: "Four o’clock", ids: &sample.ids)
        try sample.write(poem, opening: [
            sample.block(.verse, "The rain has one idea"),
            sample.block(.verse, "    and says it to the roof."),
            sample.block(.verse, ""),
            sample.block(.verse, "The roof says yes,\u{2028}yes."),
        ])
        let other = try sample.project.addSection(role: .poem, title: "שיר קטן", ids: &sample.ids)
        try sample.write(other, opening: [sample.block(.verse, "הגשם יודע", language: "he"), sample.block(.verse, "את שמי", language: "he")])
        return sample.project
    }

    static func screenplay() throws -> Project {
        var sample = Sample(.screenplay, "Lost Property", seed: 110)
        let script = try sample.project.addSection(role: .script, ids: &sample.ids)
        try sample.write(script, scenes: [
            ("", [
                sample.block(.sceneHeading, "INT. LOST PROPERTY OFFICE - NIGHT"),
                sample.block(.action, "Shelves of umbrellas. MIRA stamps a form."),
                sample.block(.cue, "MIRA"),
                sample.block(.parenthetical, "(without looking up)"),
                sample.block(.dialogue, "Describe the shadow."),
                sample.block(.cue, "OLD MAN"),
                sample.block(.dialogue, "Tall. Mine."),
                sample.block(.transition, "CUT TO:"),
            ]),
            ("", [
                sample.block(.sceneHeading, "EXT. PLATFORM 4 - DAWN"),
                sample.block(.action, "A shadow waits for a train."),
            ]),
        ])
        return sample.project
    }

    static func stagePlay() throws -> Project {
        var sample = Sample(.stagePlay, "The Long Table", seed: 111)
        let cast = try sample.project.addSection(role: .castList, title: "Characters", in: .front, ids: &sample.ids)
        try sample.write(cast, opening: [sample.block(.paragraph, "BRAN, a carpenter"), sample.block(.paragraph, "TEA, his sister")])
        let act = try sample.project.addSection(role: .act, title: "Act one", ids: &sample.ids)
        try sample.write(act, scenes: [("Scene one", [
            sample.block(.sceneHeading, "A kitchen. The table is too long for it."),
            sample.block(.cue, "TEA"),
            sample.block(.dialogue, "Where does it end?"),
            sample.block(.stageDirection, "BRAN measures. He measures again."),
            sample.block(.cue, "BRAN"),
            sample.block(.dialogue, "Next door."),
        ])])
        return sample.project
    }
}
