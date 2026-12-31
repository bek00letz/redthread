import PracticeStories
import ProjectModel
import StoryMemory
import Testing

/// Two people with one name. Every story here is made up for this.
struct SharedNameTests {
    private func read(_ project: Project, _ answers: [AuthorAnswer] = [], people: [String] = ["Tom"]) async -> StoryRecord {
        await MemoryReader(suggester: FakeModel(people: people)).read(project, answers: answers).record
    }

    private func isShared(_ record: StoryRecord) -> Bool {
        record.questions.contains { if case .shared = $0.subject { true } else { false } }
    }

    @Test func aHoleTellsNobodyApart() async throws {
        let record = await read(try .story("Tom swept the yard. [Tom showed his grandson Tom how to mend a net.] Tom was tired."))
        #expect(record.shared.isEmpty && !isShared(record))
        #expect(record.entities.first { $0.names.contains { $0.text == "Tom" } }?.mentions.count == 2)
    }

    // MARK: The text says so

    @Test(arguments: [
        "The younger Tom swept the yard. Tom watched the road.",
        "Tom sat by the stove. Tom the younger swept the yard.",
        "Old Tom sat by the stove. Young Tom swept the yard.",
        "Tom showed his grandson Tom how to mend a net.",
        "Tom lived with his uncle, also called Tom.",
        "There were two Toms in the mill. Old Tom kept the books.",
        "Tom Marsh Sr. built the mill. Tom Marsh Jr. sold it.",
    ]) func whatTheTextKeepsApartNeedsNoQuestion(text: String) async throws {
        let record = await read(try .story(text), people: ["Tom", "Tom Marsh"])
        let name = try #require(record.shared.first)
        #expect(record.shared.count == 1 && name.people.count == 2 && !isShared(record))
        #expect(name.people.allSatisfy { record.entity($0)?.mentions.isEmpty == false || $0 == name.bare })
    }

    @Test(arguments: [
        // One man may be young in one chapter and old in another.
        ["Young Tom swept the yard.", "Old Tom sat by the stove."],
        ["There were two Toms in the mill. Tom swept the yard."],
        ["Tom swept the yard. Nobody spoke of the other Tom."],
    ]) func whatOnlyLooksLikeTwoIsAsked(chapters: [String]) async throws {
        let record = await read(try PracticeStory(name: "test", chapters: chapters).project)
        #expect(record.shared.isEmpty && isShared(record))
        let project = try PracticeStory(name: "test", chapters: chapters).project
        #expect(!isShared(await read(project, [.onlyOne("Tom", in: project.world)])))
    }

    @Test(arguments: [
        "Old Tom sat by the stove. Tom was tired.",
        "Her grandson Tom swept the yard. Tom was tired.",
        "The older Tom got, the less he said. Tom was tired.",
        "Tom Marsh Jr. sold the mill. Tom was tired.",
        "An old Tom would have laughed. Tom was tired.",
    ]) func oneWordAloneAsksNothing(text: String) async throws {
        let record = await read(try .story(text), people: ["Tom", "Tom Marsh"])
        #expect(record.shared.isEmpty && !isShared(record))
    }

    @Test(arguments: [
        ("Tom built the mill. Tom taught his son Tom. Years later Tom saw his grandson Tom.", 3),
        ("Tom asked his father Tom, and Tom asked his grandfather Tom.", 3),
        // The same two from either end.
        ("Tom taught his grandson Tom. Later Tom asked his grandfather Tom.", 2),
        ("Tom Marsh Sr. built the mill. Tom Marsh Jr. sold it. Tom Marsh III bought it back.", 3),
        ("There were three Toms in the mill. Old Tom slept, and young Tom swept. Then Tom came in.", 3),
        ("Tom taught his son Tom. Tom envied his uncle Tom. Later Tom saw his grandson Tom.", 4),
    ]) func familiesUseANameAgainAndAgain(text: String, count: Int) async throws {
        let record = await read(try .story(text), people: ["Tom", "Tom Marsh"]), name = try #require(record.shared.first)
        #expect(record.shared.count == 1 && name.people.count == count && !isShared(record), "\(name)")
        #expect(Set(name.people).count == count && name.people.allSatisfy { record.entity($0) != nil || $0 == name.bare })
    }

    @Test func whoCannotAllBeKnownIsAsked() async throws {
        for (text, count) in [("There were three Toms in the mill. Old Tom slept.", 3), ("Nobody spoke of the third Tom. Tom slept.", 3), ("There were two Toms in the mill. Tom slept.", 2)] {
            let record = await read(try .story(text)), tom = try #require(record.one("Tom"))
            #expect(record.shared.isEmpty && record.questions.contains { $0.subject == .shared(tom.id, count) }, "\(text)")
        }
    }

    @Test func ofThreeOnlyTheOldestIsOld() async throws {
        let record = await read(try PracticeStory(name: "test", chapters: [
            "Tom taught his son Tom. Years later Tom saw his grandson Tom.", "They saw old Tom asleep.", "They saw young Tom asleep.",
        ]).project)
        let name = try #require(record.shared.first)
        #expect(name.sides[.elder] == name.people[0] && name.sides[.younger] == nil && name.rest != nil)
        // "Young Tom" may be the son or the grandson.
        #expect(record.entity(name.rest!)!.mentions.contains { $0.side == .younger && $0.isOpen })
        #expect(record.entity(name.people[0])!.mentions.contains { $0.side == .elder && !$0.isOpen })
    }

