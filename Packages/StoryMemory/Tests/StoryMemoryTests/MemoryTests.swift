import Foundation
import LanguageModels
import PracticeStories
import ProjectModel
import StoryMemory
import Testing

/// Finding names and joining them. Without the plain rules, so that only the names given here are in play.
@Suite struct WhoAndWhereTests {
    private func read(_ project: Project, _ model: FakeModel, answers: [AuthorAnswer] = []) async -> StoryRecord {
        await MemoryReader(suggester: model, finder: nil).read(project, answers: answers).record
    }

    @Test func everyMentionPointsAtItsExactWords() async throws {
        let project = try Project.story(
            "Ann Lee met Zoe\u{308} in Oslo. Anna’s coat was red.\n\nZoë’s was not. “ANN!” cried Zoë. 🙂 Ann's ears rang; Ann'll tell you."
        )
        let record = await read(project, FakeModel(people: ["Ann Lee", "Ann", "Zoë", "Anna"], places: ["Oslo"]))
        for mention in record.entities.flatMap(\.mentions) {
            #expect(project.passage(in: mention.passage.block, mention.passage.range)?.quote == mention.passage.quote)
        }
        #expect(record.one("Ann Lee")?.mentions.map(\.passage.quote.string) == ["Ann Lee", "ANN", "Ann", "Ann"])
        #expect(record.one("Anna")?.mentions.count == 1)
        // However the accent was typed, it is one name, and the words stay as they were typed.
        #expect(record.entities.first { $0.label == "Zoë" }?.mentions.count == 3)
        #expect(record.one("Oslo")?.kind == .known(.place))
    }

    @Test func aFullStopEndsANameUnlessItIsAnAbbreviation() async throws {
        let project = try Project.story("They saw Ann. Lee laughed. Then Dr. Ann J. Lee came with Ann Lee.")
        let record = await read(project, FakeModel(people: ["Ann Lee", "Ann J. Lee"]))
        #expect(record.mention(at: project.passage("Ann. Lee"))?.mention.passage.quote == "Ann")
        #expect(record.entities.flatMap(\.mentions).map(\.passage.quote.string).contains("Dr. Ann J. Lee"))
    }

