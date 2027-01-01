import Foundation
import PracticeBook
import ProjectModel
import ProjectSession
import StoryCards
import StoryFacts
import StoryMemory
import StoryTime
import Testing
@testable import StoryReading

/// Two people with one name, from the question to the card. Every story here is made up for this.
@MainActor @Suite(.serialized)
struct NamesakeTests {
    let desk: Desk
    init() throws { desk = try Desk() }

    /// A project with one paragraph for each text, each in a chapter of its own.
    private func open(_ chapters: [String], people: [String] = ["Tom"]) async throws -> BookReader {
        var ids = IdentityMaker(Dice(5)), project = Project(id: ids.make(), title: "Trial")
        for text in chapters {
            let id = try project.addSection(role: .chapter, ids: &ids)
            try project.type(text, replacing: 0..<0, in: id, ids: &ids)
        }
        return try await read(project, people)
    }

    private func read(_ project: Project, _ people: [String] = ["Tom"]) async throws -> BookReader {
        let model = ReadingModel(names: Told(names: people.map { .init($0, .person) }), phrases: PracticeSorter(PracticeSuggester()))
        let reader = BookReader(try desk.open(project), model: model, conditions: Weather(), pace: .hurried)
        try await wait { reader.isAtRest }
        return reader
    }

    private func tom(_ reader: BookReader) throws -> ItemID { try #require(reader.reading?.record.entities.first { $0.names.contains { $0.text == "Tom" } }).id }

    private func card(_ id: ItemID, _ reader: BookReader) throws -> StoryCard {
        try #require(StoryCard(id, in: reader.reading!, questions: reader.questions(about: id), lost: reader.lostAnswers, follow: reader.place) { _ in "Chapter" })
    }

    private func isShared(_ question: BookQuestion) -> Bool {
        if case .who(let asked) = question.subject, case .shared = asked.subject { true } else { false }
    }
    private func isClash(_ question: BookQuestion) -> Bool { if case .twoFacts = question.subject { true } else { false } }

    /// Whom each place of a separation means in the next reading. Nil where that is open.
    private func meant(_ separation: Separation, _ people: [ItemID], _ reader: BookReader) -> [Int?] {
        separation.places.map { place in
            for (number, id) in people.enumerated() {
                // Whoever is nobody any more leads to whoever has their places.
                if reader.reading!.record.entity(id)?.mentions.contains(where: { $0.passage == place.passage && !$0.isOpen }) == true { return number }
            }
            return nil
        }
    }

    // MARK: Telling them apart

    @Test(arguments: [
        [
            "Tom built the mill. Tom slept.", "Old Tom sat by the stove. Then Tom woke, and Ilse saw Tom go.", "They saw Tom swim. Tom laughed.",
            "Nobody liked old Tom. Tom ate.", "Later Tom left.",
        ],
        // The text knows of three, and the author may know better.
        ["They saw Tom teach his son Tom. Tom slept.", "Later Tom saw his grandson Tom.", "They saw old Tom. Then Tom ate.", "They heard young Tom sing. Tom left."],
        ["They saw old Tom scold young Tom. Then Tom left.", "Later Tom came back. Tom ate.", "Nobody liked old Tom."],
    ]) func whatIsShownIsWhatTheNextReadingSays(chapters: [String]) async throws {
        var dice = Dice(11)
        for _ in 0..<25 {
            let reader = try await open(chapters)
            for _ in 0..<3 {
                var separation = try #require(reader.separation(of: try tom(reader)))
                for _ in 0..<Int.random(in: 1...3, using: &dice) {
                    separation.say(Int.random(in: 0...min(3, separation.people.count), using: &dice), at: [Int.random(in: separation.places.indices, using: &dice)])
                }
                guard separation.isReady else { continue }
                let people = try reader.keep(separation)
                try await wait { reader.isAtRest }
                #expect(meant(separation, people, reader) == separation.places.indices.map(separation.person))
                #expect(reader.reading!.record.shared.count == 1)
            }
            await reader.close()
        }
    }

    @Test func twoHundredPlacesTakeAFewWords() async throws {
        let reader = try await open((0..<20).map { chapter in
            "Ilse called. " + (0..<10).map { "In room \(chapter * 10 + $0) they saw Tom." }.joined(separator: " ")
        })
        var separation = try #require(reader.separation(of: try tom(reader)))
        #expect(separation.places.count == 200 && !separation.isReady)
        // The last ten chapters are the other one's.
        let list = NamesakeList(separation, in: reader.reading!, follow: reader.place) { _ in "Chapter" }
        let heads = list.rows.compactMap { if case .chapter(let one) = $0 { one } else { nil } }
        #expect(heads.count == 20 && list.rows.count == 20 && heads.allSatisfy { !$0.isOpen && $0.who == .one(0) })
        for head in heads.suffix(10) { separation.say(1, at: head.places) }
        let before = reader.session.project
        let people = try reader.keep(separation)
        try await wait { reader.isAtRest }
        #expect(people.map { reader.reading!.entity($0)!.mentions.count } == [100, 100])
        reader.session.undo()
        #expect(reader.session.project == before)
        try await wait { reader.isAtRest }
        #expect(reader.reading!.record.shared.isEmpty && reader.reading!.entity(people[0])?.mentions.count == 200)
        await reader.close()
    }

    @Test func oneWordInASceneSettlesTheRestOfIt() async throws {
        let reader = try await open(["Tom built the mill.", "They saw Tom swim. Tom laughed. Tom ate."])
        var separation = try #require(reader.separation(of: try tom(reader)))
        separation.say(1, at: [1])
        #expect((0..<4).map(separation.person) == [0, 1, 1, 1] && (0..<4).map(separation.isSaid) == [false, true, false, false])
        separation.say(0, at: [3])
        #expect((0..<4).map(separation.person) == [0, 1, nil, 0])
        await reader.close()
    }

    @Test func whatIsSettledStaysThroughEditsAndOnAnotherMac() async throws {
        let reader = try await open(["Tom built the mill.", "They saw Tom swim. Tom laughed."])
        var separation = try #require(reader.separation(of: try tom(reader)))
        separation.say(1, at: [1])
        let people = try reader.keep(separation), second = reader.session.project.outline.all[1]
        try reader.session.type("In June it was warm. ", replacing: 0..<0, in: second)
        try await wait { reader.isAtRest }
        #expect(reader.reading!.entity(people[1])?.mentions.map(\.judgement.certainty) == [.certain, .likely])
        let project = reader.session.project
        await reader.close()
        // Nothing but the project goes along.
        let other = try Desk().open(project), there = BookReader(other, model: nil, conditions: Weather(), pace: .hurried)
        try await wait { there.isAtRest }
        #expect(there.reading!.entity(people[1])?.mentions.count == 2)
        #expect(there.reading!.record.shared.first?.people.count == 2)
        await there.close()
    }

    // MARK: Joining

    @Test func joiningLosesNoAnswer() async throws {
        let reader = try await open(["Tom had red hair.", "They saw Tom swim. Tom had black hair."])
        var separation = try #require(reader.separation(of: try tom(reader)))
        separation.say(1, at: [1])
        let people = try reader.keep(separation)
        try await wait { reader.isAtRest }
        let black = try #require(reader.reading!.facts(about: people[1]).first { $0.words.quote.string.contains("black") })
        try reader.keep(.fact(black.words, of: people[1], .looks))
        try await wait { reader.isAtRest }
        try reader.keep(.notAbout(black.words, people[0]))
        try await wait { reader.isAtRest }
        let before = reader.session.project
        try reader.join(people[1])
        try await wait { reader.isAtRest }
        let one = try tom(reader)
        #expect(reader.reading!.record.shared.isEmpty && reader.reading!.entity(one)?.mentions.count == 3)
        #expect(reader.reading!.entity(people[1])?.id == one)
        #expect(reader.reading!.facts(about: one).contains { $0.words == black.words && $0.judgement == .author })
        #expect(reader.lostAnswers.isEmpty && !reader.questions.contains(where: isShared))
        reader.session.undo()
        #expect(reader.session.project == before)
        try await wait { reader.isAtRest }
        #expect(reader.reading!.entity(people[1])?.mentions.count == 2 && reader.reading!.entity(people[1])?.id == people[1])
        await reader.close()
    }

    @Test func whomTheTextToldApartCanBeJoinedToo() async throws {
        let reader = try await open(["They saw old Tom scold young Tom. Old Tom had grey hair."])
        let old = try #require(reader.reading!.record.entities.first { $0.label == "old Tom" })
        let hair = try #require(reader.reading!.facts(about: old.id).first)
        try reader.keep(.fact(hair.words, of: old.id, .looks))
        try await wait { reader.isAtRest }
        try reader.join(old.id)
        try await wait { reader.isAtRest }
        let one = try tom(reader)
        #expect(reader.reading!.record.shared.isEmpty && reader.reading!.record.entities.count == 1)
        #expect(reader.reading!.facts(about: one).contains { $0.words == hair.words && $0.judgement == .author } && reader.lostAnswers.isEmpty)
        await reader.close()
    }

    // MARK: More than two

    @Test func threeAreToldApartLikeTwo() async throws {
        let reader = try await open(["They saw Tom swim. Tom had red hair.", "They heard Tom sing.", "They found Tom asleep.", "Nobody missed Tom."])
        var separation = try #require(reader.separation(of: try tom(reader)))
        #expect(separation.people.count == 1 && separation.count == 2)
        separation.say(1, at: [2])
        separation.say(2, at: [3])
        #expect(separation.people.count == 3 && separation.places.indices.map(separation.person) == [0, 0, 1, 2, 0])
        let list = NamesakeList(separation, in: reader.reading!, follow: reader.place) { "Chapter \($0)" }
        #expect(list.title == "Three people called Tom" && list.another == "Another Tom" && Set(list.names).count == 3 && !list.names.contains { $0.contains("(") })
        // Somebody nobody is meant by any more is not kept.
        var fewer = separation
        fewer.say(1, at: [3])
        #expect(fewer.people.count == 2)
        let before = reader.session.project, people = try reader.keep(separation)
        try await wait { reader.isAtRest }
        #expect(reader.reading!.record.shared.first?.people == people && meant(separation, people, reader) == [0, 0, 1, 2, 0])
        // Two of them are one after all, and the third stays who that is.
        let menu = try card(people[1], reader).corrections
        #expect(menu.map(\.answer) == [
            .tellApart(people[1]), .join(people[1], with: people[0]), .join(people[1], with: people[2]), .join(people[1], with: nil),
        ])
        #expect(Set(menu.map(\.title)).count == 4)
        let words = try #require(reader.session.project.passage(in: separation.places[3].passage.block, 0..<21))
        try reader.keep(.fact(words, of: people[2], .habits))
        try await wait { reader.isAtRest }
        try reader.join(people[2], with: people[1])
        try await wait { reader.isAtRest }
        #expect(reader.reading!.record.shared.first?.people == [people[0], people[1]] && meant(separation, people, reader) == [0, 0, 1, 1, 0])
        #expect(reader.reading!.facts(about: people[1]).contains { $0.words == words && $0.judgement == .author } && reader.lostAnswers.isEmpty)
        reader.session.undo()
        reader.session.undo()
        reader.session.undo()
        #expect(reader.session.project == before)
        await reader.close()
    }

    @Test func oneMoreThanTheTextKnows() async throws {
        let reader = try await open(["They saw Tom teach his grandson Tom. Tom had red hair.", "They heard Tom sing.", "They found old Tom asleep.", "Nobody missed Tom."])
        var separation = try #require(reader.separation(of: try tom(reader)))
        #expect(!separation.isNew && separation.people.count == 2)
        let place = try #require(separation.places.indices.last)
        separation.say(2, at: [place])
        let people = try reader.keep(separation)
        try await wait { reader.isAtRest }
        #expect(reader.reading!.record.shared.first?.people == people && people.count == 3)
        #expect(meant(separation, people, reader) == separation.places.indices.map(separation.person))
        #expect((0..<2).map(separation.person) == [0, 1])
        // Whom the text told apart can be joined with one of the others too.
        try reader.join(people[1], with: people[0])
        try await wait { reader.isAtRest }
        #expect(reader.reading!.record.shared.first?.people == [people[0], people[2]] && reader.lostAnswers.isEmpty)
        try reader.join(people[2])
        try await wait { reader.isAtRest }
        #expect(reader.reading!.record.shared.isEmpty && reader.reading!.entity(people[0])?.mentions.count == separation.places.count)
        await reader.close()
    }

    @Test func threeAreAskedAbout() async throws {
        let reader = try await open(["There were three Toms in the mill.", "They saw old Tom swim. Then Tom left."]), id = try tom(reader)
        let asked = try #require(try card(id, reader).question)
        #expect(asked.words == "Is Tom one person or three?" && asked.answers.map(\.title) == ["One person", "Three people…"])
        // The menu only says what the author may say. How many they are stands over the page that opens.
        #expect(try card(id, reader).tellApart?.title == "Somebody else is called Tom too…")
        let list = NamesakeList(try #require(reader.separation(of: id)), in: reader.reading!, follow: reader.place) { _ in "Chapter" }
        #expect(list.title == "Three people called Tom")
        await reader.close()
    }

    // MARK: Asking

    @Test func whoComesBeforeWhatDoesNotMatch() async throws {
        let reader = try await open(["They saw Tom swim. Tom had red hair.", "Nobody liked old Tom. Old Tom had black hair."])
        let id = try tom(reader), question = try #require(reader.questions(about: id).first(where: isShared), "\(reader.questions.map(\.id))")
        #expect(!reader.questions.contains(where: isClash))
        let asked = try #require(try card(id, reader).question)
        #expect(asked.words == "Is Tom one person or two?" && asked.quotes.count == 2 && asked.answers.map(\.title) == ["One person", "Two people…"])
        #expect(throws: AnswerProblem.notAnAnswer) { try reader.answer(question, .several) }
        // One person: now it is a contradiction.
        try reader.answer(question, .onlyOne)
        try await wait { reader.isAtRest }
        #expect(reader.questions.contains(where: isClash) && !reader.questions.contains(where: isShared))
        reader.session.undo()
        try await wait { reader.isAtRest }
        // The same if they don't want to be asked.
        try reader.answer(try #require(reader.questions.first(where: isShared)), .notThisOne)
        try await wait { reader.isAtRest }
        #expect(reader.questions.contains(where: isClash) && !reader.questions.contains(where: isShared))
        reader.session.undo()
        try await wait { reader.isAtRest }
        // Two people: nothing is wrong, and nothing is asked.
        let separation = try #require(reader.separation(of: id))
        #expect(separation.people.map(\.byname) == [nil, "old Tom"] && separation.person(at: 2) == 1 && separation.isReady)
        try reader.keep(separation)
        try await wait { reader.isAtRest }
        #expect(!reader.questions.contains(where: isClash) && !reader.questions.contains(where: isShared))
        // The words of the book go on naming whoever the author meant by them.
        #expect(reader.reading!.record.shared[0].people.map { reader.reading!.entity($0)!.label } == ["Tom", "old Tom"])
        await reader.close()
    }

    @Test func aPlainClashIsStillAClash() async throws {
        let reader = try await open(["They saw Tom swim. Tom had red hair.", "Tom had black hair."])
        #expect(reader.questions.contains(where: isClash) && !reader.questions.contains(where: isShared))
        // Told apart from the menu, it starts from the two that don't match.
        let separation = try #require(reader.separation(of: try tom(reader)))
        #expect(separation.places.indices.map(separation.person) == [0, 0, 1])
        await reader.close()
    }

    @Test func whatNobodyKnowsIsOnNoCardAndAskedOnce() async throws {
        let reader = try await open(["They saw old Tom scold young Tom.", "Then Tom came in. Tom had red hair. Tom was a miller."])
        let record = reader.reading!.record, shared = try #require(record.shared.first), rest = try #require(shared.rest)
        #expect(shared.people.allSatisfy { reader.reading!.facts(about: $0).isEmpty } && reader.reading!.facts(about: rest).isEmpty)
        for case .whose(let fact) in reader.questions.map(\.subject) { #expect(fact.candidates == shared.people.map(Who.item)) }
        let which = try #require(reader.questions.first { if case .who(let one) = $0.subject, case .meant = one.subject { true } else { false } })
        let asked = try #require(try card(rest, reader).question)
        #expect(asked.words == "Which Tom is this?" && asked.answers.map(\.title) == ["Old Tom", "Young Tom"])
        try reader.answer(which, .one(shared.people[1]))
        try await wait { reader.isAtRest }
        #expect(reader.reading!.entity(rest) == nil && reader.reading!.entity(shared.people[1])?.mentions.count == 4)
        #expect(!reader.reading!.facts(about: shared.people[1]).isEmpty)
        await reader.close()
    }

    // MARK: Lists

    @Test func eachHasSomethingToBeToldApartBy() async throws {
        let reader = try await open(["They saw Tom swim. Tom had red hair.", "Then Tom came in. Tom had black hair.", "Nobody saw Ilse."], people: ["Tom", "Ilse"])
        var separation = try #require(reader.separation(of: try tom(reader)))
        separation.say(1, at: [2, 3])
        let people = try reader.keep(separation)
        try await wait { reader.isAtRest }
        func list() -> [CastList.Entry] {
            CastList(reader.reading, ReadingWords(reader.reading, reader.progress, isPaused: false) { "\($0)" }) { _ in "Chapter" }.rows.compactMap(\.entry)
        }
        let entries = people.compactMap { id in list().first { $0.item == id } }
        #expect(entries.map(\.name) == ["Tom", "Tom"] && Set(entries.map(\.line)).count == 2)
        #expect(entries[0].line.contains("red") && entries[1].line.contains("black"), "\(entries.map(\.line))")
        #expect(!list().contains { $0.name.contains("(") })
        let menu = try card(people[1], reader).corrections
        #expect(menu.map(\.answer) == [.tellApart(people[1]), .join(people[1], with: people[0])] && menu[1].title.hasPrefix("This is the same person as Tom, “"))
        #expect(try card(people[1], reader).line.hasPrefix("Person · “"))
        await reader.close()
    }

    @Test func aPlaceWhoseNameIsGoneIsNoLostAnswer() async throws {
        let reader = try await open(["Tom built the mill.", "They saw Tom swim. Tom laughed."])
        var separation = try #require(reader.separation(of: try tom(reader)))
        separation.say(1, at: [1, 2])
        separation.say(0, at: [0])
        try reader.keep(separation)
        try await wait { reader.isAtRest }
        for section in reader.session.project.outline.all {
            let length = reader.session.project.sections[section]!.plainText.utf16.count
            try reader.session.type("It rained.", replacing: 0..<max(0, length - 1), in: section)
        }
        try await wait { reader.isAtRest }
        #expect(reader.lostAnswers.isEmpty)
        await reader.close()
    }
}
