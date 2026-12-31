import Foundation
import ProjectModel
@testable import StoryMemory
import Testing

/// What the author told the memory, kept in the project and read back.
struct StoredAnswerTests {
    private func every(_ project: Project, _ id: ItemID) -> [AuthorAnswer] {
        let world = project.world
        return [
            .same("Ann", "Ann Lee", in: world), .different("Ann", "Kit", in: world), .onlyOne("Kit", in: world),
            .notAName("Rose", in: world), .kind("Marrow", .place, in: world), .kind("Kit", .person, in: world),
            .mention(project.passage("Ann"), is: id), .inside("Kitchen", "Marrow", in: world),
            .notInside("Marrow", "Kitchen", in: world),
        ]
    }

    @Test func everyAnswerComesBackInOrder() throws {
        var project = try Project.story("Ann Lee sat with Kit in the Kitchen of the Marrow.")
        var ids = IdentityMaker()
        let answers = every(project, ids.make())
        for answer in answers { project.keep(answer, ids: &ids) }
        #expect(project.authorAnswers == answers)
        #expect(project.decisions.count == answers.count)
        // Letters that only look alike stay as they were typed.
        project.keep(.notAName("e\u{301}", in: project.world), ids: &ids)
        guard case .notAName(let name, _)? = project.authorAnswers.last else { return #expect(Bool(false)) }
        #expect(Array(name.utf8) == Array("e\u{301}".utf8))
    }

    @Test func aLaterAnswerReplacesTheEarlierOneToTheSameQuestion() throws {
        var project = try Project.story("Ann Lee sat with Kit.")
        var ids = IdentityMaker()
        let world = project.world, first: ItemID = ids.make(), second: ItemID = ids.make()
        project.addDecision(.onPurpose, answer: "Leave it", ids: &ids)
        for answer in [
            .same("Ann", "Kit", in: world), .kind("Kit", .place, in: world), .mention(project.passage("Kit"), is: first),
            .inside("Kit", "Ann", in: world), .inside("Ann", "Kit", in: world), .different("Kit", "Ann", in: world),
            .kind("Kit", .person, in: world), .mention(project.passage("Kit"), is: second), .notInside("Kit", "Ann", in: world),
        ] as [AuthorAnswer] { project.keep(answer, ids: &ids) }
        #expect(project.authorAnswers == [
            .inside("Ann", "Kit", in: world), .different("Kit", "Ann", in: world), .kind("Kit", .person, in: world),
            .mention(project.passage("Kit"), is: second), .notInside("Kit", "Ann", in: world),
        ])
        #expect(project.decisions.first?.kind == .onPurpose)
    }

    @Test func whatANewerVersionSaidIsLeftAloneAndKept() throws {
        var project = try Project.story("Ann Lee sat.")
        var ids = IdentityMaker()
        project.addDecision(.isA, answer: "ship", names: ["Marrow"], in: project.world, ids: &ids)
        project.addDecision(.sameThing, names: ["Ann", "Annie", "Nan"], in: project.world, ids: &ids)
        project.addDecision("sounds-like", names: ["Ann"], in: project.world, ids: &ids)
        project.keep(.kind("Marrow", .place, in: project.world), ids: &ids)
        #expect(project.authorAnswers == [.kind("Marrow", .place, in: project.world)])
        #expect(project.decisions.count == 4)
    }

    /// What the author said beats plain rules and a model, whether those two agree or not.
    @Test func anAnswerBeatsRulesAndModel() async throws {
        let person = "“No,” said Mara. They all liked Mara.", unknown = "Nobody spoke of Mara. They had all loved Mara once."
        let models: [(text: String, says: Suggestion?, isAsked: Bool)] = [
            (person, nil, false), (person, .init(names: [.init("Mara", .person)]), false), (person, .init(names: [.init("Mara", .place)]), true),
            (person, .init(notNames: ["Mara"]), true), (unknown, nil, true), (unknown, .init(names: [.init("Mara", .place)]), false),
            (unknown, .init(notNames: ["Mara"]), true),
        ]
        for (text, says, isAsked) in models {
            let project = try Project.story(text), note: Comment = "\(text) \(String(describing: says))"
            let reader = MemoryReader(suggester: says.map { says in Asked { _ in says } }, finder: NameFinder { NameFinderTests.Silent() })
            func read(_ answer: AuthorAnswer?) async -> StoryRecord {
                var project = project, ids = IdentityMaker()
                if let answer { project.keep(answer, ids: &ids) }
                return await reader.read(project, answers: project.authorAnswers).record
            }
            #expect(await read(nil).questions.isEmpty != isAsked, note)
            for kind in [EntityKind.person, .place] {
                let record = await read(.kind("Mara", kind, in: project.world)), one = try #require(record.one("Mara"), note)
                #expect(one.kind == .known(kind) && one.kindJudgement == .author && record.questions.isEmpty, note)
            }
            let none = await read(.notAName("Mara", in: project.world))
            #expect(none.entities.isEmpty && none.questions.isEmpty, note)
        }
    }

    /// The answer was about the short name, and the two disagree about the long one.
    @Test func anAnswerHoldsForEveryNameOfThatPerson() async throws {
        let story = try Project.story("“No,” said Mara Quill. They all liked Mara. “Yes,” said Mara Quill.")
        for says in [Suggestion(names: [.init("Mara Quill", .place)]), Suggestion(notNames: ["Mara Quill"])] {
            var project = story, ids = IdentityMaker()
            let reader = MemoryReader(suggester: Asked { _ in says }, finder: NameFinder { NameFinderTests.Silent() }), note: Comment = "\(says)"
            #expect(await reader.read(project).record.one("Mara Quill")?.kindJudgement.certainty == .question, note)
            project.keep(.kind("Mara", .person, in: project.world), ids: &ids)
            project.keep(.same("Mara", "Mara Quill", in: project.world), ids: &ids)
            let record = await reader.read(project, answers: project.authorAnswers).record, one = try #require(record.one("Mara Quill"), note)
            #expect(one.names.map(\.text).contains("Mara") && one.kind == .known(.person) && one.kindJudgement == .author, note)
            #expect(record.questions.isEmpty, note)
        }
    }

    /// The point of it all: after a rename, a new reading is as sure as before, and undo brings the old answers back.
    @Test func answersHoldAfterARename() async throws {
        var project = try Project.story("Ann Lee sat down.", "Ann slept. Kit saw Ann.")
        var ids = IdentityMaker()
        let baby: ItemID = ids.make()
        project.keep(.same("Ann", "Ann Lee", in: project.world), ids: &ids)
        project.keep(.mention(project.passage("Ann", 2), is: baby), ids: &ids)
        let before = project
        let reader = MemoryReader(suggester: FakeModel(people: ["Ann Lee", "Beth Lee", "Kit"]))
        let first = await reader.read(project, answers: project.authorAnswers)
        #expect(first.record.certainty(of: "Ann", in: first.record.one("Ann Lee")) == .certain)

        var history = ProjectHistory()
        history.record("Rename", before: project)
        // Every "Ann", in the text and in the answers.
        let changes = project.texts.compactMap { place -> Project.NameChange? in
            let text = place.text.string
            let parts = text.ranges(of: "Ann").map { range in
                let low = range.lowerBound.utf16Offset(in: text)
                return Project.NameChange.Part(low..<(low + 3), "Beth")
            }
            return parts.isEmpty ? nil : Project.NameChange(place.place, was: place.text, parts: parts)
        }
        let inTheText = changes.filter { if case .block = $0.place { true } else { false } }
        #expect(inTheText.flatMap(\.parts).count == 3)
        try project.rename(changes)
        #expect(project.authorAnswers == [
            .same("Beth", "Beth Lee", in: project.world), .mention(project.passage("Beth", 2), is: baby),
        ])
        let second = await reader.read(project, answers: project.authorAnswers)
        #expect(second.report.unplacedAnswers == [])
        #expect(second.record.certainty(of: "Beth", in: second.record.one("Beth Lee")) == .certain)
        #expect(second.record.mention(at: project.passage("Beth", 2))?.entity.id == baby)

        let undone = history.undo(&project)
        #expect(undone && project == before)
    }

    @Test func someoneTheMemoryFoundBecomesAnItemWithTheSameIdentity() throws {
        var project = try Project.story("Ann Lee sat down.")
        var ids = IdentityMaker()
        let found: ItemID = ids.make()
        project.keep(.mention(project.passage("Ann Lee"), is: found), ids: &ids)
        try project.addItem("Ann Lee", id: found, foundAs: .person)
        #expect(project.item(found)?.name == "Ann Lee")
        #expect(throws: EditError.identityInUse) { try project.addItem("Ann", id: found) }
        #expect(project.items.count == 1 && project.problems() == [])
    }
}