    @Test func aFirstNameIsBestSupportedBesideTheFullName() async throws {
        let project = try Project.story("Ann Lee sat down. Later Ann stood up.", "Then Bo Dahl came, and Ann left.", "They missed Bo.")
        let record = await read(project, FakeModel(people: ["Ann Lee", "Bo Dahl"]))
        let ann = record.one("Ann Lee"), bo = record.one("Bo Dahl")
        #expect(ann?.names == [
            FoundName("Ann Lee", Judgement(.likely, [.mainName])), FoundName("Ann", Judgement(.likely, [.firstName, .usedInSameChapter])),
        ])
        #expect(ann?.mentions.map { $0.judgement.reasons.contains(.sameSpelling) } == [false, false, true])
        #expect(bo?.names.last == FoundName("Bo", Judgement(.likely, [.firstName])))
    }

    @Test func aTitleBeforeTheFullNameLeavesTheFirstNameOpen() async throws {
        let project = try Project.story("Lady Ann Lee came to dinner. Later Ann washed the plates.")
        let record = await read(project, FakeModel(people: ["Lady Ann Lee", "Ann"]))
        #expect(record.one("Lady Ann Lee")?.names.last == FoundName("Ann", Judgement(.likely, [.firstName])))
    }

    @Test func aWordWithoutACapitalIsNoNameByItself() async throws {
        let project = try Project.story("They asked the Lee girl. The girl said nothing.")
        let record = await read(project, FakeModel(people: ["Lee girl"]))
        #expect(!record.entities.flatMap(\.names).contains { $0.text == "girl" })
    }

    @Test func twoPeopleMayShareAFirstName() async throws {
        let project = try Project.story(
            "Ann Lee sat down. Ann was cold.", "Ann Moe laughed. Ann was warm.", "Somebody had seen Ann."
        )
        let record = await read(project, FakeModel(people: ["Ann Lee", "Ann Moe", "Ann"]))
        #expect(record.mention(at: project.passage("Ann was cold"))?.entity.label == "Ann Lee")
        #expect(record.mention(at: project.passage("Ann was warm"))?.entity.label == "Ann Moe")
        let open = try #require(record.mention(at: project.passage("Ann.")))
        #expect(open.entity.label == "Ann" && open.mention.judgement.certainty == .question)
        #expect(record.questions.contains { if case .which(open.entity.id, let options) = $0.subject { options.count == 2 } else { false } })
    }

    @Test func theAuthorCanSplitOneNameInTwo() async throws {
        var project = try Project.story("Ann Lee died in the spring. Ann Lee was old.", "Ann Lee was born in June. Ann slept.")
        var ids = IdentityMaker()
        let baby: ItemID = ids.make()
        let answers: [AuthorAnswer] = [
            .mention(project.passage("Ann Lee", 2), is: baby), .mention(project.passage("Ann", 3), is: baby),
        ]
        let first = await MemoryReader(suggester: FakeModel(people: ["Ann Lee"])).read(project, answers: answers)
        #expect(first.record.entity(baby)?.mentions.map(\.judgement.certainty) == [.certain, .certain])
        #expect(first.record.entities(named: "Ann Lee", in: project.world).count == 2)
        // It still holds after the text around it changes, and a lost passage is reported.
        try project.rewrite("Ann Lee was born", as: "In that year Ann Lee was born")
        let second = await MemoryReader(suggester: FakeModel(people: ["Ann Lee"])).read(project, answers: answers, cache: first.cache)
        #expect(second.record.entity(baby)?.mentions.first?.passage.quote == "Ann Lee")
        try project.rewrite("In that year Ann Lee was born", as: "A child was born")
        let third = await MemoryReader(suggester: FakeModel(people: ["Ann Lee"])).read(project, answers: answers, cache: second.cache)
        #expect(third.report.unplacedAnswers.contains(answers[0]))
    }

    @Test func signsOfASharedNameLeadToAQuestion() async throws {
        let project = try Project.story("Ann Lee sat. Ann sang. Nobody spoke of the other Ann.")
        let record = await read(project, FakeModel(people: ["Ann Lee"]))
        let ann = try #require(record.one("Ann Lee"))
        #expect(record.certainty(of: "Ann", in: ann) == .likely)
        #expect(record.questions.contains { $0.subject == .shared(ann.id, 2) })
    }

    @Test func titlesDoNotDecideWhoSomeoneIs() async throws {
        let project = try Project.story("Ann Lee waited. Mrs. Lee came in, and Mr. Lee. “Mother,” said Ann. The captain nodded.")
        let record = await read(project, FakeModel([
            .init("Ann Lee", .person), .init("Mother", .person), .init("the captain", .person, form: .title, sameAs: "Ann Lee"),
            .init("Mrs. Lee", .person),
        ]))
        let ann = try #require(record.one("Ann Lee"))
        for other in ["Mrs. Lee", "Mr. Lee", "the captain"] {
            let entity = try #require(record.one(other))
            #expect(entity.id != ann.id && record.asksAbout(entity.id, ann.id))
        }
        #expect(record.one("Mother")?.isNamed == false)
        #expect(record.one("the captain")?.mentions.first?.passage.quote == "The captain")
    }

    @Test func aModelAloneNeverJoinsAnyone() async throws {
        let project = try Project.story("That night Ann, Bo, Kit and Liv Moe sat down. Then Bo sang to Liv.")
        let filed = ["Ann", "Bo", "Kit"].map { Suggestion.Name($0, .person, sameAs: "Liv Moe") } + [.init("Liv Moe", .person)]
        let everyone = await read(project, FakeModel(filed))
        #expect(everyone.entities.count == 4)
        // Three strangers filed under one person is a slip, not three questions.
        #expect(everyone.questions.isEmpty)
        let nickname = await read(project, FakeModel(people: ["Ann", "Kit", "Liv Moe"], places: []).adding(.init("Bo", .person, sameAs: "Liv Moe")))
        #expect(nickname.entities.count == 4 && nickname.questions.count == 1)
    }

    @Test func aSecondOpinionCanSupportOrQuestionButNeverSettle() async throws {
        let project = try Project.story("Ann Lee sat. Ann sang.", "Bo Dahl rowed.", "Bo slept. The captain slept.")
        let model = FakeModel(people: ["Ann Lee", "Bo Dahl"]).adding(.init("the captain", .person, form: .title, sameAs: "Bo Dahl"))
        let world = project.world
        let opinion = FakeOpinion(opinions: [
            NameOpinion(world: world, "Ann", "Ann Lee", areTheSame: false),
            NameOpinion(world: world, "Bo", "Bo Dahl", areTheSame: false),
        ])
        let doubted = await MemoryReader(suggester: model, secondOpinion: opinion).read(project).record
        #expect(doubted.certainty(of: "Ann", in: doubted.one("Ann Lee")) == .likely)
        #expect(doubted.one("Bo")?.id != doubted.one("Bo Dahl")?.id)
        let support = FakeOpinion(opinions: [
            NameOpinion(world: world, "Bo", "Bo Dahl", areTheSame: true),
            NameOpinion(world: world, "the captain", "Bo Dahl", areTheSame: true),
        ])
        let supported = await MemoryReader(suggester: model, secondOpinion: support).read(project).record
        #expect(supported.certainty(of: "Bo", in: supported.one("Bo Dahl")) == .likely)
        #expect(supported.certainty(of: "the captain", in: supported.one("Bo Dahl")) == .likely)
    }

    @Test func theSameNameInAnotherAlphabet() async throws {
        let project = try Project.story("Taras Moe rowed. “Тарас,” she called. Oksana Dahl slept, and so did Lidia. “Лідія!”")
        let record = await read(project, FakeModel(people: ["Taras Moe", "Тарас", "Oksana Dahl", "Lidia", "Лідія"]))
        #expect(record.certainty(of: "Тарас", in: record.one("Taras Moe")) == .likely)
        // Close, but not the same letters: a question unless the model agrees.
        if let latin = record.one("Lidia"), let other = record.one("Лідія"), latin.id != other.id {
            #expect(record.asksAbout(latin.id, other.id))
        }
    }

    /// They don't sound alike enough to be taken for one, but the author can say so.
    @Test func aShortNameInAnotherAlphabetIsAQuestion() async throws {
        let project = try Project.story("They saw Niki row. They heard Николай sing. They woke Marek, and Мая sang. Then Vlad Moe slept.")
        let record = await read(project, FakeModel(people: ["Niki", "Николай", "Marek", "Мая", "Vlad Moe"]))
        let niki = try #require(record.one("Niki")), other = try #require(record.one("Николай"))
        #expect(niki.id != other.id && record.asksAbout(niki.id, other.id))
        #expect(record.questions.count == 1, "\(record.questions)")
        // Once they are somebody else, nobody asks again.
        let answers = [AuthorAnswer.different("Niki", "Николай", in: project.world)]
        #expect(await read(project, FakeModel(people: ["Niki", "Николай"]), answers: answers).questions.isEmpty)
    }

    @Test func ordinaryWordsAndDatesAreNotTakenForPeople() async throws {
        let project = try Project.story(
            "Will Moe and April Dahl met in April. Will you come? I will, said April. On 3 April it rained. On Friday Will slept."
        )
        let record = await read(project, FakeModel(people: ["Will Moe", "April Dahl", "April", "Friday", "She"]))
        func state(_ words: String) -> Certainty? { record.mention(at: project.passage(words))?.mention.judgement.certainty }
        #expect(state("Will you") == .question)
        #expect(state("Will slept") == .likely)
        #expect(state("April. Will") == .question)
        #expect(state("April. On") == .likely)
        #expect(state("April it") == .question)
        #expect(record.one("Friday") == nil)
    }

    @Test func aNameInsideALongerUnknownNameIsAQuestion() async throws {
        let project = try Project.story("They came to Oslo. On the Oslo Road stood a man.")
        let record = await read(project, FakeModel(people: [], places: ["Oslo"]))
        #expect(record.one("Oslo")?.mentions.map(\.judgement.certainty) == [.likely, .question])
    }

    @Test func placesAreInsideOthersOnlyWhereTheTextSaysSo() async throws {
        let places = ["Birk House", "Dalen", "Vik", "Holm", "Ness"]
        func inside(_ text: String, _ claims: [Suggestion.Inside] = []) async throws -> StoryRecord {
            await read(try Project.story(text), FakeModel(places.map { .init($0, .place) }, inside: claims))
        }
        #expect(try await inside("Birk House stood in Dalen. It was old.").containments.map(\.judgement) == [Judgement(.likely, [.textSaysInside, .wholeSentence])])
        #expect(try await inside("They met at Birk House in Dalen that night.").containments.map(\.judgement) == [Judgement(.likely, [.textSaysInside])])
        #expect(try await inside("Birk House was not in Dalen.").containments.isEmpty)
        #expect(try await inside("Birk House was in Dalen's shadow.").containments.isEmpty)
        #expect(try await inside("He left Holm for Vik.").containments.isEmpty)
        let two = try await inside("Holm lay in Vik. Holm lay in Ness.")
        #expect(two.containments.isEmpty && two.questions.filter { if case .inside = $0.subject { true } else { false } }.count == 2)
        let loop = try await inside("Holm lay in Vik. Vik lay in Holm.")
        #expect(loop.containments.isEmpty)
        let claimed = try await inside("Holm has a mill, as everyone in Vik knows.", [.init("Holm", in: "Vik", quote: "Holm has a mill, as everyone in Vik knows.")])
        #expect(claimed.containments.isEmpty && claimed.questions.contains { if case .inside = $0.subject { true } else { false } })
        let beside = try await inside("They saw Holm, a mile east of Vik.", [.init("Holm", in: "Vik", quote: "Holm, a mile east of Vik")])
        #expect(beside.containments.isEmpty && beside.questions.isEmpty)
        let invented = try await inside("They saw Holm. They saw Vik.", [.init("Holm", in: "Vik", quote: "Holm, in Vik")])
        #expect(invented.containments.isEmpty && invented.questions.isEmpty)
    }

    @Test func impliedPeopleAreHeldUnnamedAndApart() async throws {
        let project = try Project.story("Ann Lee sat. Her father sang.", "Bo Dahl sat. Her father slept.")
        let record = await read(project, FakeModel(people: ["Ann Lee", "Bo Dahl"]).adding(.init("her father", .person, form: .implied)))
        let fathers = record.entities.filter { $0.label == "her father" }
        #expect(fathers.count == 2 && fathers.allSatisfy { !$0.isNamed && $0.mentions.count == 1 })
        #expect(fathers.flatMap(\.mentions).allSatisfy { $0.judgement.certainty == .question })
    }

    @Test func storiesInSeparateWorldsNeverShareAnyone() async throws {
        var ids = IdentityMaker()
        var project = Project(id: ids.make(), form: .storyCollection)
        for text in ["Ann Lee sat in Oslo.", "Ann Lee stood in Oslo. Ann sang."] {
            let id = try project.addSection(role: .story, ids: &ids)
            try project.setSection(ProjectSection(header: project.sections[id]!.header, opening: [TextBlock(id: ids.make(), text: ExactString(text))]))
        }
        let record = await read(project, FakeModel(people: ["Ann Lee"], places: ["Oslo"]))
        #expect(record.entities.count == 4 && Set(record.entities.map(\.id)).count == 4)
        for entity in record.entities {
            #expect(entity.mentions.allSatisfy { project.world(of: $0.section) == entity.world })
        }
    }

    @Test func acknowledgementsAreNotPartOfTheStory() async throws {
        var project = try Project.story("Ann Lee sat.")
        var ids = IdentityMaker()
        let thanks = try project.addSection(role: .acknowledgements, in: .back, ids: &ids)
        try project.setSection(ProjectSection(header: project.sections[thanks]!.header, opening: [TextBlock(id: ids.make(), text: "Thanks to Bo Dahl.")]))
        let record = await read(project, FakeModel(people: ["Ann Lee", "Bo Dahl"]))
        #expect(record.entities.map(\.label) == ["Ann Lee"])
    }
}

