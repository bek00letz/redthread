import Foundation
import LanguageModels
import NaturalLanguage
import PracticeStories
import ProjectModel
@testable import StoryMemory
import Synchronization
import Testing

/// Finding names by plain rules, alone and before a model. The tagger here is a small list, so the result is the same on any Mac.
@Suite struct NameFinderTests {
    /// Knows a few names and nothing about classes of words.
    final class Listed: WordTagger {
        let people: Set<String>, places: Set<String>
        init(_ people: Set<String>, _ places: Set<String>) { (self.people, self.places) = (people, places) }

        func tag(at position: Int, in text: String, _ scheme: NLTagScheme, language: String) -> NLTag? {
            guard scheme == .nameType else { return nil }
            let known = KnownWord.names.values.joined().filter { $0.sentence == text }
            let start = String.Index(utf16Offset: position, in: text), word = String(text[start...].prefix { $0.isLetter })
            if let answer = known.first(where: { $0.word == word }) { return answer.tag }
            return people.contains(word) ? .personalName : places.contains(word) ? .placeName : .otherWord
        }
    }

    /// Says nothing at all, like a Mac without word data.
    final class Silent: WordTagger {
        func tag(at position: Int, in text: String, _ scheme: NLTagScheme, language: String) -> NLTag? { nil }
    }

    private static let silent = NameFinder { Silent() }

    private func read(_ text: String..., language: LanguageTag = "en", people: Set<String> = [], places: Set<String> = []) async throws -> Reading {
        let finder = people.isEmpty && places.isEmpty ? Self.silent : NameFinder { Listed(people, places) }
        return await MemoryReader(suggester: nil, finder: finder).read(try PracticeStory(name: "test", chapters: text, language: language).project)
    }

    /// Names by what the record says they are. Asked about are those whose kind is unknown.
    private func found(_ reading: Reading) -> (people: Set<String>, places: Set<String>, asked: Set<String>) {
        var (people, places, asked): (Set<String>, Set<String>, Set<String>) = ([], [], [])
        for entity in reading.record.entities {
            let names = entity.names.map(\.text)
            switch entity.kind {
            case .known(.person): people.formUnion(names)
            case .known(.place): places.formUnion(names)
            case .unknown: asked.formUnion(names)
            }
        }
        return (people, places, asked)
    }

    @Test func theFirstWordOfASentenceIsNoNameByItself() async throws {
        let names = found(try await read("Gravel cracked. Rain fell on the roof. Nobody spoke. “Listen,” said Mara. “Rubbish. Doors open.” Mara left."))
        #expect(names.people == ["Mara"] && names.places.isEmpty && names.asked.isEmpty)
    }

    @Test func whoSpeaksIsAPerson() async throws {
        let names = found(try await read("“No,” said Tobin. “Yes,” Ysmay whispered. “Come on, Pell.” Then Pell laughed."))
        #expect(names.people.isSuperset(of: ["Tobin", "Ysmay", "Pell"]))
    }

    @Test func titlesShowPeopleAndAreNotPeople() async throws {
        let names = found(try await read("They sent for Dr. Thole. Mrs. Lee waited with the Colonel. “Yes, Captain,” he said. The Colonel sat down. Later Thole came."))
        #expect(names.people.contains { $0.hasSuffix("Thole") } && names.people.contains("Mrs. Lee"))
        #expect(!names.people.union(names.asked).union(names.places).contains { $0.hasSuffix("Colonel") || $0 == "Captain" })
    }

    @Test func aPossessiveEndingIsNotPartOfANameButOneInsideIs() async throws {
        let reading = try await read("They found Mara’s coat in Tanner’s Row. She had left Tanner's Row at noon, and Mara was cold.")
        let names = found(reading)
        #expect(names.people.union(names.asked) == ["Mara"])
        #expect(reading.record.entities.first { $0.label.hasPrefix("Tanner") }?.mentions.map(\.passage.quote.string) == ["Tanner’s Row", "Tanner's Row"])
    }

    @Test func namesThatAreAlsoWords() async throws {
        let names = found(try await read(
            "She felt joy, and then hope. A rose lay on the step. “Go home,” said Joy. He saw Joy smile at Rose. “No,” Rose said. Hope was all they had."
        ))
        #expect(names.people.isSuperset(of: ["Joy", "Rose"]))
        #expect(!names.people.union(names.asked).contains("Hope"))
    }

