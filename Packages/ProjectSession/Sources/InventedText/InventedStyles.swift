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
}
#endif
