import Foundation
import PracticeBook
import ProjectModel
import ProjectSession
import StoryFacts
import StoryMemory
import Testing
@testable import StoryReading

/// Says exactly what a test tells it about each paragraph.
private struct Told: NameSuggester {
    var names: [Suggestion.Name]
    var inside: [Suggestion.Inside] = []
    let fingerprint = "told"
    func suggest(_ request: SuggestionRequest) async throws -> Suggestion {
        Suggestion(names: names.filter { request.passage.contains($0.written) }, inside: inside.filter { request.passage.contains($0.quote) })
    }
}

@MainActor @Suite(.serialized)
struct AnswerTests {
    let desk: Desk
    init() throws { desk = try Desk() }

    /// A project with one paragraph for each text, each in a chapter of its own.
    private func open(_ chapters: [String], _ names: [Suggestion.Name], inside: [Suggestion.Inside] = []) async throws -> BookReader {
        var ids = IdentityMaker(Dice(3)), project = Project(id: ids.make(), title: "Trial")
        for text in chapters {
            let id = try project.addSection(role: .chapter, ids: &ids)
            try project.type(text, replacing: 0..<0, in: id, ids: &ids)
        }
        let model = ReadingModel(names: Told(names: names, inside: inside), phrases: PracticeSorter(PracticeSuggester()))
        let reader = BookReader(try desk.open(project), model: model, conditions: Weather(), pace: .hurried)
        try await wait { reader.isAtRest }
        return reader
    }

    private func chapter(_ number: Int, of reader: BookReader) -> SectionID { reader.session.project.outline.all[number] }

    /// Answers, sees that the question goes at once and stays away after the next reading, takes it back and answers again.
    private func settle(_ reader: BookReader, _ reply: Reply, _ isMeant: (BookQuestion) -> Bool) async throws -> BookReading {
        let asked = reader.questions.first(where: isMeant)
        let question = try #require(asked, "\(reader.questions.map(\.id))")
        let before = reader.session.project
        try reader.answer(question, reply)
        #expect(!reader.questions.contains { $0.id == question.id })
        try await wait { reader.isAtRest }
        #expect(!reader.questions.contains { $0.id == question.id })
        let after = reader.reading!
        #expect(reader.session.undoName == "Answer")
        reader.session.undo()
        #expect(reader.session.project == before)
        try await wait { reader.isAtRest }
        #expect(reader.questions.contains { $0.id == question.id })
        reader.session.redo()
        try await wait { reader.isAtRest }
        #expect(!reader.questions.contains { $0.id == question.id })
        return after
    }

    private func isWho(_ question: BookQuestion, _ isMeant: (MemoryQuestion.Subject) -> Bool) -> Bool {
        if case .who(let asked) = question.subject { isMeant(asked.subject) } else { false }
    }

    @Test func twoNamesAreOneOrTwo() async throws {
        for reply in [Reply.yes, .no] {
            let reader = try await open(
                ["Elizabeth Ardle poured the tea. Later we heard Bess sing."], [.init("Elizabeth Ardle", .person), .init("Bess", .person, sameAs: "Elizabeth Ardle")]
            )
            let reading = try await settle(reader, reply) { isWho($0) { if case .same = $0 { true } else { false } } }
            #expect(reading.record.entities.filter { $0.kind == .known(.person) }.count == (reply == .yes ? 1 : 2))
            await reader.close()
        }
    }

    @Test func somebodyWithoutANameIsKnownHereOnly() async throws {
        let text = "Pim waited for her father. August Fenn came late."
        let reader = try await open([text, "Pim saw her father again."], [
            .init("Pim", .person), .init("August Fenn", .person), .init("her father", .person, form: .implied, sameAs: "August Fenn"),
        ])
        let question = try #require(reader.questions.first { isWho($0) { if case .same = $0 { true } else { false } } })
        #expect(question.replies == [.yes])
        let reading = try await settle(reader, .yes) { $0.id == question.id }
        let august = try #require(reading.record.entities.first { $0.label == "August Fenn" })
        #expect(august.mentions.contains { $0.passage.quote == "her father" && $0.judgement == .author && $0.section == chapter(0, of: reader) })
        #expect(!august.mentions.contains { $0.passage.quote == "her father" && $0.section == chapter(1, of: reader) })
        await reader.close()
    }

    @Test func aNameIsAPersonAPlaceOrNothing() async throws {
        for reply in [Reply.kind(.person), .kind(.place), .notAName] {
            let reader = try await open(["They spoke of Ostrey. Then Ostrey was gone."], [.init("Ostrey", .person), .init("Ostrey", .place)])
            let reading = try await settle(reader, reply) { isWho($0) { if case .kind = $0 { true } else { false } } }
            switch reply {
            case .kind(let kind): #expect(reading.record.entities.first?.kind == .known(kind))
            default: #expect(reading.record.entities.isEmpty)
            }
            await reader.close()
        }
    }

