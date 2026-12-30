import Foundation
import ProjectModel
import Renaming
import StoryMemory
import Testing

struct RenameTests {
    private let names = "Marta Vance > Edda Holm; Marta > Edda; Vance > Holm"
    private let settled = "Marta Vance; Marta"

    /// The new words of every entry that is sure in the text, in order.
    private func sure(_ text: String, _ rename: String? = nil, people: String = "", only: String? = nil) async throws -> [String] {
        let story = try Story(text, rename: rename ?? names, people: people, only: only ?? settled)
        return await story.plan().sure.filter { $0.passage != nil }.compactMap(\.new)
    }

    private func reasons(_ text: String, _ rename: String? = nil, people: String = "", only: String? = nil) async throws -> [RenamePlan.Reason] {
        let story = try Story(text, rename: rename ?? names, people: people, only: only ?? settled)
        let plan = await story.plan()
        #expect(plan.sure.allSatisfy { $0.passage == nil }, "\(text)")
        return (plan.look + plan.leftAlone).filter { $0.passage != nil }.flatMap(\.reasons)
    }

    // MARK: The other names

    @Test("The other forms are suggested from the new full name, and nicknames are kept")
    func suggestedForms() async throws {
        let story = try Story("Marta Vance sat. Marta slept.", rename: names)
        var entity = try #require(await story.record().entity(story.item))
        entity.names += ["Mrs. Vance", "Marta", "Tilly"].map { FoundName($0, .author) }
        let forms = Dictionary(NewName(for: entity, to: "Edda van Holm").forms.map { ($0.old, $0) }, uniquingKeysWith: { first, _ in first })
        #expect(forms["Marta Vance"]?.new == "Edda van Holm")
        #expect(forms["Marta"]?.new == "Edda" && forms["Vance"]?.new == "van Holm")
        #expect(forms["Mrs. Vance"]?.new == "Mrs. van Holm")
        #expect(forms["Tilly"]?.role == .other && forms["Tilly"]?.new == nil)
        // One new word says nothing about the surname.
        #expect(NewName(for: entity, to: "Edda").forms.first { $0.old == "Vance" }?.new == nil)
    }

    // MARK: What becomes of the words

    @Test("Possessives, capitals and the kind of apostrophe are kept")
    func newWords() async throws {
        #expect(try await sure("Then Marta’s hat fell, and Marta's coat.") == ["Edda’s", "Edda's"])
        // The memory only takes capitals as likely, so the author is asked.
        let sign = await (try Story("The sign said MARTA VANCE, in red.", rename: names, only: settled)).plan()
        #expect(sign.look.filter { $0.passage != nil }.map(\.new) == ["EDDA HOLM"])
        #expect(try await sure("I saw James’ hat. I saw James's coat.", "James > Vera", only: "James") == ["Vera’s", "Vera's"])
    }

    @Test("What only the author can say is never sure", arguments: [
        "They sold the Marta in May.", "It was a Marta sort of day.", "They sailed aboard Marta at dawn.", "She ate Marta soup.",
        "They walked to Marta Point.", "It was very Marta-like of him.", "The Vances came.", "She read *Marta* again.",
        "He hummed “Marta” all day.", "It was signed M. Vance.", "He asked for Mrs. Vance.", "He wrote to @Marta there.",
        "The ferry, Marta, was late.", "Marta, a ship of ten tons, sank.", "Marta (the horse) ran.", "His sister, another Marta, wept.", "Marta the elder spoke.",
        "Marta 2 was better.", "Marta Vance, Jr., came.", "Marta & Sons closed.", "He read Marta: A Life.", "They lived in Marta.", "Then old Marta died.",
    ])
    func neverSure(_ text: String) async throws {
        #expect(try await !reasons(text, only: "Marta Vance; Marta; Vance").isEmpty)
    }

    @Test("A surname with a title is never passed over, though the memory takes it for someone else")
    func titleAndSurname() async throws {
        let story = try Story("“Miss Vance,” he said. Marta sat.", rename: names, people: "Marta Vance; Marta; Miss Vance", only: settled)
        #expect(await story.plan().look.contains { $0.new?.hasSuffix("Holm") ?? false })
    }