    @Test func datesPeoplesAndFeastsAreNobody() async throws {
        let names = found(try await read(
            "On Monday the French came. In June Kitty was ill. By Christmas an English doctor said Monday was too late. The Germans left in March, and in March Kitty slept."
        ))
        #expect(names.people.union(names.asked) == ["Kitty"] && names.places.isEmpty)
    }

    @Test func aBoatIsNotSaidToBeAPerson() async throws {
        let names = found(try await read("They took the Marta out at dawn. The Marta leaked. By noon the Marta was gone."))
        #expect(!names.people.contains("Marta") && !names.places.contains("Marta"))
    }

    @Test func aFamilyIsNotOneMorePerson() async throws {
        let names = found(try await read("“Well,” said Fenn. The Fenns had always lived there. Nobody liked the Fenns, and Fenn knew it."))
        #expect(names.people == ["Fenn"] && names.asked.isEmpty)
    }

    @Test func aWordWithANumberIsALabel() async throws {
        let names = found(try await read("She slept in Room 12. They met in Room 1812, and she took Flight 7 home. He lived in Vell 9 years, and she lived in Vell."))
        #expect(names.people.isEmpty && names.places.union(names.asked) == ["Vell"])
    }

    @Test func headingsAndSignsNameNobody() async throws {
        let names = found(try await read("The Long Way Home\n\nNO ENTRY BY ORDER OF THE HARBOUR BOARD\n\nIt rained. They walked on."))
        #expect(names.people.isEmpty && names.places.isEmpty && names.asked.isEmpty)
    }

    @Test func placesByTheirWordsAndByWhatStandsBefore() async throws {
        let names = found(try await read("They lived in Vell. Nobody in Vell slept. The bus stopped at Sallow Road, near Port Ansel. He looked at Mara, and Mara looked away."))
        #expect(names.places.isSuperset(of: ["Vell", "Sallow Road", "Port Ansel"]) && !names.places.contains("Mara"))
    }

    @Test func aScriptNamesWhoSpeaksAndWhere() async throws {
        let names = found(try await read("INT. LARKHOUSE - NIGHT\n\nMARA (O.S.)\n\nWho left the light on?\n\nTOBIN\n\nNobody did.\n\nCUT TO:\n\nEXT. QUAY - DAY\n\nMARA\n\nThere it is again."))
        #expect(names.people.isSuperset(of: ["Mara"]) && !names.people.union(names.asked).contains { $0.lowercased().contains("cut") || $0.lowercased() == "night" })
        #expect(names.people.union(names.places).allSatisfy { $0 != "Quay Day" })
    }

    @Test func whatIsNotShownIsAskedAndNeverGuessed() async throws {
        // Seen more than once, and nothing tells whether it is somebody or somewhere.
        let reading = try await read("Nobody spoke of Corrin. They had all loved Corrin once.")
        let one = try #require(reading.record.one("Corrin"))
        #expect(one.kind == .unknown && one.mentions.count == 2)
        #expect(one.kindJudgement.certainty == .question && one.kindJudgement.reasons.contains(.kindUnknown))
        #expect(reading.record.questions.contains { $0.subject == .kind(one.id) })
        #expect(reading.record.certainties.allSatisfy { $0 < .certain })
        // The author says it once.
        let project = try PracticeStory(name: "test", chapters: ["Nobody spoke of Corrin. They had all loved Corrin once."]).project
        let settled = await MemoryReader(suggester: nil, finder: Self.silent).read(project, answers: [.notAName("Corrin", in: project.world)])
        #expect(settled.record.one("Corrin") == nil && settled.record.questions.isEmpty)
    }

    @Test func aWordSeenOnceIsPassedOverAndSaidSo() async throws {
        let reading = try await read("They had heard of Corrin. It rained.")
        #expect(reading.record.entities.isEmpty && reading.report.passedOver == ["Corrin"])
    }

    @Test func germanNounsAreNotNames() async throws {
        let text = "Der Regen fiel auf das Dach. „Der Zug kommt“, sagte Tilde. Der Kaffee war kalt, das Brot hart, und die Angst saß mit am Tisch. Tilde nahm den Kaffee. Der Regen hörte auf."
        let names = found(try await read(text, language: "de"))
        #expect(names.people == ["Tilde"] && names.places.isEmpty && names.asked.isEmpty)
    }