/// The promise everything else rests on.
@Suite struct PromiseTests {
    @Test func nothingIsCertainWithoutTheAuthor() async throws {
        let names = ["Ann", "Lee", "Ann Lee", "Ann Moe", "Mrs. Lee", "Marta", "Марта", "the captain", "her father", "Will", "April", "Vik", "Holm", "Holm Mill", "Tarn"]
        let others = [
            "The", "the", "a", "stood", "in", "was", "slept", "petals", "will", "another", "the younger", "said", "3", "north of",
            ".", ".", ",", "“", ".”", "—", "’s", "\n\n",
        ]
        for seed in UInt64(0)..<150 {
            var dice = Dice(seed: seed)
            func text() -> String { (0..<60).map { _ in Bool.random(using: &dice) ? names.randomElement(using: &dice)! : others.randomElement(using: &dice)! }.joined(separator: " ") }
            // Many plain sentences too, because those carry the strongest signs.
            func plain() -> String { "\(names.randomElement(using: &dice)!) stood in \(names.randomElement(using: &dice)!)." }
            let chapters = (0..<3).map { _ in ([text()] + (0..<4).map { _ in plain() }).joined(separator: ". ") }
            let story = try PracticeStory(name: "random", chapters: chapters)
            let said = (0..<25).map { _ in Suggestion.Name(
                names.randomElement(using: &dice)!, EntityKind.allCases.randomElement(using: &dice)!,
                form: [.name, .title, .implied].randomElement(using: &dice)!, sameAs: names.randomElement(using: &dice)
            ) }
            let inside = (0..<8).map { _ in Suggestion.Inside(names.randomElement(using: &dice)!, in: names.randomElement(using: &dice)!, quote: plain()) }
            let opinions = (0..<20).map { _ in NameOpinion(
                world: story.project.world, names.randomElement(using: &dice)!, names.randomElement(using: &dice)!, areTheSame: Bool.random(using: &dice)
            ) }
            let record = await MemoryReader(suggester: FakeModel(said, inside: inside), secondOpinion: FakeOpinion(opinions: opinions)).read(story.project).record
            #expect(!record.entities.isEmpty && record.certainties.allSatisfy { $0 < .certain }, "seed \(seed)")
        }
    }

