// An optimised build has none of this unless it is asked for, so the app people get never carries it.
#if DEBUG || INVENTED_TEXT
import Foundation
import ProjectModel

/// Projects for tests and screenshots. Every word was invented for this.
public enum InventedText {
    /// Numbers that come out the same every time.
    public struct Dice: RandomNumberGenerator, Sendable {
        private var state: UInt64

        public init(_ seed: UInt64) { state = seed }

        public mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var mixed = state
            mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
            mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
            return mixed ^ (mixed >> 31)
        }
    }

    private static let openings = [
        "By the time the ferry turned", "Nobody at the lamp house", "All that winter", "She had been told that",
        "In the second drawer", "Before the bells", "The postmaster’s daughter", "Along the sea wall",
        "He counted the steps again, and", "On the morning of the auction", "Where the road gave out", "Afterwards",
    ]
    private static let middles = [
        "the tide had already taken the lower path", "someone had left a kettle singing on the stove",
        "the gulls kept their distance", "a door stood open that ought to have been locked",
        "the ledger was missing a page", "there was salt in everything, even the bread",
        "two boats came in without their lamps", "the clock struck a number that did not exist",
        "nobody would say whose coat it was", "the rain went on being polite about it",
    ]
    private static let endings = [
        "and that was the end of the argument.", "though she would not remember it that way.",
        "which suited everyone but the cat.", "and he wrote it down before he could forget.",
        "as if the whole town had agreed on it.", "but the light on the point stayed dark.",
        "and still no one had sent for the harbour master.", "so they waited — as people there always did.",
    ]

    public static func sentence(_ dice: inout Dice) -> String {
        [openings, middles, endings].map { $0.randomElement(using: &dice) ?? "" }.joined(separator: " ")
            .replacingOccurrences(of: "that the", with: "the")
    }

    static func paragraph(words: Int, _ dice: inout Dice) -> String {
        var text = "", count = 0
        while count < words {
            let next = sentence(&dice)
            text += (text.isEmpty ? "" : " ") + next
            count += next.split(separator: " ").count
        }
        return text
    }

    /// A project of a given size, for measuring.
    public static func long(
        chapters: Int, wordsPerChapter: Int, scenesPerChapter: Int = 6, seed: UInt64 = 7
    ) throws -> Project {
        var dice = Dice(seed), ids = IdentityMaker(Dice(seed + 1))
        var project = Project(id: ids.make(), title: "The Long Tide")
        for _ in 0..<chapters {
            let id = try project.addSection(role: .chapter, ids: &ids)
            guard let header = project.sections[id]?.header else { continue }
            let scenes = (0..<scenesPerChapter).map { _ -> ProjectScene in
                var blocks: [TextBlock] = [], count = 0
                while count < wordsPerChapter / scenesPerChapter {
                    let text = paragraph(words: Int.random(in: 20...110, using: &dice), &dice)
                    count += text.split(separator: " ").count
                    blocks.append(TextBlock(id: ids.make(), text: ExactString(text)))
                }
                return ProjectScene(id: ids.make(), blocks: blocks)
            }
            try project.setSection(ProjectSection(header: header, scenes: scenes))
        }
        return project
    }

    /// A small novel with everything the sidebar can show.
    public static func novel() throws -> Project {
        var ids = IdentityMaker(Dice(3))
        var project = Project(id: ids.make(), title: "The Salt Ferry")
        func plain(_ text: String) -> TextBlock { TextBlock(id: ids.make(), text: ExactString(text)) }
        func rich(_ pieces: [(String, Set<InlineStyle>)]) -> TextBlock {
            TextBlock(header: BlockHeader(id: ids.make()), inlines: pieces.map {
                .text(ExactString($0.0), Marks(styles: $0.1))
            })
        }
        func write(_ id: SectionID, opening: [TextBlock] = [], scenes: [(String, [TextBlock])] = []) throws {
            guard let header = project.sections[id]?.header else { return }
            try project.setSection(ProjectSection(header: header, opening: opening, scenes: scenes.map {
                ProjectScene(id: ids.make(), title: ExactString($0.0), blocks: $0.1)
            }))
        }

        let dedication = try project.addSection(role: .dedication, in: .front, ids: &ids)
        try write(dedication, opening: [plain("For whoever kept the lamp lit.")])
        let epigraph = try project.addSection(role: .epigraph, in: .front, ids: &ids)
        try write(epigraph, opening: [plain("Nobody owns the tide, and nobody has ever managed to lend it.")])

        let low = try project.addSection(role: .part, title: "Low water", ids: &ids)
        let crossing = try project.addSection(role: .chapter, title: "The crossing", inside: low, ids: &ids)
        try write(crossing, scenes: [
            ("", [
                rich([
                    ("The ", []), ("Marrow", [.emphasis]),
                    (" was a flat-bottomed boat with no keel and a great many opinions, and by the time she had cleared the sea wall everyone aboard was wet to the knee.", []),
                ]),
                plain("Ansgar stood at the rail and watched the town fold itself away: first the chandler’s, then the lamp house, then the long grey shed where the nets were hung. He had lived there for thirty-one years and it took eleven minutes to disappear."),
                plain("“You’ll want to sit,” said the woman beside him. She had a crate on her lap, and something in the crate was breathing."),
                rich([
                    ("“I ", []), ("always", [.emphasis]), (" stand,” he said, and the ferry, which had been waiting for exactly that, dropped a yard to the left.", []),
                ]),
                plain("When he had picked himself up she was looking politely at the water. “It’s the bar,” she said. “It does that to everyone once. After that it’s only habit.”"),
            ]),
            ("", [
                plain("Below deck there were nine chairs and a stove. Eight of the chairs were taken by people who had plainly crossed before, because they had brought cushions."),
                plain("Ansgar took the ninth. It had a short leg, and someone had levelled it with a folded letter. He could read three words of it from where he sat: do not come."),
            ]),
            ("The lamp house, before", [
                plain("His father had kept the light for the whole of the bad winter, and had written one line in the log for every night of it. Most of them said the same thing. Wind. Lamp lit. Nobody."),
                plain("On the last page there was a different hand."),
            ]),
        ])
        let letter = try project.addSection(role: .chapter, title: "A letter under the chair", inside: low, ids: &ids)
        try write(letter, scenes: [("", [plain("It took him until dark to work the letter free.")])])
        let third = try project.addSection(role: .chapter, inside: low, ids: &ids)
        try write(third, scenes: [
            ("", [plain("The harbour master slept in his hat.")]),
            ("", [TextBlock(id: ids.make())]),
        ])

        let high = try project.addSection(role: .part, title: "High water", ids: &ids)
        let bells = try project.addSection(role: .chapter, title: "Three bells for the door", inside: high, ids: &ids)
        try write(bells, scenes: [("", [plain("There was no wind on the morning the bells rang by themselves.")])])
        _ = try project.addSection(role: .chapter, inside: high, ids: &ids)

        let thanks = try project.addSection(role: .acknowledgements, in: .back, ids: &ids)
        try write(thanks, opening: [plain("To the ferry, which never once arrived on time.")])
        let cut = try project.addSection(role: .loose, title: "Cut: the auction", in: .unplaced, ids: &ids)
        try write(cut, scenes: [("", [plain("Lot nine was a door with no house.")])])
        return project
    }

    public static let longTitle: ExactString =
        "In which the ferry is late, the harbour master is asleep in his hat, and somebody at last reads out the letter that was holding up the chair"
}
#endif