    @Test func aLanguageWithoutRulesOfItsOwnFindsLittle() async throws {
        let names = found(try await read("Dziewczyna otworzyła okno. Potem Zofia usiadła. Nikt nie widział, jak Zofia płacze.", language: "pl"))
        #expect(names.people.isEmpty && names.asked == ["Zofia"])
    }

    // MARK: Beside a model

    private static let page = "“No,” said Mara. They lived in Vell, and Mara hated Vell.\n\nThe Kelpie came in. He looked at the Kelpie. They said Kelpie twice."

    /// Everybody the record has, by every name.
    private func names(_ reading: Reading) -> Set<String> { Set(reading.record.entities.flatMap { $0.names.map(\.text) }) }

    @Test func theRulesComeFirstAndWhatTheyFoundIsStillUnread() async throws {
        let project = try Project.story(Self.page, "It rained. Mara slept.")
        let asked = Asked(FakeModel(people: ["Mara"], places: ["Vell"])), reader = MemoryReader(suggester: asked, finder: Self.silent)
        let first = await reader.read(project, isAsking: false)
        #expect(asked.take().isEmpty && names(first) == ["Mara", "Vell", "Kelpie"] && first.record.one("Mara")?.kind == .known(.person))
        #expect(first.report.unread.map(\.problem) == [.notAsked, .notAsked] && first.open.count == 2 && first.report.reused == 0)

        let read = await reader.read(project, cache: first.cache)
        #expect(asked.take().count == 2 && read.report.isComplete && read.open.isEmpty)
        // It says nothing about the Kelpie, so nothing changes for it.
        #expect(read.record.one("Kelpie") == first.record.one("Kelpie") && read.record.one("Kelpie") != nil)
        #expect(read.record.one("Mara")?.id == first.record.one("Mara")?.id)
        // Both say so, each by itself.
        #expect(read.record.one("Mara")?.kindJudgement == Judgement(.likely, [.modelSuggests, .plainRules]))
        #expect(first.record.one("Mara")?.kindJudgement == Judgement(.likely, [.plainRules]))
        // Without a model, or where it won't read, it is the same as before the model came to it.
        let none = await MemoryReader(suggester: nil, finder: Self.silent).read(project)
        let refused = await MemoryReader(suggester: Asked { _ in throw ModelProblem.refused }, finder: Self.silent).read(project)
        #expect(none.record == first.record && refused.record == first.record && refused.report.unread.map(\.problem) == [.refused, .refused])
    }