    /// Dreams, lies, mistakes and speech look like any other sentence.
    @Test(arguments: [
        "In the dream everything had moved. Tarn stood in Halm.", "The boy believed two things. Halm was in Veldt.",
        "He had it all wrong. Halm lay in Veldt.", "It was cold. Tarn was in Winter.", "— It is late. Tarn is in Halm.",
        "'It is late. Tarn is in Halm.'", "“It is late.\n\nTarn is in Halm.",
    ]) func noSentenceSettlesWhereAPlaceIs(text: String) async throws {
        let model = FakeModel(people: [], places: ["Tarn", "Halm", "Veldt", "Winter"])
        let record = await MemoryReader(suggester: model).read(try Project.story(text)).record
        #expect(record.containments.map(\.judgement.certainty) == [.likely])
    }
}

/// What the author says.
@Suite struct AuthorTests {
    @Test func answersWinAndSurviveANewReading() async throws {
        var project = try Project.story("Ann Lee sat. Ann sang. The captain slept. Dawn broke over Ness, and Ness was cold.", "Ann rowed to Dalen.")
        let world = project.world
        let model = FakeModel([
            .init("Ann Lee", .person), .init("Ann", .person), .init("the captain", .person, form: .title),
            .init("Dawn", .person), .init("Ness", .person), .init("Dalen", .place),
        ])
        let answers: [AuthorAnswer] = [
            .same("the captain", "Ann Lee", in: world), .different("Ann", "Ann Lee", in: world), .notAName("Dawn", in: world),
            .kind("Ness", .place, in: world), .inside("Ness", "Dalen", in: world),
        ]
        var cache = ReadingCache()
        for round in 0..<2 {
            let reading = await MemoryReader(suggester: model).read(project, answers: answers, cache: cache)
            let record = reading.record, ann = record.one("Ann Lee")
            #expect(ann?.label == "Ann Lee" && ann?.isNamed == true)
            #expect(record.certainty(of: "the captain", in: ann) == .certain)
            #expect(record.one("Ann") != nil && record.one("Ann")?.id != ann?.id)
            #expect(record.one("Dawn") == nil)
            #expect(record.one("Ness")?.kind == .known(.place) && record.one("Ness")?.kindJudgement.certainty == .certain)
            #expect(record.containments.map(\.judgement) == [.author])
            #expect(record.questions.isEmpty)
            cache = reading.cache
            if round == 0 { try project.rewrite("Ann rowed to Dalen.", as: "Ann rowed to Dalen in the dark.") }
        }
    }