    @Test func twoTomsAreNobodyCalledToms() async throws {
        let project = try Project.story("There were two Toms in the mill. They saw old Tom asleep, and then Tom woke. Later they heard Tom sing.")
        let record = await MemoryReader(suggester: nil).read(project).record
        #expect(!record.entities.contains { $0.names.contains { $0.text == "Toms" } } && record.shared.count == 1)
    }

    @Test func aWordAloneIsRememberedForLater() async throws {
        let record = await read(try .story("Old Tom sat by the stove. Tom was tired."))
        let tom = try #require(record.one("Tom"))
        #expect(tom.label == "Tom" && tom.mentions.count == 2)
        #expect(record.hints[tom.id]?.map(\.quote.string) == ["Old Tom"])
    }

    @Test func surnamesThatLookLikeSuchWordsStayNames() async throws {
        let record = await read(try .story("Ilse Young met Greta Little. Little laughed. Young did not."), people: ["Ilse Young", "Greta Little"])
        #expect(Set(record.entities.map(\.label)) == ["Ilse Young", "Greta Little"] && record.shared.isEmpty)
    }

    // MARK: Who is meant where

    @Test func eachPlaceGoesToWhomItsWordsName() async throws {
        let project = try Project.story(
            "Tom built the mill.", "Tom showed his grandson Tom how to mend a net.", "Old Tom slept.", "The rain fell on Tom."
        )
        let record = await read(project), name = try #require(record.shared.first)
        func who(_ words: String) throws -> (entity: StoryEntity, mention: Mention) { try #require(record.mention(at: project.passage(words))) }
        let built = try who("Tom built"), elder = built.entity
        #expect(built.mention.judgement.certainty == .likely)
        let old = try who("Old Tom").entity
        #expect(elder.id == name.before && old.id == elder.id)
        #expect(name.introductions.values.map(\.quote.string) == ["his grandson Tom"])
        // Nobody knows which of them the rain fell on.
        let open = try who("Tom.")
        #expect(open.mention.isOpen && record.questions.contains { if case .meant(open.entity.id, _) = $0.subject { true } else { false } })
    }

    @Test func whoIsUnclearIsNobodysCard() async throws {
        let project = try Project.story("Old Tom scolded young Tom. Tom laughed.", "Tom went home.")
        let record = await read(project), name = try #require(record.shared.first), rest = try #require(name.rest)
        #expect(name.people.compactMap { record.entity($0)?.mentions.count } == [1, 1])
        #expect(record.entity(rest)?.mentions.count == 2 && record.entity(rest)!.mentions.allSatisfy { $0.isOpen })
        #expect(name.people.compactMap { record.entity($0)?.label } == ["Old Tom", "young Tom"])
    }

    @Test func whatTheAuthorSaysCountsNearby() async throws {
        let project = try Project.story("Tom built the mill. Tom slept.", "Tom swept the yard. Tom slept. Tom ate.", "Then Tom went home.")
        var ids = IdentityMaker()
        let other: ItemID = ids.make()
        let record = await read(project, [.mention(project.passage("Tom", 2), is: other)])
        let first = try #require(record.shared.first?.bare)
        #expect(record.entity(other)?.mentions.count == 3 && record.entity(first)?.mentions.count == 3)
        #expect(record.entity(other)?.mentions.map(\.judgement.certainty) == [.certain, .likely, .likely])
        #expect(!record.entities.contains { $0.mentions.contains { $0.isOpen } })
        // Both in one scene, and nothing says who the third is.
        let mixed = await read(project, [
            .mention(project.passage("Tom", 2), is: other), .mention(project.passage("Tom", 3), is: first),
        ])
        #expect(mixed.mention(at: project.passage("Tom", 4))?.mention.isOpen == true)
    }

    @Test func theAuthorSaysWhoIsOld() async throws {
        let project = try Project.story("Tom built the mill.", "Old Tom slept.", "Tom swept the yard.", "Old Tom woke.")
        var ids = IdentityMaker()
        let other: ItemID = ids.make()
        let record = await read(project, [.mention(project.passage("Old Tom"), is: other)])
        #expect(record.mention(at: project.passage("Old Tom", 1))?.entity.id == other)
        #expect(record.mention(at: project.passage("Tom built"))?.entity.id != other)
    }

    /// The one rule, by itself.
    @Test func whatIsNotSaidStaysOpen() {
        var ids = IdentityMaker()
        let chapter: SectionID = ids.make()
        func place(_ scene: Int, _ start: Int, side: Side? = nil, settled: Int? = nil) -> Namesakes.Place {
            Namesakes.Place(spot: .init(scene: scene, paragraph: scene, start: start), section: chapter, side: side, settled: settled)
        }
        let two = Namesakes(bare: nil, sides: [.elder: 0, .younger: 1])
        #expect(two.guesses([place(0, 0, side: .elder), place(0, 9), place(1, 0)], people: 2) == [.shown(0), .alone(0), .alone(0)])
        #expect(two.guesses([place(0, 0, side: .elder), place(0, 9, side: .younger), place(0, 20)], people: 2) == [.shown(0), .shown(1), .open])
        #expect(two.guesses([place(0, 0, settled: 1), place(0, 9), place(1, 0, settled: 0), place(1, 9)], people: 2) == [.settled(1), .near(1), .settled(0), .near(0)])
    }

    @Test func theSameTextGivesTheSamePeople() async throws {
        let project = try Project.story("Old Tom scolded young Tom.", "Tom went home.")
        let reader = MemoryReader(suggester: FakeModel(people: ["Tom"]))
        let first = await reader.read(project), again = await reader.read(project, cache: first.cache)
        #expect(first.record == again.record)
        #expect(await reader.read(project).record.shared == first.record.shared)
    }
}