    /// Passage by passage, with a model that knows a few of them and some the rules miss.
    @Test func aModelThatReadsOnTakesNobodyAway() async throws {
        let project = try Project.story(
            Self.page, "Kelpie sank. They had heard of Corrin.", "It rained. “Oh,” said Tobin. Nobody had seen Pip.", "Nobody mourned Kelpie, or Tobin."
        )
        let reader = MemoryReader(suggester: FakeModel(people: ["Mara", "Pip", "Corrin"]), finder: Self.silent)
        var last = await reader.read(project, isAsking: false)
        #expect(names(last).isSuperset(of: ["Kelpie", "Mara", "Tobin", "Vell"]) && names(last).isDisjoint(with: ["Pip", "Corrin"]))
        while let open = last.open.first {
            var cache = last.cache
            cache.keep(try await reader.ask(open), about: open)
            // As it is after a new start of the app.
            cache = try JSONDecoder().decode(ReadingCache.self, from: JSONEncoder().encode(cache))
            let next = await reader.read(project, cache: cache, isAsking: false)
            for one in last.record.entities { #expect(next.record.entity(one.id)?.label == one.label) }
            last = next
        }
        #expect(names(last).isSuperset(of: ["Kelpie", "Mara", "Tobin", "Vell", "Pip", "Corrin"]))
        let afresh = await reader.read(project)
        #expect(last.record.entities == afresh.record.entities)
    }

    // MARK: When the two don't agree

    @Test func anotherKindBecomesAQuestionAndKeepsItsCard() async throws {
        let project = try Project.story("“No,” said Mara. They all liked Mara.")
        let rules = await MemoryReader(suggester: nil, finder: Self.silent).read(project)
        let both = await MemoryReader(suggester: FakeModel(people: [], places: ["Mara"]), finder: Self.silent).read(project, cache: rules.cache)
        let one = try #require(both.record.one("Mara"))
        #expect(one.id == rules.record.one("Mara")?.id && one.kind == .unknown && one.kindJudgement == Judgement(.question, [.readAsPersonAndPlace]))
        #expect(both.record.questions.map(\.subject) == [.kind(one.id)])
    }

    @Test func onlyAPlainNoIsAQuestion() async throws {
        let project = try Project.story("“No,” said Mara. They all liked Mara.", "Then Mara left.")
        func read(_ first: Suggestion, _ second: Suggestion) async -> StoryRecord {
            let model = Asked { $0.passage.hasPrefix("Then") ? second : first }
            return await MemoryReader(suggester: model, finder: Self.silent).read(project).record
        }
        #expect(await read(.init(), .init()).questions.isEmpty)
        let denied = await read(.init(notNames: ["Mara"]), .init())
        let one = try #require(denied.one("Mara"))
        #expect(one.kind == .known(.person) && one.kindJudgement == Judgement(.question, [.plainRules, .modelDisagrees]))
        #expect(denied.questions.map(\.subject) == [.kind(one.id)])
        // It names her elsewhere, so that was a slip.
        #expect(await read(.init(notNames: ["Mara"]), .init(names: [.init("Mara", .person)])).questions.isEmpty)
    }

    @Test func aModelSaysWhatTheRulesCouldNot() async throws {
        let project = try Project.story("Nobody spoke of Corrin. They had all loved Corrin once.")
        let rules = await MemoryReader(suggester: nil, finder: Self.silent).read(project)
        #expect(rules.record.one("Corrin")?.kind == .unknown && rules.record.questions.count == 1)
        let both = await MemoryReader(suggester: FakeModel(people: [], places: ["Corrin"]), finder: Self.silent).read(project, cache: rules.cache)
        #expect(both.record.one("Corrin")?.kind == .known(.place) && both.record.one("Corrin")?.id == rules.record.one("Corrin")?.id)
        #expect(both.record.questions.isEmpty)
    }

    /// The model reads a name longer or shorter than the rules did. It is still the same card.
    @Test func aNameReadOtherwiseKeepsItsCard() async throws {
        func cards(_ text: String, _ old: String, _ new: String, no: [String] = []) async throws -> (ItemID?, ItemID?, Int) {
            let project = try Project.story(text)
            let rules = await MemoryReader(suggester: nil, finder: Self.silent).read(project)
            let model = Asked { _ in Suggestion(names: [.init(new, .place)], notNames: no) }
            let both = await MemoryReader(suggester: model, finder: Self.silent).read(project, cache: rules.cache)
            return (rules.record.one(old)?.id, both.record.one(new)?.id, both.record.entities.count)
        }
        let longer = try await cards("They saw Kelpie rock in the sun. He looked at Kelpie rock.", "Kelpie", "Kelpie rock")
        #expect(longer.0 != nil && longer.0 == longer.1 && longer.2 == 1)
        let shorter = try await cards("Left Munich at noon. Left Munich again at night.", "Left Munich", "Munich")
        #expect(shorter.0 != nil && shorter.0 == shorter.1 && shorter.2 == 1)
        let denied = try await cards("They sat in the Old Munich all day. He hated the Old Munich.", "Old Munich", "Munich", no: ["Old"])
        #expect(denied.0 != nil && denied.0 == denied.1 && denied.2 == 1)
        // Without that, nobody knows how much of it is the name.
        #expect(try await cards("They sat in the Old Munich all day. He hated the Old Munich.", "Old Munich", "Munich").1 == nil)
    }

    @Test func whatTheAuthorAnsweredCounts() async throws {
        let project = try Project.story(Self.page)
        let off = await MemoryReader(suggester: nil, finder: Self.silent).read(project)
        let reader = MemoryReader(suggester: FakeModel(people: ["Mara", "Kelpie"]), finder: Self.silent)
        let place = await reader.read(project, answers: [.kind("Kelpie", .place, in: project.world)], cache: off.cache)
        #expect(place.record.one("Kelpie")?.kind == .known(.place) && place.record.one("Kelpie")?.id == off.record.one("Kelpie")?.id)
        let none = await reader.read(project, answers: [.notAName("Kelpie", in: project.world)], cache: off.cache)
        #expect(none.record.one("Kelpie") == nil)
    }

    // MARK: Unknown

    /// Whatever it comes from: rules, a model that says both, or words the author pointed at.
    @Test func whatNobodyKnowsIsNeverCalledAPerson() async throws {
        let project = try Project.story("They spoke of Ostrey. Then Ostrey was gone.", "Something about them.")
        let both = await MemoryReader(suggester: FakeModel([.init("Ostrey", .person), .init("Ostrey", .place)])).read(project).record
        #expect(both.one("Ostrey")?.kind == .unknown && both.one("Ostrey")?.kindJudgement.reasons == [.readAsPersonAndPlace])
        var ids = IdentityMaker()
        let new: ItemID = ids.make()
        let pointed = await MemoryReader(suggester: nil, finder: nil).read(project, answers: [.mention(project.passage("Something"), is: new)]).record
        #expect(pointed.entity(new)?.kind == .unknown && pointed.questions.contains { $0.subject == .kind(new) })
        #expect(pointed.entity(new)?.mentions.map(\.judgement) == [.author])
        // A name the author used without saying what of.
        let used = await MemoryReader(suggester: nil, finder: nil).read(project, answers: [.onlyOne("Ostrey", in: project.world)]).record
        #expect(used.one("Ostrey")?.kind == .unknown && used.one("Ostrey")?.mentions.count == 2)
    }

    /// "Sorrel" is the first name of Sorrel Water only if that is somebody.
    @Test func unknownNamesAreNotJoinedAsPeopleAre() async throws {
        let project = try Project.story("They spoke of Sorrel Water. Nobody liked Sorrel.")
        func read(_ kind: FoundKind) async -> StoryRecord {
            await MemoryReader(suggester: FakeModel([.init("Sorrel Water", as: kind), .init("Sorrel", as: .unknown)]), finder: nil).read(project).record
        }
        #expect(await read(.unknown).entities.map(\.kind) == [.unknown, .unknown])
        let known = await read(.known(.person))
        #expect(known.entities.map(\.kind) == [.known(.person)] && known.entities[0].names.map(\.text) == ["Sorrel Water", "Sorrel"])
        #expect(await read(.known(.place)).containments.isEmpty)
    }

    @Test func aSuggestionKeepsAnUnknownKindWhenStored() throws {
        let suggestion = Suggestion(names: [.init("Corrin", as: .unknown), .init("Mara", .person)])
        #expect(try JSONDecoder().decode(Suggestion.self, from: JSONEncoder().encode(suggestion)) == suggestion)
    }

    // MARK: Keeping

    @Test func anUnchangedPassageIsNotLookedAtAgain() async throws {
        let counter = Counter(), finder = NameFinder { counter }
        var project = try Project.story("“No,” said Mara. They lived in Vell.", "Then Tobin came to Vell. “Yes,” said Tobin.")
        let reader = MemoryReader(suggester: nil, finder: finder)
        let first = await reader.read(project)
        counter.texts.withLock { $0 = [] }
        let stored = try JSONDecoder().decode(ReadingCache.self, from: JSONEncoder().encode(first.cache))
        let second = await reader.read(project, cache: stored)
        #expect(second.record == first.record && second.cache == first.cache)
        #expect(counter.story.isEmpty)
        try project.rewrite("They lived in Vell.", as: "They left for Port Ansel.")
        let third = await reader.read(project, cache: second.cache)
        #expect(!counter.story.isEmpty && counter.story.allSatisfy { !$0.contains("Tobin") })
        #expect(third.record == (await reader.read(project)).record)
    }

    /// Knows English names, and notes which texts it was asked about.
    final class Counter: WordTagger, Sendable {
        let texts = Mutex<Set<String>>([])
        var story: Set<String> { texts.withLock { $0.subtracting(KnownWord.names["en"]!.map(\.sentence) + KnownWord.table["en"]!.map(\.sentence)) } }

        func tag(at position: Int, in text: String, _ scheme: NLTagScheme, language: String) -> NLTag? {
            texts.withLock { _ = $0.insert(text) }
            return Listed(["Mara"], []).tag(at: position, in: text, scheme, language: language)
        }
    }

    @Test func aFileFromBeforeTheRulesStillHelps() async throws {
        let project = try Project.story("Mara slept.")
        let first = await MemoryReader(suggester: FakeModel(people: ["Mara"]), finder: nil).read(project)
        var old = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(first.cache)) as? [String: Any])
        old["seen"] = nil
        let cache = try JSONDecoder().decode(ReadingCache.self, from: JSONSerialization.data(withJSONObject: old))
        #expect(cache.answers == first.cache.answers)
        let asked = Asked(FakeModel(people: ["Mara"]))
        _ = await MemoryReader(suggester: asked).read(project, cache: first.cache)
        #expect(asked.take().count == 1)
    }

    /// Every word of the book with nothing but the rules: no tagger, no model.
    @Test func aWholeNovelGivesTheSameEveryTime() async throws {
        let text = try String(contentsOf: PracticeStory.root.appending(path: "Engine/Fixtures/pride-and-prejudice.txt"), encoding: .utf8)
        let project = try PracticeStory(name: "novel", chapters: Array(("\n" + text).components(separatedBy: "\n#").dropFirst())).project
        let reader = MemoryReader(suggester: nil, finder: Self.silent)
        let one = await reader.read(project), two = await reader.read(project)
        #expect(one.record == two.record && one.report.passedOver == two.report.passedOver && one.cache == two.cache)
        #expect(one.record.certainties.allSatisfy { $0 < .certain })
        for name in ["Darcy", "Wickham", "Lydia", "Charlotte"] { #expect(one.record.entities.contains { $0.kind == .known(.person) && $0.names.contains { $0.text == name } }, "\(name)") }
        for word in ["Monday", "Christmas", "Nonsense", "Indeed", "Bennets", "Oh"] { #expect(one.record.one(word) == nil, "\(word)") }
    }

    /// The marked texts, with the rules alone. More names may be found; more that are none, or of the wrong kind, may not.
    /// `third-story.txt` and `third-passages.txt` are left out: they had one score, in docs/MEMORY.md.
    @Test func theMarkedTextsHoldLittleThatIsNoName() async throws {
        var score = NameScore()
        for story in try [PracticeStory.second()] + PracticeStory.novels() + PracticePassage.all().map(\.story) {
            score.add(story, await MemoryReader(suggester: nil, finder: Self.silent).read(story.project).record)
        }
        print("\(NameScore.head)\n\(score.line("Marked texts, rules without word data"))\n\(score.details.joined(separator: "\n"))")
        #expect(score.people.right >= 125 && score.places.right >= 58)
        #expect(score.people.wrongKind.count + score.places.wrongKind.count <= 3)
        #expect(score.wrong.count + score.wrongAsked.count <= 7)
    }

    /// The same texts and Apple's recorded answers. With the rules first, no more names may be missed than by the model alone.
    @Test func rulesFirstMissNobodyTheModelFinds() async throws {
        var alone = NameScore(), both = NameScore()
        func add(_ stories: [PracticeStory], _ recording: String) async throws {
            let model = try ScoreTests.Replay(recording)
            for story in stories {
                alone.add(story, await MemoryReader(suggester: model, finder: nil).read(story.project).record)
                both.add(story, await MemoryReader(suggester: model, finder: Self.silent).read(story.project).record)
            }
        }
        for story in try [PracticeStory.second()] + PracticeStory.novels() { try await add([story], story.name) }
        try await add(try PracticePassage.all().map(\.story), "passages")
        print("\(NameScore.head)\n\(alone.line("Model alone"))\n\(both.line("Rules without word data, then the model"))")
        #expect(both.people.missed.count <= alone.people.missed.count && both.places.missed.count <= alone.places.missed.count)
        #expect(both.people.right >= alone.people.right - 2 && both.places.right >= alone.places.right - 4)
    }

    /// A name in a hole is one the author has not decided on, and a hole between two words keeps them apart.
    @Test func aHoleNamesNobody() async throws {
        let reading = try await read("“No,” said Tobin. [Is she Ysmay?] “Yes,” said Pell [surname] Marsh. “Go,” said Pell.")
        let names = found(reading), all = names.people.union(names.places).union(names.asked)
        #expect(all.contains("Tobin") && all.contains("Pell") && !all.contains { $0.contains("Ysmay") || $0 == "Pell Marsh" })
        #expect(reading.record.entities.flatMap(\.mentions).allSatisfy { [ExactString("Tobin"), "Pell", "Marsh"].contains($0.passage.quote) })
    }

    /// Bartlett's Buildings is where somebody lives, and by midsummer is when.
    @Test func aRowOfHousesAndADayAreNobody() async throws {
        let names = found(try await read("They lived in Bartlett’s Buildings, and came back to Bartlett’s Buildings by Midsummer. “No,” said Tobin."))
        #expect(names.places == ["Bartlett’s Buildings"] && names.people == ["Tobin"] && names.asked.isEmpty)
    }
}