    /// Every name in these belongs, in part, to somebody or something else. Only meaning tells, so nothing may be
    /// certain, and an answer about the name leaves out what looks like something else.
    @Test(arguments: [
        ("Marta Brandt walked down to the harbour. The Marta was a flat boat with no keel. She climbed aboard the Marta. Then Marta slept.", "Marta", 2),
        ("Ann Lee came in. Her mother, whose name was also Ann, sat by the fire. Ann was eighty that year.", "Ann", 0),
        ("Tom Fenn buried his father on Monday. The stone said Tom Fenn, because the family had only ever had one name. Tom had been a hard man.", "Tom", 0),
        ("Rosa Vale was called after her grandmother. Rosa had run the inn before the war, and died in it.", "Rosa", 0),
        ("Ivy Moss had a cat. She had named it after herself, and Ivy slept on the stove all day.", "Ivy", 0),
        ("Paul Dean opened the book. In it a boy called Paul ran away to sea. Paul drowned on page nine. He was no longer a Paul.", "Paul", 1),
        ("Rose Hart bent down. Rose petals lay all over the step. Then Rose slept.", "Rose", 1),
    ]) func onlyTheAuthorKnowsWhoIsMeant(text: String, name: String, lookalikes: Int) async throws {
        let project = try Project.story(text)
        let full = text.split(separator: " ").prefix(2).joined(separator: " ")
        let reader = MemoryReader(suggester: FakeModel(people: [full, name]))
        #expect(await reader.read(project).record.certainties.allSatisfy { $0 < .certain })
        let settled = await reader.read(project, answers: [.onlyOne(name, in: project.world)]).record
        let mentions = settled.entities.flatMap(\.mentions).filter { $0.passage.quote.string == name }
        #expect(mentions.count > lookalikes || lookalikes == 0)
        #expect(mentions.filter { $0.judgement.certainty == .question }.count == lookalikes)
        #expect(mentions.filter { $0.judgement.certainty == .certain }.count == mentions.count - lookalikes)
    }

    @Test func sameAlsoLeavesOutWhatLooksLikeSomethingElse() async throws {
        let project = try Project.story("Kit sat. They saw Marta Brandt.", "The Marta sank. Then Marta laughed.")
        let record = await MemoryReader(suggester: FakeModel(people: ["Marta Brandt", "Kit"]))
            .read(project, answers: [.same("Marta", "Kit", in: project.world)]).record
        #expect(record.mention(at: project.passage("Marta", 1))?.mention.judgement.certainty == .question)
        #expect(record.mention(at: project.passage("Marta", 2))?.mention.judgement == .author)
        // Nothing was said about the full name.
        #expect(record.mention(at: project.passage("Marta Brandt"))?.mention.judgement.certainty == .likely)
    }

