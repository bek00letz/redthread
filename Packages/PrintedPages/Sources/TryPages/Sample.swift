import Foundation
import ProjectModel

/// A chapter made up for these pages. Nobody in it is real.
enum Sample {
    static func chapter() throws -> Project {
        var ids = IdentityMaker(), project = Project(id: ProjectID(UUID()), title: "The salt road", author: "Author")
        for title in ["Low water", "What the bell said"] {
            let id = try project.addSection(role: .chapter, ids: &ids)
            try project.type("Nobody had written this one yet.", replacing: 0..<0, in: id, ids: &ids)
            try project.updateSection(id) { $0.title = ExactString(title) }
        }
        let id = try project.addSection(role: .chapter, ids: &ids)
        var scenes: [[TextBlock]] = [[]]
        for line in text.split(separator: "\n").map(String.init) {
            if line == "@scene" { scenes.append([]) } else if let note = line.wholeMatch(of: /@note (.*)/)?.1, let last = scenes[scenes.count - 1].last {
                let words = last.plainText.replacing("*", with: ""), content = [TextBlock(id: ids.make(), text: ExactString(String(note)))]
                scenes[scenes.count - 1][scenes[scenes.count - 1].count - 1] = TextBlock(
                    header: last.header, inlines: [.text(ExactString(words), .none), .footnote(Footnote(id: ids.make(), content: content))]
                )
            } else { scenes[scenes.count - 1].append(TextBlock(id: ids.make(), text: ExactString(line))) }
        }
        try project.setSection(ProjectSection(
            header: SectionHeader(id: id, role: .chapter, title: "The crossing"),
            scenes: scenes.map { ProjectScene(id: ids.make(), blocks: $0) }
        ))
        return project
    }

    /// A novel from a plain file: one paragraph on each line, and "#" where a chapter begins.
    static func novel(_ url: URL) throws -> Project {
        var ids = IdentityMaker(), project = Project(id: ProjectID(UUID()), title: "A long novel", author: "Author")
        var chapters: [(title: String, blocks: [TextBlock])] = []
        for line in try String(contentsOf: url, encoding: .utf8).split(separator: "\n") {
            if line.hasPrefix("#") {
                chapters.append((line.drop { $0 == "#" || $0 == " " }.description, []))
            } else if !chapters.isEmpty {
                chapters[chapters.count - 1].blocks.append(TextBlock(id: ids.make(), text: ExactString(String(line))))
            }
        }
        for chapter in chapters {
            let id = try project.addSection(role: .chapter, ids: &ids)
            try project.setSection(ProjectSection(header: SectionHeader(id: id, role: .chapter, title: ExactString(chapter.title)), opening: chapter.blocks))
        }
        return project
    }

    private static let text = """
        Nobody in Marrow End could remember a tide going out so far. By seven the boats lay on their sides in the mud like tired animals, and beyond them, where there should have been water, the old road had come up: two lines of black posts, and between them stones laid by people whose names were on no register in the parish.
        Ilse Varga stood on the harbour wall with her shoes in her hand. She had been told about the road all her life. Her aunt used to say it went to Saint Orrin and back in the time it takes to boil a ham, and that only a fool would try it without somebody waiting at the other end.
        Nobody was waiting at the other end. That was rather the point.
        She climbed down by the iron ladder, counting the rungs, because the ninth had been missing since before the war and every child in the village knew to count. The mud was colder than she expected. It closed around her ankles, considered her for a moment, and let her go.
        The first posts were furred with weed. Somebody had cut a mark into each of them, a short stroke and a long one, always on the side that faced the land, so that you would see it only when you were coming home.
        “You’ll want to be quick,” said a voice behind her.
        It was Tobias Renn, the ferryman’s youngest, sitting on an upturned crate with a loaf under his arm. He was perhaps eleven. He looked at her shoes, then at the sky, and seemed to find both of them wanting.
        “How quick?”
        “My father does it in forty minutes. But he’s got the legs.”
        “And if I haven’t got the legs?”
        Tobias thought about this. “Then you’d want to be back before the bell,” he said. “It’s not the water in front of you that does it. It’s the water behind.”
        “You’re a comfort, Tobias.”
        “I’m only saying.” He broke the loaf and held out the larger half. “Here. My sister went over in March and she said the worst of it was being hungry.”
        Ilse took the bread. It was still warm, and she was suddenly and stupidly close to tears.
        “What did your sister go over for?”
        “Same as you, I expect,” said the boy. “She wanted to see if he was really there.”
        @scene
        The bell on Saint Orrin rang at a quarter past nine, by which time she had stopped looking at her watch. Fog had come in from the west without any fuss. It took the harbour first, then the posts, one pair after another, until the road was only as long as she could throw a stone.
        She walked with her hand out, touching wood, then nothing, then wood. Between one post and the next she said the names of the houses in Pilot Street, from the chapel down, the way her aunt had taught her to fall asleep. Renn. Osgood. The two Miss Pells. The house with the green door, which had no name because nobody had ever agreed on it.
        At the twenty-third post there was a lantern hanging from a nail, and it was lit.*
        @note The pilots of Marrow End hung a lamp on the twenty-third post whenever a boat was overdue. The custom ended with the last pilot, Jonas Varga, eleven years before this chapter begins, and the nail was thought to have rusted through.
        She stood and looked at it for longer than was sensible. The glass had been cleaned that morning; there was a thumbprint in the soot at the base, and the oil was three quarters full. Somebody had walked out here before her, in the dark, on purpose, and had walked on.
        “Uncle Jonas?” she said, not very loudly.
        The fog gave it back to her without interest. Then, from somewhere ahead and a little to the left, where by every account there was nothing at all but sand and eleven fathoms of returning sea, somebody coughed, and a chair was pushed back across a wooden floor.
        Ilse put the last of the bread in her pocket and went towards the sound.
        It took her past the lantern and off the stones. She felt the edge of the road under her heel, a clean drop of a hand’s breadth, and then planks. They had been scrubbed. Someone had gone to the trouble of laying sand along them so that a visitor shouldn’t slip.
        “Mind the step,” said the voice. “It’s not where you think it is.”
        """
}