    /// The text puts one place in two others.
    @Test func aPlaceIsInsideAnotherOrNot() async throws {
        for reply in [Reply.yes, .no] {
            let reader = try await open(
                ["Holm lay in Vik. Holm lay in Ness."], [.init("Holm", .place), .init("Vik", .place), .init("Ness", .place)]
            )
            func asksAboutVik(_ question: BookQuestion) -> Bool {
                isWho(question) { if case .inside(_, let outer) = $0 { reader.reading?.entity(outer)?.label == "Vik" } else { false } }
            }
            let reading = try await settle(reader, reply, asksAboutVik)
            let vik = reading.record.containments.filter { reading.entity($0.outer)?.label == "Vik" }
            #expect(vik.map(\.judgement) == (reply == .yes ? [.author] : []))
            await reader.close()
        }
    }

    @Test func wordsAboutNobodyAndFactsThatBothHold() async throws {
        let reader = try await open(
            ["Everyone liked Ilse. Ilse had green eyes. Tom looked at Mara. Her hair was red.", "Ilse had brown eyes."],
            [.init("Ilse", .person), .init("Tom", .person), .init("Mara", .person)]
        )
        _ = try await settle(reader, .saysNothing) { if case .whose = $0.subject { true } else { false } }
        let reading = try await settle(reader, .bothRight) { if case .twoFacts = $0.subject { true } else { false } }
        #expect(reading.facts.pairs.isEmpty && reading.facts.facts.count >= 2)
        await reader.close()
    }

    @Test func datesThatDoNotMatch() async throws {
        let reader = try await open(["It was Tuesday, 3 May 1926. The post was late."], [])
        let reading = try await settle(reader, .bothRight) { if case .dates = $0.subject { true } else { false } }
        #expect(reading.timeline.mismatches.isEmpty)
        await reader.close()
    }

    /// Where the file has no place for an answer, none is offered and nothing is kept.
    @Test func laterIsOnlyForNowAndWhatHasNoPlaceIsRefused() async throws {
        let reader = try await open(["Tom looked at Mara. Her hair was red."], [.init("Tom", .person), .init("Mara", .person)])
        let question = try #require(reader.questions.first), before = reader.session.project
        #expect(throws: AnswerProblem.noPlaceYet) { try reader.answer(question, .one(question.about[0])) }
        try reader.answer(question, .later)
        #expect(!reader.questions.contains(question) && reader.session.project == before)
        await reader.close()
    }

    @Test func twoPeopleWithOneName() async throws {
        let reader = try await open(["Anna sang.", "Anna slept."], [.init("Anna", .person)])
        let anna = try #require(reader.reading?.record.entities.first)
        let other = try reader.separate([anna.mentions[1].passage])
        try await wait { reader.isAtRest }
        #expect(reader.reading!.record.entities.count == 2 && reader.reading!.entity(other)?.mentions.map(\.section) == [chapter(1, of: reader)])
        #expect(reader.reading!.entity(anna.id)?.mentions.count == 1)
        await reader.close()
    }

    @Test func anAnswerAboutWordsThatAreGoneIsNotKept() async throws {
        let reader = try await open(["Tom looked at Mara. Her hair was red."], [.init("Tom", .person), .init("Mara", .person)])
        let question = try #require(reader.questions.first { $0.replies == [.saysNothing] })
        try reader.answer(question, .saysNothing)
        try await wait { reader.isAtRest }
        #expect(reader.reading!.lostAnswers.isEmpty)
        try reader.session.type("", replacing: 0..<(reader.session.project.sections[chapter(0, of: reader)]!.length - 1), in: chapter(0, of: reader))
        #expect(throws: AnswerProblem.wordsChanged) { try reader.answer(question, .saysNothing) }
        try await wait { reader.isAtRest }
        let lost = try #require(reader.reading?.lostAnswers.first)
        try reader.forget(lost.id)
        try await wait { reader.isAtRest }
        #expect(reader.reading!.lostAnswers.isEmpty && reader.session.project.decisions.isEmpty)
        await reader.close()
    }

    // MARK: Cards stay

