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
        let forms = Dictionary(NewName(for: entity, in: StoryRecord(), to: "Edda van Holm").forms.map { ($0.old, $0) }, uniquingKeysWith: { first, _ in first })
        #expect(forms["Marta Vance"]?.new == "Edda van Holm")
        #expect(forms["Marta"]?.new == "Edda" && forms["Vance"]?.new == "van Holm")
        #expect(forms["Mrs. Vance"]?.new == "Mrs. van Holm")
        #expect(forms["Tilly"]?.role == .other && forms["Tilly"]?.new == nil)
        // One new word says nothing about the surname.
        #expect(NewName(for: entity, in: StoryRecord(), to: "Edda").forms.first { $0.old == "Vance" }?.new == nil)
    }

    @Test("A name of unknown kind is found and renamed whole, and nobody guesses at a first name")
    func unknownKind() async throws {
        let story = try Story("They spoke of Corrin Vale. Then Corrin Vale was gone.", rename: names)
        let record = await story.record(adding: [.init("Corrin Vale", as: .unknown)])
        let entity = try #require(record.entities.first { $0.label == "Corrin Vale" })
        #expect(entity.kind == .unknown)
        let name = NewName(for: entity, in: StoryRecord(), to: "Edda Holm")
        #expect(name.forms == [NameForm(.full, "Corrin Vale", to: "Edda Holm")])
        let plan = Renamer.withKnownWords.plan(name, in: story.project, record: record)
        #expect((plan.sure + plan.look).map(\.new) == ["Edda Holm", "Edda Holm"])
    }

    // MARK: What becomes of the words

    /// The page shows MARTA. The book says "Marta", so it is a name like any other.
    @Test("The names above the lines of a script are renamed as they were typed, also in a novel", arguments: [FormID.screenplay, .novel])
    func inAScript(_ form: FormID) async throws {
        var story = try Story("Marta Vance waits.\nMarta\nI said no.\nMarta (V.O.)\nNever.", rename: names, only: settled, form: form)
        let kinds: [BlockKind] = [.action, .cue, .dialogue, .cue, .dialogue]
        for id in story.project.outline.all {
            var section = try #require(story.project.sections[id])
            let old = section.blocks
            #expect(old.count == kinds.count)
            section = ProjectSection(header: section.header, opening: zip(old, kinds).map { TextBlock(id: $0.id, kind: $1, text: ExactString($0.plainText)) })
            try story.project.setSection(section)
        }
        let plan = await story.plan()
        #expect(plan.sure.filter { $0.passage != nil }.map(\.new) == ["Edda Holm", "Edda", "Edda"])
    }

    /// The page shows MARTA, so nobody would see that one of them was left out.
    @Test("A name typed without capitals is asked about where the page shows it in capitals", arguments: ["marta", "marta vance", "Marta vance", "marta (v.o.)"])
    func withoutCapitals(_ cue: String) async throws {
        var story = try Story("Marta Vance waits. Marta waits.\n\(cue)\nI said marta.", rename: names, people: "Marta Vance; Marta", only: settled, form: .screenplay)
        var section = try #require(story.project.sections[story.project.outline.all[0]])
        section = ProjectSection(header: section.header, opening: zip(section.blocks, [BlockKind.action, .cue, .dialogue]).map { TextBlock(id: $0.id, kind: $1, text: ExactString($0.plainText)) })
        try story.project.setSection(section)
        let plan = await story.plan(), above = (plan.sure + plan.look).filter { $0.place == .block(section.blocks[1].id) }
        #expect(!above.isEmpty && above.allSatisfy { $0.new?.lowercased().hasPrefix("edda") ?? false }, "\(above)")
        #expect(!(plan.sure + plan.look).contains { $0.place == .block(section.blocks[2].id) })
    }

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

    @Test("A name that is also a place or in a saying is never sure, until the author points at the words", arguments: [
        ("Paris left Paris. He missed Paris, and Paris missed him.", "Paris"), ("Virginia went to Virginia.", "Virginia"),
        ("Jack of all trades, they called Jack.", "Jack"), ("Then Sydney, who was tired, slept.", "Sydney"), ("Marta is a small village.", "Marta"),
        ("They left Marta at dawn.", "Marta"), ("She went back to Marta.", "Marta"), ("A letter came from Marta.", "Marta"), ("Marta, Texas, is hot.", "Marta"),
        ("Florence was hot. She loved Florence in spring.", "Florence"), ("The streets of Chelsea were wet.", "Chelsea"), ("They crossed Devon by train.", "Devon"),
        ("They asked every Tom, Dick and Harry.", "Harry"),
    ])
    func placesAndSayings(_ text: String, _ name: String) async throws {
        var story = try Story(text, rename: "\(name) > Hector", only: name)
        let plan = await story.plan(), entries = plan.look.filter { $0.passage != nil }
        #expect(plan.sure.allSatisfy { $0.passage == nil } && !entries.isEmpty && entries.allSatisfy { $0.new == "Hector" }, "\(text)")
        let first = try #require(entries.first?.passage)
        story.project.keep(.mention(first, is: story.item), ids: &story.ids)
        #expect(await story.plan().sure.compactMap(\.passage) == [first])
    }

    @Test("A name at the end of a phrase with an article is never sure", arguments: [
        "a good", "the last true", "another young", "every good", "the tired", "a model", "no", "a good, honest", "a very good", "one good", "a truly God-fearing", "a born-again",
    ])
    func nounPhrases(_ phrase: String) async throws {
        let story = try Story("Christian was \(phrase) Christian.", rename: "Christian > Anton", only: "Christian")
        let plan = await story.plan()
        #expect(plan.sure.compactMap(\.passage?.range) == [0..<9])
        #expect(plan.look.compactMap(\.passage).count == 1)
    }

    @Test("An article earlier in the sentence doesn't matter", arguments: ["The boy saw Christian.", "The letter frightened Christian badly.", "The others asked Christian."])
    func articleElsewhere(_ text: String) async throws {
        #expect(try await sure(text, "Christian > Anton", only: "Christian") == ["Anton"])
    }

    @Test("Without word data for the language nothing in the text is sure, until the author points at the words", arguments: [
        "Paris left Paris.", "Then Paris slept.", "Every good Paris is late.",
    ])
    func noWordData(_ text: String) async throws {
        var story = try Story("# About Paris\n" + text, rename: "Paris > Hector", only: "Paris")
        let without = Renamer(tagger: { NoWords() }), plan = await story.plan(without)
        #expect(plan.sure.allSatisfy { if case .itemName = $0.place { true } else if case .decisionName = $0.place { true } else { false } })
        #expect(!plan.look.isEmpty && plan.look.allSatisfy { $0.reasons.contains(.noWordData("en")) && $0.new == "Hector" })
        let first = try #require(plan.look.compactMap(\.passage).first)
        story.project.keep(.mention(first, is: story.item), ids: &story.ids)
        #expect(await story.plan(without).sure.compactMap(\.passage) == [first])
    }

    @Test("With word data a plain mention is sure, and a language nobody has checked has none")
    func wordData() async throws {
        let story = try Story("Then Tom slept.", rename: "Tom > Otis", only: "Tom")
        #expect(await story.plan().sure.compactMap(\.passage).count == 1)
        var unchecked = RenameLanguage.english
        unchecked.knownAnswers = []
        let plan = await story.plan(Renamer(languages: [unchecked], tagger: { KnownWords() }))
        #expect(plan.look.contains { $0.reasons == [.noWordData("en")] } && plan.sure.allSatisfy { $0.passage == nil })
    }

    @Test("Possessives and people who are spoken to stay sure beside words for places")
    func notAPlace() async throws {
        #expect(try await sure("It was in Tom's room. He gave it to Tom.", "Tom > Otis", only: "Tom") == ["Otis's", "Otis"])
    }

    @Test("The right person is never left alone for a guess of the memory")
    func neverPassedOver() async throws {
        func look(_ text: String, _ rename: String, people: String = "", only: String) async throws -> [String?] {
            let plan = await (try Story(text, rename: rename, people: people, only: only)).plan()
            #expect(plan.sure.allSatisfy { $0.passage == nil }, "\(text)")
            return plan.look.filter { $0.passage != nil }.map(\.new)
        }
        let all = settled + "; Vance"
        #expect(try await look("Aunt Marta poured the tea.", names, only: all) == ["Aunt Edda"])
        #expect(try await look("Captain Stone hit the stone.", "Stone > Reed", only: "Stone") == ["Captain Reed"])
        #expect(try await look("Mr. Vance, her father, came in. Vance sat.", names, only: all) == ["Holm", "Holm"])
        #expect(try await look("Then Tilly Vance came.", names, people: "Marta Vance; Tilly Vance", only: "") == ["Holm"])
    }

    @Test("A longer name is left alone once the author has a card for it")
    func cards() async throws {
        var story = try Story("Then Bo Vance came.", rename: names, people: "Marta Vance; Bo Vance")
        #expect(await story.plan().look.contains { $0.old == "Vance" })
        let bo = story.project.addItem("Bo Vance", foundAs: .person, ids: &story.ids)
        #expect(await story.plan().leftAlone.contains { $0.old == "Vance" && $0.reasons == [.partOfAnotherName(bo)] })
    }

    @Test("A long paragraph is read to its end")
    func longParagraph() async throws {
        let text = String(repeating: "He walked along the river and said nothing to anybody about it, because nobody had asked. ", count: 60)
        #expect(try await sure(text + "Then Marta happening to look up, Marta slept.").count > 0)
    }

    @Test("A name nobody asked about is put to the author, without new words")
    func notAsked() async throws {
        let story = try Story("Then Marta slept.", rename: "Marta Vance > Edda Holm", people: "Marta Vance; Marta = Marta Vance", only: settled)
        var project = story.project
        try project.updateItem(story.item) { $0.otherNames = [.init("Marta")] }
        let plan = Renamer.withKnownWords.plan(NewName(story.item, story.forms), in: project, record: await story.record(of: project))
        #expect(plan.look.contains { $0.old == "Marta" && $0.new == nil && $0.reasons == [.notAsked] })
    }

    @Test("A surname with a title is never passed over, though the memory takes it for someone else")
    func titleAndSurname() async throws {
        let story = try Story("“Miss Vance,” he said. Marta sat.", rename: names, people: "Marta Vance; Marta; Miss Vance", only: settled)
        #expect(await story.plan().look.contains { $0.new?.hasSuffix("Holm") ?? false })
    }

    @Test("Where the memory has them, a date is asked about too")
    func maybeADate() async throws {
        let story = try Story("It was 5 May then.", rename: "May > June", only: "May"), plan = await story.plan()
        #expect(plan.look.count == 1 && plan.look.allSatisfy { $0.reasons.first == .date && $0.new == "June" })
    }

    @Test("Other words are left alone, with the reason")
    func leftAlone() async throws {
        let rename = "Rose Hale > Agnes Orme; Rose > Agnes"
        #expect(try await reasons("The Rosemary grew.", rename, only: "Rose") == [.insideAnotherWord])
        #expect(try await reasons("Then she rose again.", rename, only: "Rose") == [.withoutCapital])
        #expect(try await reasons("It was 5 May then. It was 6 May when they met.", "Marta > Edda; May > June", people: "Marta", only: "Marta") == [.date, .date])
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

    @Test("Without the author's answers only the whole name is sure")
    func onlyTheAuthor() async throws {
        #expect(try await sure("Marta Vance sat. Marta slept.", people: "Marta Vance; Marta = Marta Vance", only: "") == ["Edda Holm"])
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
        let returning = Renamer.withKnownWords.plan(back, in: project, record: await story.record(of: project, adding: [.init("Edda Holm", .person), .init("Edda", .person)]))
        try returning.apply(returning.sure + returning.look, to: &project)
        #expect(project == before)
    }

    @Test("The author's own notes are a group of their own, also on the pinboard. What others wrote there never changes")
    func ownNotes() async throws {
        var story = try Story("# One\n## The quay\n~ Marta was here.\nMarta slept.", rename: names, only: settled)
        let at = PinPlace(x: 0, y: 0), link = Pin.Content.link(address: "https://marta.example", title: "Marta"), clipping = Pin.Content.clipping("Marta Vance was seen.", source: "Marta")
        let note = story.project.addPin(.note("Marta Vance has the key. Who is with Marta?"), at: at, ids: &story.ids)
        for other in [link, clipping] { _ = story.project.addPin(other, at: at, ids: &story.ids) }
        let plan = await story.plan()
        #expect(plan.ownNotes.map(\.old) == ["Marta", "Marta Vance", "Marta"])
        #expect(plan.ownNotes.allSatisfy { $0.new != nil && $0.place.isNote }, "\(plan.ownNotes)")
        #expect((plan.sure + plan.look + plan.leftAlone).allSatisfy { !$0.place.isNote })
        var project = story.project
        try plan.apply(plan.sure + plan.ownNotes, to: &project)
        #expect(project.board?.pin(note)?.shows == .note("Edda Holm has the key. Who is with Edda?"))
        #expect(project.board?.pins.dropFirst().map(\.shows) == [link, clipping])
        var untouched = story.project
        try plan.apply(plan.sure, to: &untouched)
        #expect(untouched.board == story.project.board)
    }

    @Test("A label is the author's own word like a note, also with only a part of the name, and what speaks against it is asked")
    func labels() async throws {
        var story = try Story("Marta slept.", rename: names, only: settled)
        let ids = ["Marta’s week", "Marta Vance, again", "Rosemary", "The Marta"].map { story.project.addLabel(name: ExactString($0), color: .palette("sky"), ids: &story.ids) }
        let plan = await story.plan()
        #expect(plan.ownNotes.map(\.place) == ids.prefix(2).map(TextPlace.labelName) && plan.ownNotes.map(\.new) == ["Edda’s", "Edda Holm"])
        #expect(plan.look.map(\.place) == [.labelName(ids[3])])
        func labels(after entries: [RenamePlan.Entry]) throws -> [String] {
            var project = story.project
            try plan.apply(entries, to: &project)
            return project.labels.filter { ids.contains($0.id) }.map(\.name.string)
        }
        #expect(try labels(after: plan.sure + plan.ownNotes) == ["Edda’s week", "Edda Holm, again", "Rosemary", "The Marta"])
        #expect(try labels(after: plan.sure + plan.ownNotes.dropFirst()) == ["Marta’s week", "Edda Holm, again", "Rosemary", "The Marta"])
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
        let letter = try Story("“Marta,” she said, “with an a.”", rename: names, only: settled)
        #expect(await letter.plan().nearby.contains { $0.kind == .letters && $0.words == "an a" })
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
