#if DEBUG || INVENTED_TEXT
import Foundation
import ProjectModel

extension InventedText {
    /// A short book with "tide" in it everywhere it can be: in capitals, across a change of style, in titles, footnotes and
    /// a caption, twice in one sentence, inside longer words, and in what is not placed.
    public static func tides() throws -> Illustrated {
        var ids = IdentityMaker(Dice(71))
        var project = Project(id: ids.make(), title: "The Salt Ferry")
        func plain(_ text: String) -> TextBlock { TextBlock(id: ids.make(), text: ExactString(text)) }
        func rich(_ inlines: Inline...) -> TextBlock { TextBlock(header: BlockHeader(id: ids.make()), inlines: inlines) }
        func words(_ text: String, _ styles: Set<InlineStyle> = []) -> Inline { .text(ExactString(text), Marks(styles: styles)) }
        func note(_ text: String) -> Inline { .footnote(Footnote(id: ids.make(), content: [plain(text)])) }
        func add(
            _ role: SectionRole, _ title: ExactString, in zone: OutlineZone = .body, _ scenes: [(ExactString, [TextBlock])]
        ) throws {
            let id = try project.addSection(role: role, title: title, in: zone, ids: &ids)
            guard let header = project.sections[id]?.header else { return }
            try project.setSection(ProjectSection(header: header, scenes: scenes.map {
                ProjectScene(id: ids.make(), title: $0.0, blocks: $0.1)
            }))
        }
        let harbour = drawing(width: 1200, height: 640)
        guard let shown = AssetName(data: harbour, fileExtension: "png") else { return Illustrated(project: project, pictures: []) }
        try add(.epigraph, "", in: .front, [("", [plain("Nobody owns the tide, and nobody has ever managed to lend it.")])])
        try add(.chapter, "The crossing", [
            ("", [
                plain("Tide first, then wind, then breakfast: that was the order of things aboard, and nobody had ever thought to ask why."),
                rich(
                    words("Ansgar had been told that the "), words("ti", [.emphasis]), words("de would wait for a man who was polite to it"),
                    note("The oldest tide table in the harbour says the same, though in worse handwriting."),
                    words(". He took off his hat. The tide did not wait, and the next tide was no better.")
                ),
                plain("“You’ll want the high tide,” said the woman beside him. “Everyone wants the high tide.” She had a crate on her lap, and something in the crate was breathing."),
            ]),
            ("Before the tide", [
                plain("His father had kept the light for the whole of the bad winter, and had written one line in the log for every night of it. Wind. Lamp lit. Nobody."),
                plain("On the last page there was a different hand. HIGH TIDE, it said, and nothing else."),
            ]),
        ])
        try add(.chapter, "High tide", [
            ("", [
                plain("There was no wind on the morning the bells rang by themselves. The harbour master slept in his hat."),
                rich(.picture(Picture(
                    id: ids.make(), asset: shown, alternativeText: "A boat on a calm sea",
                    caption: [plain("The harbour at low tide, as it was remembered.")]
                ))),
                plain("By noon the tidewater had reached the third step, and somebody had put out a chair for it."),
            ]),
        ])
        try add(.chapter, "Three bells for the door", [("", [plain("It took him until dark to work the letter free.")])])
        try add(.loose, "Cut: the auction", in: .unplaced, [("", [plain("Lot nine was a door with no house. It had come in on the tide.")])])
        return Illustrated(project: project, pictures: [harbour])
    }
}
#endif