    /// Two cards become one, and the one that was open leads to the other.
    @Test func aCardKeepsItsPlaceAndItsIdentity() async throws {
        let reader = try await open(
            ["Oskar Lind sang. Bess Ardle poured the tea. Lizzie Ardle slept."],
            [.init("Oskar Lind", .person), .init("Bess Ardle", .person), .init("Lizzie Ardle", .person)]
        )
        func labels() -> [String] { reader.reading!.order.map { reader.reading!.entity($0)!.label } }
        #expect(labels() == ["Oskar Lind", "Bess Ardle", "Lizzie Ardle"])
        let bess = reader.reading!.order[1], lizzie = reader.reading!.order[2]
        // Now the story meets them in another order, with somebody new between.
        try reader.session.type("Lizzie Ardle and Bess Ardle came in. ", replacing: 0..<0, in: chapter(0, of: reader))
        try await wait { reader.isAtRest }
        #expect(labels() == ["Oskar Lind", "Bess Ardle", "Lizzie Ardle"])
        #expect(reader.reading!.order[1...2] == [bess, lizzie])
        try reader.keep(.same("Bess Ardle", "Lizzie Ardle", in: reader.session.project.worlds[0].id))
        try await wait { reader.isAtRest }
        #expect(labels().count == 2 && reader.reading!.entity(bess) != nil && reader.reading!.entity(bess) == reader.reading!.entity(lizzie))
        reader.session.undo()
        try await wait { reader.isAtRest }
        #expect(reader.reading!.entity(bess)?.label == "Bess Ardle" && reader.reading!.entity(lizzie)?.label == "Lizzie Ardle")
        await reader.close()
    }

    @Test func somebodyConfirmedNoLongerDependsOnThisMac() async throws {
        let reader = try await open(["Oskar Lind sang. Oskar slept."], [.init("Oskar Lind", .person), .init("Oskar", .person, sameAs: "Oskar Lind")])
        let oskar = try #require(reader.reading?.order.first)
        try reader.confirm(oskar, as: .person)
        try reader.confirm(oskar, as: .person)
        let item = try #require(reader.session.project.item(oskar))
        // "Oskar" is only likely his, so it is not the author's word.
        #expect(item.name == "Oskar Lind" && item.otherNames.isEmpty && item.foundAs == .person && reader.session.project.items.count == 1)
        let without = try await readingFromNothing(reader.session.project, nil)
        #expect(without.entity(oskar)?.mentions.isEmpty == false)
        await reader.close()
    }

    @Test func whatIsConfirmedIsWhatTheAuthorSaysItIs() async throws {
        let reader = try await open(["They spoke of Ostrey. Then Ostrey was gone."], [.init("Ostrey", .person), .init("Ostrey", .place)])
        let ostrey = try #require(reader.reading?.order.first)
        #expect(reader.reading?.entity(ostrey)?.kind == .unknown)
        try reader.confirm(ostrey, as: .place)
        #expect(reader.session.project.item(ostrey)?.foundAs == .place && reader.session.undoName == "Add place")
        try await wait { reader.isAtRest }
        #expect(reader.reading?.entity(ostrey)?.kind == .known(.place) && reader.questions.isEmpty)
        await reader.close()
    }

    // MARK: Following

    @Test func passagesFollowTheirWords() async throws {
        let text = "Mara had red hair. Tom sang. Mara slept."
        let reader = try await open([text, "Tom came back."], []), session = reader.session, id = chapter(0, of: reader)
        let block = session.project.sections[id]!.blocks[0].id
        func passage(_ words: String, last: Bool = false) -> Passage {
            let range = text.range(of: words, options: last ? .backwards : [])!
            return session.project.passage(in: block, range.lowerBound.utf16Offset(in: text)..<range.upperBound.utf16Offset(in: text))!
        }
        let red = passage("red hair"), tom = passage("Tom"), first = passage("Mara"), last = passage("Mara", last: true)
        func now(_ passage: Passage) -> (words: String, start: Int, isSame: Bool, isAgain: Bool)? {
            let place = reader.place(of: passage)
            return place.passage.map { ($0.quote.string, $0.range.lowerBound, $0.block == block, place.isBeingReadAgain) }
        }
        #expect(now(red)! == ("red hair", 9, true, false))
        // Before it, and after it.
        try session.type("Once ", replacing: 0..<0, in: id)
        #expect(now(red)! == ("red hair", 14, true, true) && now(last)! == ("Mara", 34, true, true))
        // Return, right before "Tom". What follows is another paragraph now.
        try session.change("Return") { project, ids in try project.splitBlock(at: 24, in: id, ids: &ids); return nil }
        #expect(now(red)! == ("red hair", 14, true, true) && now(tom)! == ("Tom", 0, false, true) && now(last)! == ("Mara", 10, false, true))
        // The words themselves.
        try session.type("grey", replacing: 14..<17, in: id)
        #expect(now(red) == nil && now(first)! == ("Mara", 5, true, true) && now(tom)?.words == "Tom")
        for _ in 0..<3 { session.undo() }
        #expect(now(red)! == ("red hair", 9, true, false) && now(last)! == ("Mara", 29, true, false))
        // Another chapter goes to the front, and this one is as it was.
        try session.change("Move") { project, _ in try project.moveSection(chapter(1, of: reader), to: .body, at: 0); return nil }
        #expect(now(red)! == ("red hair", 9, true, false))
        await reader.close()
    }
}
