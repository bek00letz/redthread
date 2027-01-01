#if DEBUG || INVENTED_TEXT
import ProjectModel

extension InventedText {
    /// A book with people and places the background reading finds things out about, and with things it has to ask.
    public static func cast() throws -> Project {
        var ids = IdentityMaker(Dice(41)), project = Project(id: ids.make(), title: "The Keeper of Larkhouse")
        let chapters: [(ExactString, [[String]])] = [
            ("The lamp", [[
                "Ilse Brandt kept the lamp at Larkhouse. She had grey eyes and a limp from the winter of the ice.",
                "Larkhouse was a narrow wooden building on the point. It smelled of tar and old rope.",
                "Her brother Tobin was a baker in Vell. He had red hair and carried a brass key everywhere.",
                "“You never sleep,” said Tobin.",
                "Ilse looked at the water. “Somebody has to count the boats.”",
            ], [
                "In the morning Ilse walked down to Vell. The harbour lay quiet, and the bakery was dark.",
                "Greta Holm was the harbour master. She wore a blue coat and never took it off.",
            ]]),
            ("What the tide left", [[
                "Tobin came back from Vell with a crate of apples. Tobin had black hair, and salt in it.",
                "Greta met Ilse at the sea wall. She had a scar on her left hand.",
                "“Your brother owes me a boat,” said Greta. “Tobin owes everybody a boat.”",
            ], [
                "The captain slept in the ninth chair. Nobody knew the captain, and the captain knew nobody.",
                "Merrow had been mentioned twice. Merrow was not on the list.",
            ]]),
            ("A coat on the hook", [[
                "The kitchen at Larkhouse was warm. Ilse hung the blue coat on the hook and said nothing.",
                "Brandt was the name on the letter. Ilse had been a nurse in Ostrey before the war.",
                "Greta Holm lived in Vell, above the bakery. She was afraid of birds.",
            ]]),
        ]
        for (title, scenes) in chapters {
            let id = try project.addSection(role: .chapter, title: title, ids: &ids)
            guard let header = project.sections[id]?.header else { continue }
            try project.setSection(ProjectSection(header: header, scenes: scenes.map { lines in
                ProjectScene(id: ids.make(), blocks: lines.map { TextBlock(id: ids.make(), text: ExactString($0)) })
            }))
        }
        return project
    }

    /// The same with two chapters more, told by somebody who never says who they are.
    public static func castWithNarrator() throws -> Project {
        var project = try cast(), ids = IdentityMaker(Dice(43))
        for (title, text) in [
            ("The ninth chair", "I slept in the ninth chair. My boots were wet, and I had green eyes, or so they told me. I counted the boats until I lost them."),
            ("What I kept", "I kept the brass key. I never gave it back to Tobin. My hands still smell of it when I wake."),
        ] as [(ExactString, ExactString)] {
            let id = try project.addSection(role: .chapter, title: title, ids: &ids)
            guard let header = project.sections[id]?.header else { continue }
            try project.setSection(ProjectSection(header: header, scenes: [ProjectScene(id: ids.make(), blocks: [TextBlock(id: ids.make(), text: text)])]))
        }
        return project
    }
}
#endif
