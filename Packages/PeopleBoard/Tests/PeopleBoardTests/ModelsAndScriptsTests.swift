import BoardSurface
import InventedText
import PracticeBook
import ProjectModel
import StoryFacts
import StoryReading
import Testing
@testable import PeopleBoard

/// What other parts of the app bring to the board: a second model, and books that are scripts.
@MainActor @Suite(.serialized) struct ModelsAndScriptsTests {
    // MARK: More than one model

    private func model(_ name: String, _ ties: [SaidTie], waits: Bool = false) -> ReadingModel {
        let names = Listed(names: ["Mara Voss", "Tobin Hale"])
        return ReadingModel(names: names, phrases: PracticeSorter(PracticeSuggester()), ties: ToldTies(fingerprint: name, ties: ties), access: ModelAccess(waitsForAuthor: waits))
    }

    private func supposed(_ stage: Stage) -> [Tie] { stage.reader.questions.compactMap { if case .family(let tie) = $0.subject { tie } else { nil } } }

    @Test func whatASecondModelSupposesIsNoLineEither() async throws {
        let text = "At noon Mara Voss opened the gate. In the yard Tobin Hale waited. That year Tobin Hale had taught her to swim. They liked Mara Voss."
        let friends = SaidTie("Tobin Hale", "friend", "Mara Voss", quote: "had taught her to swim"), cousins = SaidTie("Tobin Hale", "cousin", "Mara Voss", quote: "had taught her to swim")
        let stage = try await Stage([text], ["Mara Voss", "Tobin Hale"], ties: [friends])
        func check(_ relations: [Relation], _ when: String) async throws {
            try await stage.settle()
            stage.page.refresh()
            #expect(stage.board.contents.threads.isEmpty && stage.page.lines.threads.isEmpty, "\(when): a line nobody is sure of")
            #expect(supposed(stage).map(\.relation) == relations, "\(when): one question about the two")
            #expect(try stage.card("Mara Voss").detail == "A question on the card", "\(when)")
        }
        try await check([.friends], "The first model")
        // One that is paid is asked only once the author says so. Until then the board stays as it was.
        stage.reader.use(model("paid", [cousins], waits: true))
        try await check([.friends], "The second one is chosen")
        #expect(stage.reader.waitingForAuthor?[.ties] != nil)
        stage.reader.readNow()
        try await check([.family], "The second one has read")
        stage.reader.use(model("told", [friends]))
        try await check([.friends], "Back to the first")

        // What the author says is a line, whoever reads from then on.
        try stage.reader.answer(try #require(stage.reader.questions.first { if case .family = $0.subject { true } else { false } }), .yes)
        for reader in [model("paid", [cousins]), model("told", [friends]), nil] {
            stage.reader.use(reader)
            try await stage.settle()
            stage.page.refresh()
            #expect(stage.page.lines.threads.map(\.label) == ["friends"])
        }
    }

    // MARK: Scripts

    private func script(_ form: FormID, _ role: SectionRole, _ lines: [(BlockKind, String)]) throws -> Project {
        var ids = IdentityMaker(InventedText.Dice(21)), project = Project(id: ids.make(), title: "Trial", form: form)
        let id = try project.addSection(role: role, ids: &ids)
        let header = try #require(project.sections[id]).header
        var scenes: [ProjectScene] = []
        for (kind, words) in lines {
            let block = TextBlock(id: ids.make(), kind: kind, text: ExactString(words))
            if kind == .sceneHeading || scenes.isEmpty { scenes.append(ProjectScene(id: ids.make(), blocks: [block])) } else {
                scenes[scenes.count - 1] = ProjectScene(id: ids.make(), blocks: scenes[scenes.count - 1].blocks + [block])
            }
        }
        try project.setSection(ProjectSection(header: header, scenes: scenes))
        return project
    }

    /// Whoever speaks is on the board, however the name is typed. Where it happens is no person. A film is one script, so what they
    /// have in common is counted in scenes.
    @Test(arguments: [(FormID.screenplay, SectionRole.script, BlockKind.action), (.stagePlay, .act, .stageDirection)])
    func aScriptHasItsSpeakers(form: FormID, role: SectionRole, telling: BlockKind) async throws {
        let stage = try await Stage([], [], hasModel: false, book: try script(form, role, [
            (.sceneHeading, "INT. MARROW HOUSE - NIGHT"), (telling, "The lamp is out."), (.cue, "Ansgar"), (.dialogue, "Who left it?"), (.cue, "Ilse"), (.dialogue, "Nobody did."),
            (.sceneHeading, "EXT. FERRY - DAY"), (telling, "Fog."), (.cue, "ANSGAR (V.O.)"), (.dialogue, "I always stand."),
            (.sceneHeading, "INT. MARROW HOUSE - DAY"), (.cue, "Ansgar"), (.dialogue, "Ilse was here."), (.cue, "Ilse"), (.dialogue, "I am."),
        ]))
        let names = Set(stage.page.people.values.map(\.name))
        #expect(names == ["Ansgar", "Ilse"], "\(names)")
        #expect(try stage.card("Ansgar").detail == "In 3 scenes" && stage.card("Ilse").detail == "In 2 scenes")
        let ilse = try stage.name("Ilse")
        stage.board.picked = [ilse]
        stage.page.board(stage.board, didPick: [ilse])
        #expect(try stage.card("Ansgar").detail == "2 scenes in common")
    }
}