    @Test func onlyOneDoesNotSayWhichOfTwoIsMeant() async throws {
        let project = try Project.story("Ann Lee sat. Ann sang.", "Ann Moe sat. Ann slept.")
        let record = await MemoryReader(suggester: FakeModel(people: ["Ann Lee", "Ann Moe"]))
            .read(project, answers: [.onlyOne("Ann", in: project.world)]).record
        #expect(record.entities.flatMap(\.mentions).allSatisfy { $0.judgement.certainty < .certain })
    }

    @Test func onlyOneMakesEveryMentionCertainExceptDoubtfulWords() async throws {
        let project = try Project.story("Will Moe sat. Then Will laughed.", "They saw Will. Will you go? I will.")
        let world = project.world
        let record = await MemoryReader(suggester: FakeModel(people: ["Will Moe"])).read(project, answers: [.onlyOne("Will", in: world)]).record
        #expect(record.one("Will Moe")?.mentions.map(\.judgement.certainty) == [.likely, .certain, .certain, .question])
    }

    @Test func aLaterAnswerReplacesAnEarlierOne() async throws {
        let project = try Project.story("Ann sat. Kit sang.")
        let world = project.world, reader = MemoryReader(suggester: FakeModel(people: ["Ann", "Kit"]))
        let joined = await reader.read(project, answers: [.different("Ann", "Kit", in: world), .same("Ann", "Kit", in: world)]).record
        #expect(joined.entities.count == 1)
        let parted = await reader.read(project, answers: [.same("Ann", "Kit", in: world), .different("Ann", "Kit", in: world)]).record
        #expect(parted.entities.count == 2)
    }

    @Test func theProjectsOwnItemsKeepTheirIdentity() async throws {
        var project = try Project.story("Ann Lee sat. Ann sang in Ness. Birdie slept.")
        var ids = IdentityMaker()
        let ann = project.addItem("Ann Lee", foundAs: .person, ids: &ids)
        try project.updateItem(ann) { $0.otherNames = [.init("Birdie")] }
        let unseen = project.addItem("Bo Dahl", foundAs: .person, ids: &ids)
        // Even with no model at all.
        let reading = await MemoryReader(suggester: nil).read(project)
        #expect(reading.record.entity(ann)?.mentions.count == 3)
        #expect(reading.record.certainty(of: "Birdie", in: reading.record.entity(ann)) == .certain)
        #expect(reading.record.entity(unseen)?.mentions.isEmpty == true)
        #expect(reading.report.unread.map(\.problem) == [.unavailable])
    }
}

/// Reading again, and models that fail.
@Suite struct ReadingTests {
    static let people = ["Ann Lee", "Bo Dahl", "Kit Moe", "Liv Aas"]

    private func longStory() throws -> Project {
        let names = Self.people
        return try PracticeStoryBuilder.story(chapters: 6, paragraphs: 25) { chapter, paragraph in
            let one = names[(chapter + paragraph) % 4], two = names[(chapter * 3 + paragraph * 7) % 4]
            return "\(one) walked to Ness with \(two.split(separator: " ")[0]), number \(paragraph) of chapter \(chapter). Nothing was said there."
        }
    }

    @Test func afterOneChangeOnlyThatPieceIsAskedAbout() async throws {
        var project = try longStory()
        let asked = Asked(FakeModel(people: Self.people + ["Nils"], places: ["Ness"]))
        let reader = MemoryReader(suggester: asked)
        var last = await reader.read(project)
        #expect(asked.take().count == last.report.pieces && last.report.pieces > 10)

        for (number, new) in ["Nils came to Ness", "Kit slept", "It rained", "Ann Lee sang to Nils"].enumerated() {
            let old = number == 3 ? "It rained" : "number \(number * 5) of chapter \(number)"
            try project.rewrite(old, as: new)
            let again = await reader.read(project, cache: last.cache)
            let passages = asked.take()
            #expect(passages.count == 1 && passages[0].contains(new))
            #expect(again.report.reused == again.report.pieces - 1)
            // The same as knowing nothing and reading it all.
            let afresh = await reader.read(project)
            _ = asked.take()
            #expect(again.record == afresh.record)
            last = again
        }
        let unchanged = await reader.read(project, cache: last.cache)
        #expect(asked.take().isEmpty && unchanged.record == last.record)
    }

