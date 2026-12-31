import Foundation
import NaturalLanguage
import PracticeStories
import ProjectModel
@testable import StoryMemory
import Synchronization
import Testing

/// Finding names by plain rules, where no model has read. The tagger here is a small list, so the result is the same on any Mac.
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

    @Test func aPassageTheRulesSearchedIsStillUnreadAndTheModelReadsItLater() async throws {
        let project = try Project.story(Self.page, "It rained. Mara slept.")
        let without = await MemoryReader(suggester: nil, finder: Self.silent).read(project)
        #expect(without.record.one("Mara")?.kind == .known(.person))
        #expect(without.report.unread.count == 2 && without.report.unread.allSatisfy { $0.wasSearched && $0.problem == .unavailable })
        #expect(!without.report.isComplete && without.open.count == 2 && without.report.reused == 0)
        // Nobody looked here, and it says so.
        let bare = await MemoryReader(suggester: nil, finder: nil).read(project)
        #expect(bare.record.entities.isEmpty && bare.report.unread.allSatisfy { !$0.wasSearched })

        let asked = Asked(FakeModel(people: ["Mara"], places: ["Vell"]))
        let with = await MemoryReader(suggester: asked, finder: Self.silent).read(project, cache: without.cache)
        #expect(asked.take().count == 2 && with.report.isComplete && with.open.isEmpty)
        // Whoever is found both ways stays the same person, and a word the model leaves out goes.
        #expect(with.record.one("Mara")?.id == without.record.one("Mara")?.id)
        #expect(with.record.one("Kelpie") == nil)
    }

    @Test func whereAModelHasReadTheRulesAddNothing() async throws {
        let project = try Project.story(Self.page)
        let model = FakeModel(people: ["Mara"])
        let with = await MemoryReader(suggester: model, finder: Self.silent).read(project)
        let only = await MemoryReader(suggester: model, finder: nil).read(project)
        #expect(with.record == only.record)
    }

    @Test func whatAModelLeftOutStaysOutInARefusedPassage() async throws {
        let project = try Project.story(Self.page, "REFUSED it was. The Kelpie sank. “Oh,” said Tobin. They all mourned the Kelpie. Tobin wept.")
        let picky = Asked { request in
            if request.passage.contains("REFUSED") { throw SuggesterProblem.refused }
            return Suggestion(names: [.init("Mara", .person), .init("Vell", .place)])
        }
        let reading = await MemoryReader(suggester: picky, finder: Self.silent).read(project)
        #expect(reading.record.one("Tobin")?.kind == .known(.person))
        #expect(!reading.record.entities.contains { $0.names.contains { $0.text.contains("Kelpie") } })
        #expect(reading.report.unread.map(\.problem) == [.refused] && reading.report.unread[0].wasSearched)
        // The same from what was kept, without asking again about what was read.
        let again = await MemoryReader(suggester: picky, finder: Self.silent).read(project, cache: reading.cache)
        #expect(again.record == reading.record)
    }

    /// Everybody the record has, by every name.
    private func names(_ reading: Reading) -> Set<String> { Set(reading.record.entities.flatMap { $0.names.map(\.text) }) }

    @Test func whileAModelIsOnItsWayTheRulesSayNothing() async throws {
        let project = try Project.story(Self.page, "They sent for Tobin. “Yes,” said Tobin. “No,” said Mara.", "“Oh,” said Pell. Pell wept.")
        let reader = MemoryReader(suggester: FakeModel(people: ["Mara"]), finder: Self.silent)
        let waiting = await reader.read(project, isAsking: false)
        #expect(waiting.record.entities.isEmpty && waiting.open.count == 3)
        #expect(waiting.report.passedOver.isEmpty && waiting.report.unread.allSatisfy { $0.problem == .notAsked && !$0.wasSearched })

        // One passage was refused. Tobin is nowhere else, and Mara is where the model still has to read.
        let refused = try #require(waiting.open.first { $0.request.passage.contains("Tobin") }).id
        let one = await reader.read(project, cache: waiting.cache, isAsking: false) { $0.id == refused ? .refused : nil }
        #expect(names(one) == ["Tobin"])
        #expect(one.report.unread.map(\.wasSearched) == [false, true, false])

        // Switched off, or a language it doesn't know: then nobody else will say it.
        for problem in [SuggesterProblem.unavailable, .unsupportedLanguage] {
            let all = await reader.read(project, cache: waiting.cache, isAsking: false) { _ in problem }
            #expect(names(all).isSuperset(of: ["Mara", "Tobin", "Pell"]) && all.report.unread.allSatisfy { $0.problem == problem && $0.wasSearched })
        }
        // Given up until the next launch: the rules speak there and nowhere else. Then it is asked for again, and what was
        // shown stays.
        for problem in [SuggesterProblem.tooSlow, .failed] {
            let given = await reader.read(project, cache: waiting.cache, isAsking: false) { $0.id == refused ? problem : nil }
            #expect(names(given) == ["Tobin"] && given.report.unread.map(\.wasSearched) == [false, true, false])
            let launched = await reader.read(project, cache: given.cache, isAsking: false)
            #expect(names(launched) == ["Tobin"] && launched.record.one("Tobin")?.id == given.record.one("Tobin")?.id)
        }
        // An answer that is late or broken is asked for again, so nothing is shown meanwhile.
        for problem in [SuggesterProblem.tooSlow, .failed] {
            let late = await MemoryReader(suggester: Asked { _ in throw problem }, finder: Self.silent).read(project)
            #expect(late.record.entities.isEmpty)
        }
        // A model that turns out not to be there is none.
        let gone = await MemoryReader(suggester: Asked { _ in throw SuggesterProblem.unavailable }, finder: Self.silent).read(project)
        #expect(gone.record.entities.count > 2 && gone.report.unread.allSatisfy { $0.problem == .unavailable })
    }

    /// The rules find Kelpie, then there is a model that doesn't. It has to have read every passage with the word in it, also
    /// where the rules saw no sign of a name.
    @Test func aNameThatWasShownStaysUntilAModelHasReadAllOfIt() async throws {
        let project = try Project.story(Self.page, "Kelpie sank.", "It rained. “Oh,” said Tobin.", "Nobody mourned Kelpie, or Tobin.")
        let off = await MemoryReader(suggester: nil, finder: Self.silent).read(project)
        #expect(names(off).isSuperset(of: ["Kelpie", "Mara", "Tobin"]))
        let id = off.record.one("Kelpie")?.id

        let model = FakeModel(people: ["Mara", "Tobin"], places: ["Vell"]), reader = MemoryReader(suggester: model, finder: Self.silent)
        var last = await reader.read(project, cache: off.cache, isAsking: false)
        #expect(names(last) == names(off) && last.record.one("Kelpie")?.id == id)
        while let open = last.open.first {
            var cache = last.cache
            cache.keep(try await reader.ask(open), about: open)
            // As it is after a new start of the app.
            cache = try JSONDecoder().decode(ReadingCache.self, from: JSONEncoder().encode(cache))
            last = await reader.read(project, cache: cache, isAsking: false)
            let isLeft = last.open.contains { $0.request.passage.contains("Kelpie") }
            #expect((last.record.one("Kelpie")?.id == id) == isLeft, "\(last.open.count) left")
            #expect(names(last).isSuperset(of: ["Mara", "Tobin"]))
            // Switched off in between changes nothing.
            let pause = await reader.read(project, cache: last.cache, isAsking: false) { _ in .unavailable }
            #expect((pause.record.one("Kelpie") != nil) == isLeft)
        }
        // Once gone it stays gone, also if the model does.
        let without = await MemoryReader(suggester: nil, finder: Self.silent).read(project, cache: last.cache)
        #expect(without.record.one("Kelpie") == nil && without.report.isComplete)
    }

    @Test func aShownNameGoesFromARefusedPassageOnceTheModelLeftItOut() async throws {
        let project = try Project.story(Self.page, "They all mourned the Kelpie. The Kelpie sank.")
        let off = await MemoryReader(suggester: nil, finder: Self.silent).read(project)
        #expect(off.record.one("Kelpie") != nil)
        let reader = MemoryReader(suggester: FakeModel(people: ["Mara"]), finder: Self.silent)
        let first = await reader.read(project, cache: off.cache, isAsking: false)
        let refused = try #require(first.open.last).id
        let half = await reader.read(project, cache: first.cache, isAsking: false) { $0.id == refused ? .refused : nil }
        #expect(half.record.one("Kelpie") != nil)
        var cache = half.cache
        cache.keep(try await reader.ask(first.open[0]), about: first.open[0])
        let done = await reader.read(project, cache: cache, isAsking: false) { $0.id == refused ? .refused : nil }
        #expect(done.record.one("Kelpie") == nil && done.record.one("Mara") != nil)
    }

    @Test func whatTheAuthorAnsweredNeverGoes() async throws {
        let project = try Project.story(Self.page)
        let off = await MemoryReader(suggester: nil, finder: Self.silent).read(project)
        let id = off.record.one("Kelpie")?.id
        let read = await MemoryReader(suggester: FakeModel(people: ["Mara"]), finder: Self.silent)
            .read(project, answers: [.kind("Kelpie", .place, in: project.world)], cache: off.cache)
        #expect(read.report.isComplete && read.record.one("Kelpie")?.kind == .known(.place) && read.record.one("Kelpie")?.id == id)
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
            await MemoryReader(suggester: FakeModel([.init("Sorrel Water", as: kind), .init("Sorrel", as: .unknown)])).read(project).record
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
}
