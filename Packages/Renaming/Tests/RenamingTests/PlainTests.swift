import Foundation
import ProjectModel
import Renaming
import StoryMemory
import Testing

/// What the author isn't asked about, and what they still are. With the Mac's own tagger, as in the app.
struct PlainTests {
    private func plan(_ text: String, settled: Set<String> = ["Marta", "Marta Vance"]) async throws -> RenamePlan {
        let story = try Story(text, rename: "Marta Vance > Edda Holm; Marta > Edda; Vance > Holm", people: "Marta Vance; Marta = Marta Vance")
        return Renamer().plan(NewName(story.item, story.forms), in: story.project, record: await story.record(), settled: settled)
    }

    private func sure(_ plan: RenamePlan) -> [String] { plan.sure.filter { $0.passage != nil }.map(\.old) }

    @Test("A plain sentence is no question once the name is settled", arguments: [
        "In the morning Marta walked down to the harbour.", "After the war Marta was a nurse.", "With this answer Marta went home.", "At the end of the week Marta left.",
        "“How strange!” cried Marta.", "“My dear Marta, sit down.”", "“Oh, my dear, dear Marta!”", "She knew that Marta had gone.", "It needed all Marta’s patience.",
        "They crossed the river, Marta walked on.", "Marta herself said nothing.", "“No,” said Marta. “My coat is wet.”", "Bo slept. [What Marta said to him]",
    ])
    func plain(_ text: String) async throws {
        let plan = try await plan(text)
        #expect(sure(plan).count == 1, "\(plan.look.map(\.reasons))")
    }