    /// "Pride and Prejudice", public domain. See Engine/Fixtures/README.md for the source.
    @Test func aWholeNovelIsReadAndReadAgain() async throws {
        let text = try String(contentsOf: PracticeStory.root.appending(path: "Engine/Fixtures/pride-and-prejudice.txt"), encoding: .utf8)
        let project = try PracticeStory(name: "novel", chapters: Array(("\n" + text).components(separatedBy: "\n#").dropFirst())).project
        let asked = Asked(FakeModel(
            people: ["Elizabeth Bennet", "Jane Bennet", "Mr. Darcy", "Miss Darcy", "Lady Catherine de Bourgh"], places: ["Netherfield", "Meryton"]
        ))
        let first = await MemoryReader(suggester: asked).read(project)
        #expect(asked.take().count == first.report.pieces)
        let blocks = Dictionary(uniqueKeysWithValues: project.sections.values.flatMap(\.blocks).map { ($0.id, Array($0.plainText.utf16)) })
        for mention in first.record.entities.flatMap(\.mentions) {
            #expect(blocks[mention.passage.block].map { String(decoding: $0[mention.passage.range], as: UTF16.self) } == mention.passage.quote.string)
        }
        #expect(first.record.one("Elizabeth Bennet")!.mentions.count > 500)
        // Catherine without "Lady" is one of the Bennet sisters.
        #expect(first.record.one("Lady Catherine de Bourgh")!.names.allSatisfy { !$0.judgement.reasons.contains(.usedInSameChapter) })
        #expect(first.record.certainties.allSatisfy { $0 < .certain })
        let second = await MemoryReader(suggester: asked).read(project, cache: first.cache)
        #expect(asked.take().isEmpty && second.record == first.record)
    }

    @Test func anIdentityStaysWhenAFullerNameAppears() async throws {
        var project = try Project.story("Ann sat down.", "It rained.")
        let reader = MemoryReader(suggester: FakeModel(people: ["Ann", "Ann Lee", "Ann Moe"]))
        let first = await reader.read(project)
        let ann = try #require(first.record.one("Ann")?.id)
        try project.rewrite("It rained.", as: "Ann Lee stood up.")
        let second = await reader.read(project, cache: first.cache)
        #expect(second.record.one("Ann Lee")?.id == ann)
        // The cache can be stored, and comes back whole.
        let stored = try JSONDecoder().decode(ReadingCache.self, from: JSONEncoder().encode(second.cache))
        #expect(stored == second.cache)
    }

    @Test func aMissingModelIsSaidPlainlyAndOldAnswersStillHelp() async throws {
        var project = try longStory()
        let first = await MemoryReader(suggester: FakeModel(people: Self.people, places: ["Ness"])).read(project)
        #expect(first.report.isComplete)
        try project.rewrite("number 3 of chapter 2", as: "Bo Dahl left")
        let without = await MemoryReader(suggester: nil).read(project, cache: first.cache)
        #expect(without.report.unread.count == 1 && without.report.unread[0].problem == .unavailable && without.report.unread[0].usedOlderAnswer)
        #expect(without.record.one("Bo Dahl")!.mentions.count == first.record.one("Bo Dahl")!.mentions.count + 1)
        // It is asked about as soon as a model is back.
        let asked = Asked(FakeModel(people: Self.people, places: ["Ness"]))
        _ = await MemoryReader(suggester: asked).read(project, cache: without.cache)
        #expect(!asked.take().isEmpty)
        let nothing = await MemoryReader(suggester: nil).read(project)
        // Plain rules find some of them, which is not the same as having read the book.
        #expect(nothing.record.one("Ann Lee") != nil && nothing.report.unread.count == nothing.report.pieces && !nothing.report.isComplete)
    }

    // MARK: Several passages at once

    /// Asked together or one by one, the same is found, every word goes once, and a change is asked about by itself.
    @Test func passagesAskedTogetherKeepAnAnswerEach() async throws {
        var project = try longStory()
        let model = FakeModel(people: Self.people, places: ["Ness"]), one = Asked(model), many = Asked(model, atOnce: 1_000)
        let apart = await MemoryReader(suggester: one).read(project), together = await MemoryReader(suggester: many).read(project)
        #expect(together.record == apart.record && together.report.isComplete && apart.report.isComplete)
        let small = one.take(), large = many.take()
        #expect(large.count == 6 && small.count > 12, "A chapter has some 400 words")
        #expect(large.joined(separator: "\n") == small.joined(separator: "\n"))

        try project.rewrite("number 3 of chapter 2", as: "Bo Dahl left")
        _ = await MemoryReader(suggester: many).read(project, cache: together.cache)
        let again = many.take()
        #expect(again.count == 1 && again[0].contains("Bo Dahl left") && again[0].count < large[2].count, "Not the whole chapter")
        _ = await MemoryReader(suggester: one).read(project, cache: apart.cache)
        #expect(one.take() == again)
    }

    /// What one asks by itself and what the app leaves for later are cut in the same way.
    @Test func whatIsLeftIsPutTogetherTheSameWay() async throws {
        let project = try longStory(), many = Asked(FakeModel(people: Self.people), atOnce: 150), reader = MemoryReader(suggester: many)
        let left = await reader.read(project, isAsking: false)
        #expect(left.open.flatMap(\.each).count == left.report.pieces && left.open.count < left.report.pieces)
        #expect(left.open.allSatisfy { Asking.words(in: $0.request.passage) <= 150 || $0.each.count == 1 })
        _ = await reader.read(project)
        #expect(many.take() == left.open.map(\.request.passage))
        // One that has to be alone doesn't join its neighbours, and they don't close the gap.
        let alone = left.open[0].each[1].id, other = await reader.read(project, isAsking: false, apart: [alone])
        #expect(other.open.first { $0.id == alone }?.each.count == 1)
        #expect(other.open.flatMap(\.each) == left.open.flatMap(\.each))
    }