    @Test("Other words are left alone, with the reason")
    func leftAlone() async throws {
        let rename = "Rose Hale > Agnes Orme; Rose > Agnes"
        #expect(try await reasons("The Rosemary grew.", rename, only: "Rose") == [.insideAnotherWord])
        #expect(try await reasons("Then she rose again.", rename, only: "Rose") == [.withoutCapital])
        #expect(try await reasons("It was 5 May then.", "May > June", only: "May") == [.date])
        #expect(try await reasons("Then Tilly slept.", "Marta > Edda; Tilly > ", only: "Tilly") == [.kept])
    }

    @Test("Someone else with the same name is never sure, until the author points at the words")
    func twoWithOneName() async throws {
        var story = try Story("Marta slept.\nThen Marta woke.", rename: "Marta > Edda")
        let first = try #require(story.project.texts.first { $0.text.string == "Marta slept." }), second = try #require(story.project.texts.first { $0.text.string == "Then Marta woke." })
        guard case .block(let one) = first.place, case .block(let two) = second.place else { return }
        let other = story.project.addItem("Marta", foundAs: .person, ids: &story.ids)
        story.project.keep(.mention(Passage(block: two, range: 5..<10, quote: "Marta"), is: other), ids: &story.ids)
        var plan = await story.plan()
        #expect(plan.sure.allSatisfy { $0.passage == nil })
        #expect(plan.leftAlone.contains { $0.place == second.place && $0.reasons == [.someoneElse(other)] })
        story.project.keep(.mention(Passage(block: one, range: 0..<5, quote: "Marta"), is: story.item), ids: &story.ids)
        plan = await story.plan()
        #expect(plan.sure.compactMap(\.passage) == [Passage(block: one, range: 0..<5, quote: "Marta")])
    }

    @Test("Without the author's answers nothing in the text is sure")
    func onlyTheAuthor() async throws {
        #expect(try await sure("Marta Vance sat. Marta slept.", only: "").isEmpty)
    }

    @Test("Where names take endings nothing is sure, and changed forms have no new words", arguments: ["ro", "de", "ru", "xx"] as [LanguageTag])
    func endings(_ language: LanguageTag) async throws {
        let story = try Story("Marta a venit. Cartea Martei era aici.", rename: "Marta > Edda", only: "Marta", language: language)
        let plan = await story.plan(), inText = plan.look.filter { $0.passage != nil }
        #expect(plan.sure.allSatisfy { $0.passage == nil })
        #expect(inText.first { $0.old == "Marta" }?.new == "Edda")
        #expect(inText.first { $0.old == "Martei" }.map { $0.new == nil && $0.reasons == [.mayHaveAnEnding] } == true)
    }

    // MARK: Applying

    @Test("Italics, line breaks and footnotes stay, and there and back is the same project")
    func thereAndBack() async throws {
        let text = "Then *Marta Vance* came.^\n^ See Marta there.\nMarta\\\nVance slept, and Mar*ta* woke."
        let story = try Story(text, rename: names, only: settled)
        let plan = await story.plan(), before = story.project
        var project = before
        try plan.apply(plan.sure + plan.look.filter { !$0.reasons.contains(.marksInside) }, to: &project)
        #expect(project.words.contains("Then Edda Holm came.") && project.words.contains("See Edda there.") && project.words.contains("Edda\u{2028}Holm slept"))
        let blocks = project.sections.values.flatMap(\.blocks)
        #expect(blocks.flatMap(\.inlines).contains(.text("Edda Holm", Marks(styles: [.emphasis]))))
        let back = NewName(story.item, story.forms.map { NameForm($0.role, $0.new!, to: $0.old) })
        let returning = Renamer().plan(back, in: project, record: await story.record(of: project, adding: [.init("Edda Holm", .person), .init("Edda", .person)]))
        try returning.apply(returning.sure + returning.look, to: &project)
        #expect(project == before)
    }

    @Test("A plan for a text that has changed changes nothing")
    func changedProject() async throws {
        let story = try Story("Then Marta came.", rename: names, only: settled), plan = await story.plan()
        var project = story.project
        project.title = "Another title"
        let changed = project
        #expect(throws: RenamePlan.Failure.projectChanged) { try plan.apply(plan.sure, to: &project) }
        #expect(project == changed)
    }

    @Test("The author's own words are used where they wrote others")
    func ownWords() async throws {
        let story = try Story("The Vances came.", rename: names, only: settled), plan = await story.plan()
        var entry = try #require(plan.look.first { $0.old == "Vances" }), project = story.project
        #expect(entry.new == "Holms")
        entry.new = "Holm sisters"
        try plan.apply([entry], to: &project)
        #expect(project.words.contains("The Holm sisters came."))
    }

