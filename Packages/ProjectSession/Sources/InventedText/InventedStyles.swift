#if DEBUG || INVENTED_TEXT
import ProjectModel

extension InventedText {
    /// One chapter with every look the page has.
    public static func styles() throws -> Project {
        var ids = IdentityMaker(Dice(11))
        var project = Project(id: ids.make(), title: "The Salt Ferry")
        let id = try project.addSection(role: .chapter, title: "What the drawer held", ids: &ids)
        guard let header = project.sections[id]?.header else { return project }
        func block(_ kind: BlockKind, _ text: ExactString, level: Int? = nil) -> TextBlock {
            TextBlock(header: BlockHeader(id: ids.make(), kind: kind, level: level), inlines: [.text(text, .none)])
        }
        try project.setSection(ProjectSection(header: header, scenes: [
            ProjectScene(id: ids.make(), blocks: [
                block(.epigraph, "Every drawer is a small harbour."),
                block(.heading, "The second drawer", level: 1),
                block(.paragraph, "It had stuck since spring, and it gave all at once, the way old arguments do."),
                block(.heading, "On top", level: 2),
                TextBlock(header: BlockHeader(id: ids.make()), inlines: [
                    .text("A card from the lamp house said only ", .none), .text("bonne nuit", Marks(language: "fr")),
                    .text(", in ink that had run. Below it somebody had copied out a rule:", .none),
                ]),
                block(.quote, "No lamp is to be lent, nor any boat, nor the ladder, whatever the hour and whoever may be asking for it at the door."),
                block(.paragraph, "And under the rule was the letter."),
                block(.letter, "Dear Ansgar,"),
                block(.letter, "Do not come. The chair is taken and the stove is out, and I have told them all that you were taller."),
                block(.letter, "Bring the ladder."),
                block(.paragraph, "He turned it over. On the back were four lines in pencil:"),
                block(.verse, "The tide keeps no appointments,"),
                block(.verse, "the bell keeps none for me,"),
                block(.verse, "and every door in Marrow Street"),
                block(.verse, "stands open to the sea."),
                block(.paragraph, "He read them twice, and shut the drawer."),
            ]),
        ]))
        return project
    }

    /// Quotes of one and of several paragraphs, one with a footnote at its end, and one in another language.
    public static func quotes() throws -> Project {
        var ids = IdentityMaker(Dice(12))
        var project = Project(id: ids.make(), title: "The Salt Ferry")
        let id = try project.addSection(role: .chapter, title: "The rules on the wall", ids: &ids)
        guard let header = project.sections[id]?.header else { return project }
        func block(_ kind: BlockKind, _ inlines: Inline..., language: LanguageTag? = nil) -> TextBlock {
            TextBlock(header: BlockHeader(id: ids.make(), kind: kind, language: language), inlines: inlines)
        }
        let note = Inline.footnote(Footnote(id: ids.make(), content: [TextBlock(id: ids.make(), text: "The board is gone now.")]))
        try project.setSection(ProjectSection(header: header, scenes: [
            ProjectScene(id: ids.make(), blocks: [
                block(.paragraph, .text("There was a board by the door of the harbour office. The oldest line on it was also the shortest:", .none)),
                block(.quote, .text("No lamp is to be lent, nor any boat, nor the ladder, whatever the hour and whoever may be asking for it at the door.", .none), note),
                block(.paragraph, .text("Below it, in three different hands, stood the rest.", .none)),
                block(.quote, .text("Whoever takes the last chair keeps the stove. This is not a punishment, although it has been used as one.", .none)),
                block(.quote, .text("The bell is rung for fog, for fire, and for the return of anyone given up for lost.", .none)),
                block(.quote, .text("It is ", .none), .text("not", Marks(styles: [.emphasis])), .text(" rung for supper.", .none)),
                block(.paragraph, .text("Somebody from further down the coast had added a line of their own.", .none)),
                block(.quote, .text("La marée ne prête rien, et personne ne lui a jamais rien demandé.", .none), language: "fr"),
                block(.paragraph, .text("Nobody had ever crossed it out.", .none)),
            ]),
        ]))
        return project
    }

    /// The beginning of a play, which has other styles than a novel.
    public static func play() throws -> Project {
        var ids = IdentityMaker(Dice(15))
        var project = Project(id: ids.make(), title: "The Salt Ferry", form: .stagePlay)
        let id = try project.addSection(role: .act, ids: &ids)
        guard let header = project.sections[id]?.header else { return project }
        let lines: [(BlockKind, ExactString)] = [
            (.sceneHeading, "The deck of a ferry. Fog."), (.stageDirection, "Ansgar stands at the rail."),
            (.cue, "Woman"), (.dialogue, "You’ll want to sit."), (.cue, "Ansgar"), (.dialogue, "I always stand."),
        ]
        let blocks = lines.map { TextBlock(id: ids.make(), kind: $0.0, text: $0.1) }
        try project.setSection(ProjectSection(header: header, scenes: [ProjectScene(id: ids.make(), blocks: blocks)]))
        return project
    }

    /// More chapters than any window can list.
    public static func manyChapters() throws -> Project {
        var ids = IdentityMaker(Dice(13)), dice = Dice(14)
        var project = Project(id: ids.make(), title: "The Salt Ferry")
        for day in 1...60 {
            let id = try project.addSection(role: .chapter, title: ExactString("Day \(day)"), ids: &ids)
            guard let header = project.sections[id]?.header else { continue }
            let text = TextBlock(id: ids.make(), text: ExactString(paragraph(words: 60, &dice)))
            try project.setSection(ProjectSection(header: header, scenes: [ProjectScene(id: ids.make(), blocks: [text])]))
        }
        return project
    }

    /// The small novel with nothing set aside.
    public static func novelWithNothingAside() throws -> Project {
        var project = try novel()
        for node in project.outline[.unplaced] { try project.deleteSection(node.section) }
        return project
    }
}
#endif