    /// "Everybody is Liv Moe" says nothing about who is who, also when each passage has only one of them.
    @Test func filingEverybodyUnderOneIsSeenAcrossPassages() async throws {
        let project = try PracticeStoryBuilder.story(chapters: 1, paragraphs: 40) { _, paragraph in
            "That morning \(["Ann", "Bo", "Kit", "Liv Moe"][paragraph / 10]) walked along the river, and nobody else was there to see it, number \(paragraph)."
        }
        let filed = Suggestion(names: ["Ann", "Bo", "Kit"].map { .init($0, .person, sameAs: "Liv Moe") } + [.init("Liv Moe", .person)])
        let reading = await MemoryReader(suggester: Asked(atOnce: 5_000) { _ in filed }).read(project)
        #expect(["Ann", "Bo", "Kit", "Liv Moe"].allSatisfy { reading.record.one($0) != nil })
        #expect(reading.record.questions.isEmpty)
    }

    /// Together with its neighbours a passage may be refused that hold nothing wrong. They are asked about alone then.
    @Test(arguments: [ModelProblem.refused, .unreadable, .tooLong]) func aRefusalTakesNoNeighbourAlong(_ problem: ModelProblem) async throws {
        let project = try longStory(), model = FakeModel(people: Self.people, places: ["Ness"])
        let answer: @Sendable (SuggestionRequest) async throws -> Suggestion = { request in
            if request.passage.contains("number 3 of chapter 2") { throw problem }
            return try await model.suggest(request)
        }
        let one = await MemoryReader(suggester: Asked(answer)).read(project), many = await MemoryReader(suggester: Asked(atOnce: 1_000, answer)).read(project)
        #expect(many.report.unread == one.report.unread && many.report.unread.count == 1 && many.record == one.record)
    }

    @Test func aRefusalLosesOnlyThatPassage() async throws {
        let project = try longStory()
        let model = FakeModel(people: Self.people, places: ["Ness"])
        let picky = Asked { request in
            if request.passage.contains("chapter 3") { throw ModelProblem.refused }
            return try await model.suggest(request)
        }
        let reading = await MemoryReader(suggester: picky).read(project)
        #expect(!reading.report.unread.isEmpty && reading.report.unread.allSatisfy { $0.problem == .refused })
        #expect(Set(reading.report.unread.map(\.section)).count == 1)
        // Names known from elsewhere are still found in the refused chapter.
        let refused = reading.report.unread[0].section
        #expect(reading.record.one("Ann Lee")!.mentions.contains { $0.section == refused })
    }

    @Test(.timeLimit(.minutes(1))) func aModelThatNeverAnswersIsLeftAlone() async throws {
        let project = try longStory()
        let stuck = Asked { _ in
            // Never looks at being cancelled.
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                DispatchQueue.global().asyncAfter(deadline: .now() + 20) { continuation.resume() }
            }
            return Suggestion()
        }
        var limits = ReadingLimits()
        limits.timePerPiece = .milliseconds(50)
        let start = ContinuousClock.now
        let reading = await MemoryReader(suggester: stuck, limits: limits).read(project)
        #expect(ContinuousClock.now - start < .seconds(10))
        #expect(reading.report.asked == 3)
        #expect(reading.report.unread.map(\.problem).prefix(4) == [.tooSlow, .tooSlow, .tooSlow, .notAsked])
    }

    @Test func nonsenseIsSetAside() async throws {
        let project = try Project.story("Ann Lee sat by the window. Nobody spoke to her.")
        let nonsense = ["", " ", "I", "…", "Napoleon", "window", "Ann Lee sat by the window. Nobody spoke to her.", "42", "her", "Nobody"]
        let model = Asked { _ in
            Suggestion(names: nonsense.map { .init($0, .person, sameAs: "Napoleon") } + [.init("Ann Lee", .person, sameAs: String(repeating: "x", count: 5000))])
        }
        let reading = await MemoryReader(suggester: model).read(project)
        let labels = reading.record.entities.map(\.label)
        #expect(labels.contains("Ann Lee") && !labels.contains("Napoleon") && !labels.contains("window"))
        // "Nobody" only ever starts a sentence, so it is at most a question.
        #expect(reading.record.entities.filter { $0.label != "Ann Lee" }.allSatisfy { $0.kindJudgement.certainty == .question })
        #expect(reading.report.setAside.contains("Napoleon"))
    }
}