    // MARK: Nearby

    @Test("What a new name breaks is listed, and never changed")
    func nearby() async throws {
        let story = try Story(
            "It was a Marta day.\nMarta has five letters.\nAda, Marta and Nell came.\nThey wrote M. V. I saw it.\nThen Zoë came.\nSpell it M-A-R-T-A. I can.",
            rename: "Marta Vance > Zoe Holm; Marta > Zoe", people: "Marta Vance; Marta = Marta Vance; Zoë; Nell", only: settled
        )
        let found = await story.plan().nearby
        #expect(Set(found.map(\.kind)).isSuperset(of: [.letters, .order, .initials, .spelledOut]))
        #expect(!found.contains { $0.kind == .article })
        #expect(found.contains { if case .similarName = $0.kind { true } else { false } })
        let vowel = try Story("It was a Marta day.", rename: names, only: settled)
        #expect(await vowel.plan().nearby.map(\.kind).contains(.article))
    }

    // MARK: Random projects

    @Test("Nothing outside the plan changes, and back again is the same project", arguments: 1...40 as ClosedRange<UInt64>)
    func randomProjects(_ seed: UInt64) async throws {
        var dice = Dice(seed: seed)
        let pieces = ["Marta", "Marta Vance", "Marta's", "MARTA", "Rosemary", "the Vances", "Bo Vance", "*Marta*", "a boat", "ran", "and", "“Marta,”", "Martha",
                      "under 5 May.", "Mrs. Vance", "\u{1F600}", "é", "marta", "M. V.", "Marta\\\nVance", "slept.", "Then", "Mar*ta*"]
        var text = "# Of Marta"
        for _ in 0..<Int.random(in: 2...6, using: &dice) {
            text += "\n" + (0..<Int.random(in: 2...14, using: &dice)).map { _ in pieces.randomElement(using: &dice)! }.joined(separator: " ")
            if Bool.random(using: &dice) { text += "^\n^ For Marta, see " + pieces.randomElement(using: &dice)! }
        }
        let story = try Story(text, rename: names, people: "Marta Vance; Marta = Marta Vance; Bo Vance; Martha", only: settled)
        let plan = await story.plan(), before = story.project
        let entries = (plan.sure + plan.look).filter { $0.new != nil && Bool.random(using: &dice) }
        var project = before
        try plan.apply(entries, to: &project)

        // Every text is the old one with the ticked words put in, and nothing else.
        let after = Dictionary(uniqueKeysWithValues: project.texts.map { ($0.place, $0.text.string) })
        for text in before.texts {
            var units = Array(text.text.string.utf16)
            for entry in entries.filter({ $0.place == text.place }).sorted(by: { $0.range.lowerBound > $1.range.lowerBound }) {
                units.replaceSubrange(entry.range, with: entry.new!.utf16)
            }
            #expect(after[text.place] == String(decoding: units, as: UTF16.self))
        }
        #expect(project.problems().isEmpty && project.texts.count == before.texts.count)

        // Back again, by the places the words went to. Only marks that end inside a word can't return.
        guard !entries.contains(where: { $0.reasons.contains(.marksInside) }) else { return }
        var changes: [Project.NameChange] = []
        for text in project.texts {
            var growth = 0, parts: [Project.NameChange.Part] = []
            for entry in entries.filter({ $0.place == text.place }).sorted(by: { $0.range.lowerBound < $1.range.lowerBound }) {
                // Word by word, as the plan did, so each keeps its own marks.
                let olds = Words.read(entry.old), news = Words.read(entry.new!), start = entry.range.lowerBound + growth
                if olds.count == news.count {
                    for (old, new) in zip(olds, news) where old.key != new.key {
                        parts.append(.init(start + new.range.lowerBound..<start + new.range.upperBound, ExactString(entry.old.words(at: old.range))))
                    }
                } else { parts.append(.init(start..<start + entry.new!.utf16.count, ExactString(entry.old))) }
                growth += entry.new!.utf16.count - entry.range.count
            }
            if !parts.isEmpty { changes.append(.init(text.place, was: text.text, parts: parts)) }
        }
        try project.rename(changes)
        #expect(project == before)
    }
}