    @Test("A first name with its surname is that person, though the author said nothing yet", arguments: [
        "Marta Vance kept the lamp.", "In the morning Marta Vance walked down to the harbour.", "Bo saw Marta Vance’s coat.", "Bo slept. [Marta Vance comes in here]",
    ])
    func whole(_ text: String) async throws { #expect(try await sure(plan(text, settled: [])).count == 1, "\(text)") }

    @Test("Not where something speaks against it", arguments: [
        "The Marta Vance sailed at noon.", "The ferry Marta Vance was late.", "They boarded the Marta Vance.", "A schooner called Marta Vance lay there.",
        "Another Marta Vance lived in the hills.", "They met old Marta Vance, her grandmother.", "She lived in Marta Vance Street.", "He read Marta Vance: A Life.",
        "The *Marta Vance* leaked at the bow.", "Marta Vance & Sons closed.", "Marta Vance, a ship of ten tons, sank.", "They sailed aboard Marta Vance.",
        "It was signed Mrs. Marta Vance.", "Every Marta Vance in the book was dead.", "He won the Marta Vance Prize.", "Marta Vance the elder spoke.",
        "They read “Marta Vance” on the stern.", "In the ferry Marta Vance slept forty men.", "They bought a boat, the Marta Vance, in spring.", "Port Marta Vance was closed.",
        "It was named for her grandmother, Marta Vance, who died young.", "They had named the child after Marta Vance.", "Marta Vance, her grandmother, had driven it.", "Marta Vance had been her great aunt.", "Marta Vance was her mother.",
        "Marta Vance was built in the spring.", "Bo slept. [the ferry Marta Vance leaves]", "» No ship leaves without the word of Marta Vance.",
    ])
    func against(_ text: String) async throws {
        for settled in [[], ["Marta", "Marta Vance"]] as [Set<String>] { #expect(try await sure(plan(text, settled: settled)).isEmpty, "\(text)") }
    }

    @Test("What stands beside a settled name still counts", arguments: [
        "The ferry Marta left at noon.", "“Another Marta,” said Bo.", "Half the coast is called Marta.", "It was a model Marta.", "In the good Marta lives a doubt.",
        "The dear Marta leaked at the bow.", "They took the train to Marta.", "On the ferry Marta slept forty men.", "The ferry, Marta, was late.", "They lost the ferry, Marta.",
        "He looked again at that Marta.", "In a model Marta lives a doubt.",
    ])
    func beside(_ text: String) async throws { #expect(try await sure(plan(text)).isEmpty, "\(text)") }

    @Test("The title page has the new name as well, and whoever wrote the book is asked about", arguments: [
        ("Marta Vance: a life", "Tom Hale", "Marta Vance: a life", ["Marta Vance", "Marta Vance"], []),
        ("The lamp", "Marta Vance", "The lamp, by Marta Vance", [], ["Marta Vance", "Marta Vance"]),
        // Another Marta wrote it. And a title that is only her name could be that of a place.
        ("Marta", "Marta Hale", "Marta, by Marta Hale", [], ["Marta", "Marta"]),
    ])
    func titlePage(_ title: String, _ author: String, _ page: String, _ sure: [String], _ asked: [String]) async throws {
        var story = try Story("Marta Vance slept.", rename: "Marta Vance > Edda Holm; Marta > Edda; Vance > Holm", people: "Marta Vance; Marta = Marta Vance")
        (story.project.title, story.project.author) = (ExactString(title), ExactString(author))
        for (role, words) in [(SectionRole.titlePage, page), (.dedication, "For Marta Vance.")] {
            let id = try story.project.addSection(role: role, title: "", ids: &story.ids), header = story.project.sections[id]!.header
            try story.project.setSection(ProjectSection(header: header, opening: [TextBlock(id: story.ids.make(), text: ExactString(words))]))
        }
        let plan = Renamer().plan(NewName(story.item, story.forms), in: story.project, record: await story.record(), settled: ["Marta", "Marta Vance"])
        let outside = plan.sure.filter { $0.reasons != [.itsOwnName] && !($0.passage.map { story.project.words(at: $0) == "Marta Vance slept." } ?? false) }
        #expect(outside.map(\.old) == sure && plan.look.map(\.old) == asked, "\(plan.look.map(\.reasons))")
        #expect(plan.look.allSatisfy { $0.reasons.contains(.authorsName) == (author == "Marta Vance") })
        #expect(plan.leftAlone.filter { $0.reasons == [.outsideTheStory] }.count == 1 && plan.leftAlone.filter { $0.reasons == [.partOfAnotherName(nil)] }.count == (author == "Marta Hale" ? 2 : 0))
    }

    @Test("A wife who goes by her husband’s name is asked about, whatever the author said about his", arguments: [[], ["John", "John Vance", "Mr. John Vance"]] as [Set<String>])
    func hisWife(_ settled: Set<String>) async throws {
        let text = "“Sit down,” said Mr. John Vance. John Vance was tired. He sat, and John poured the tea.\nMrs. John Vance smiled. Bo took Mrs. John Vance’s coat. “Yes,” said Mrs. John."
        func plan(_ who: String, _ new: String) async throws -> (name: NewName, plan: RenamePlan) {
            var story = try Story(text, rename: "\(who) > \(new)", people: "John Vance; Mrs. John Vance")
            if !settled.isEmpty { story.project.keep(.onlyOne("John", in: story.project.worlds[0].id), ids: &story.ids) }
            let record = await story.record(), entity = try #require(record.entity(story.item)), name = NewName(for: entity, in: record, to: new)
            return (name, Renamer.withKnownWords.plan(name, in: story.project, record: record, settled: settled))
        }
        let (_, his) = try await plan("John Vance", "Peter Hale"), second = his.look.filter { $0.reasons.contains(.afterTitle) }
        #expect(second.map(\.old) == ["John Vance", "John Vance’s", "John"] && second.map(\.new) == ["Peter Hale", "Peter Hale’s", "Peter"])
        #expect(his.sure.contains { $0.old == "John Vance" && $0.passage != nil } && his.sure.filter { $0.passage != nil }.allSatisfy { !$0.reasons.contains(.afterTitle) })
        // Her new name says nothing about John.
        let (name, hers) = try await plan("Mrs. John Vance", "Mrs. Edda Hale")
        #expect(name.forms.map(\.old).sorted() == ["Mrs. John Vance", "Vance"])
        #expect(!(hers.sure + hers.look).contains { $0.old.hasPrefix("John") } && hers.look.filter { $0.old.hasPrefix("Mrs. John Vance") }.count == 2)
    }

    @Test("What counts as a title in the language of the book counts here too")
    func nurse() async throws {
        let story = try Story("Marta Vance slept. Nurse Vance slept. Nurse Marta left.", rename: "Marta Vance > Edda Holm; Marta > Edda; Vance > Holm")
        let plan = await story.plan()
        #expect(plan.look.filter { $0.reasons.contains(.afterTitle) }.map(\.old) == ["Vance", "Nurse Marta"])
    }

    /// Somebody who speaks again and again, as in any book.
    private let book = (1...8).map { "“That is \($0),” said Marta. Bo looked up." }.joined(separator: "\n") + "\n"

    @Test("When she is somebody all through the book, a letter from Marta is from her", arguments: [
        "A letter came from Marta.", "He sat down near Marta.", "They left Marta to walk by herself.", "She went back to Marta.",
    ])
    func somebody(_ text: String) async throws { #expect(try await sure(plan(book + text)).count == 9, "\(text)") }

    @Test("What is felt in her makes no town of her", arguments: [
        "Her disappointment in Marta did not last. A letter came from Marta.", "The journey was new to Marta. A letter came from Marta.", "Bo had lost his faith in Marta. A letter came from Marta.",
    ])
    func felt(_ text: String) async throws { #expect(try await sure(plan(book + text)).count >= 9, "\(text)") }

    @Test("But not if there is a town or a ship by that name too", arguments: [
        "They lived in Marta. A letter came from Marta.", "They sailed the Marta. They left Marta at dawn.", "The streets of Marta were wet. They went back to Marta.",
        "The road went through Marta. The next town from Marta was far.", "The ferry Marta was late. She went back to Marta.", "They took the train to Marta. They left Marta at dawn.",
    ])
    func both(_ text: String) async throws { #expect(try await sure(plan(book + text)).count == 8, "\(text)") }
}

extension Project {
    /// The whole paragraph these words are in.
    fileprivate func words(at passage: Passage) -> String? { self.passage(in: passage.block, 0..<Int.max)?.quote.string }
}
