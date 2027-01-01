import ProjectModel
import StoryFacts
import StoryMemory
import Testing

/// Who is in a scene: whoever the story itself puts there, and nobody it only speaks of.
struct AppearanceTests {
    private func there(_ desk: Desk) async -> [[String]] {
        let all = await desk.read().appearances(desk.record).all
        return desk.text.project.outline.all.map { id in
            all.filter { $0.section == id && $0.isThere }.compactMap { one in if case .item(let who) = one.who { desk.record.entity(who)?.label } else { nil } }
        }
    }

    @Test func whoeverIsOnlySpokenOfIsNotThere() async throws {
        let desk = try await Desk(
            "Mara locked the door. Mara sat down.",
            "Mara came in. “Tom is late,” she said. “Tom is always late,” said Mara.",
            "Mara looked up once.",
            "Tom’s coat hung there, and Tom’s hat with it.",
            "“Go home,” said Tom. Mara stayed. Tom shrugged, and Mara laughed.",
            "Mara dreamed of Tom. Tom was young there. Tom laughed.",
            "Mara said that Tom had left. Mara believed that Tom was ill, and that Tom would die.",
            "Mara watched Tom, and Tom said nothing. Mara sat down."
        )
        let found = await there(desk)
        #expect(found == [["Mara"], ["Mara"], [], [], ["Tom", "Mara"], [], ["Mara"], ["Mara", "Tom"]])
    }

    @Test func lettersDoNotBringAnybody() async throws {
        let desk = try await Desk("Dear Mara,\n\nMara would laugh. Tom fell in, and Tom swam.\n\nMara folded it. Mara went out.", kinds: [.letter, .letter, .paragraph])
        #expect(await there(desk) == [["Mara"]])
    }

    @Test func inAScriptWhoeverSpeaksIsThere() async throws {
        let desk = try await Desk(
            "INT. MILL - NIGHT\n\nTom is asleep by the door.\n\nMara\n\nWake up.", kinds: [.sceneHeading, .action, .cue, .dialogue]
        )
        #expect(await there(desk) == [["Tom", "Mara"]])
        let voice = try await Desk("Mara (V.O.)\n\nI never saw Tom again.", kinds: [.cue, .dialogue])
        #expect(await there(voice) == [[]])
    }

    @Test func nobodyIsSaidToBeAwayWhereTheNameMayBeTheirs() async throws {
        var desk = try await Desk("Tom came. Tom sat down.")
        let id = desk.id("Tom")
        #expect(await desk.read().appearances(desk.record).perhaps.isEmpty)
        let at = desk.record.entities.firstIndex { $0.id == id }!
        for index in desk.record.entities[at].mentions.indices { desk.record.entities[at].mentions[index].judgement = Judgement(.question, [.severalShareThisName]) }
        let found = await desk.read().appearances(desk.record)
        #expect(found.all.isEmpty && found.perhaps.values.first == [id])
    }
}
