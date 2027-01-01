import Foundation
import InventedText
import PracticeBook
import ProjectModel
import ProjectSession
import StoryCards
import StoryFacts
import StoryMemory
import Testing
@testable import StoryReading

@MainActor @Suite(.serialized)
struct CardTests {
    let desk: Desk
    init() throws { desk = try Desk() }

    /// The invented book, read by the rules alone.
    private func open() async throws -> (session: ProjectSession, reader: BookReader) {
        let session = try desk.open(try InventedText.cast()), reader = BookReader(session, nil)
        try await wait { reader.isAtRest }
        return (session, reader)
    }

    @Test("Somebody who comes up often without anything being said about them can be asked about, until the author says something or doesn't want to")
    func littleKnown() async throws {
        var ids = IdentityMaker(), project = Project(id: ids.make(), title: "Boats")
        let section = try project.addSection(role: .chapter, title: "One", ids: &ids), header = try #require(project.sections[section]?.header)
        let scenes = [[
            "“You are late,” said Marek.", "The door was open, and Marek did not look up.", "In the evening Marek counted the boats.",
            "“Papers,” said Jorrit.", "“These are old,” said Jorrit.", "“They are not,” said Greta.", "“Go on, then,” said Jorrit.", "“Quickly,” said Jorrit.",
            "Marek went to Larkhouse in the rain.", "A ship from Ostrey came in.",
        ], [
            "“Not tonight,” said Marek.", "“Then when?” said Greta.", "The wind stood in Larkhouse.", "Nobody had lit the lamp in Larkhouse.", "Larkhouse was cold.",
            "“They say it rains in Ostrey,” said Greta.", "The letter came from Ostrey.", "The oil from Ostrey was dear.",
        ]]
        try project.setSection(ProjectSection(header: header, scenes: scenes.map { ProjectScene(id: ids.make(), blocks: $0.map { TextBlock(id: ids.make(), text: ExactString($0)) }) }))
        let session = try desk.open(project), reader = BookReader(session, nil)
        func names() -> [String] { reader.littleKnown.map(\.name) }
        #expect(names().isEmpty, "Nothing was read yet")
        try await wait { reader.isAtRest }
        // Greta comes up too seldom, Jorrit in one scene only, and nobody in the story is ever in Ostrey.
        #expect(names() == ["Marek", "Larkhouse"])
        let marek = try #require(reader.littleKnown.first)
        #expect(marek.passage.quote == "Marek" && marek.section == section)

        try reader.leaveAlone(marek.id)
        #expect(names() == ["Larkhouse"] && session.project.decisions.map(\.kind) == [.neverAsk] && session.project.item(marek.id) == nil)
        try await wait { reader.isAtRest }
        #expect(names() == ["Larkhouse"] && reader.lostAnswers.isEmpty && list(session, reader).rows.contains { $0.entry?.name == "Marek" }, "They are only not asked about")
        session.undo()
        #expect(names() == ["Marek", "Larkhouse"])

        try reader.confirm(marek.id, as: .person)
        #expect(names().contains("Marek"))
        try session.addPin(.note("He can’t swim."), at: PinPlace(x: 0, y: 0), belongingTo: [.item(marek.id)])
        #expect(names() == ["Larkhouse"], "The author said something")
        // In the invented book everybody has something on their card, or comes up too seldom. Only one place is left.
        let (_, other) = try await open()
        #expect(other.littleKnown.map(\.name) == ["Vell"])
    }

    @Test("Nobody is asked about while the book says things that may be about them")
    func whatMayBeTheirsIsSomething() async throws {
        let (session, reader) = try await open()
        let section = try #require(session.project.outline.sections(in: .body).first { session.project.sections[$0]?.plainText.contains("Ilse Brandt kept") ?? false })
        let start = try #require(session.project.sections[section]?.plainText.onlyPlace(of: "Ilse Brandt kept")).lowerBound
        // With a gull before her, "She had grey eyes" is a question.
        try session.type("Begun A gull. ", replacing: start..<start, in: section)
        try await wait { reader.isAtRest && reader.isCurrent }
        let ilse = try #require(reader.reading?.record.entities.first { $0.label == "Ilse Brandt" })
        #expect(reader.reading?.facts(about: ilse.id).count == 1)
        #expect(reader.littleKnown.map(\.name) == ["Vell"])
        try reader.leaveAlone(#require(reader.littleKnown.first).id)
        #expect(reader.littleKnown.isEmpty)
    }

    private func chapter(_ session: ProjectSession) -> (SectionID) -> String {
        { Contents(session.project).fullName(of: $0, in: session.project) }
    }

    private func words(_ reader: BookReader) -> ReadingWords { ReadingWords(reader.reading, reader.progress, isPaused: reader.isPaused) { "\($0)" } }

    private func list(_ session: ProjectSession, _ reader: BookReader) -> CastList { CastList(reader.reading, words(reader), chapter: chapter(session)) }

    private func card(_ id: ItemID, _ session: ProjectSession, _ reader: BookReader, visit: CardVisit? = nil, at point: SectionID? = nil) -> StoryCard? {
        reader.reading.flatMap {
            StoryCard(id, in: $0, questions: visit?.questions(of: reader.questions(about: id)) ?? reader.questions(about: id), at: point, follow: reader.place, chapter: chapter(session))
        }
    }

    private func id(_ name: String, _ reader: BookReader) throws -> ItemID {
        try #require(reader.reading!.record.entities.first { $0.names.contains { $0.text == name } }, "\(reader.reading!.record.entities.map(\.label))").id
    }

    private func facts(_ card: StoryCard?) -> [StoryCard.Words] {
        (card?.rows ?? []).compactMap { if case .words(let words) = $0, case .fact = words.id { words } else { nil } }
    }

    @Test func theListHasPeopleThenPlacesThenTheRest() async throws {
        let (session, reader) = try await open(), list = list(session, reader)
        #expect(list.rows.compactMap(\.heading).prefix(2) == ["People", "Places"])
        #expect(Set(list.rows.map(\.id)).count == list.rows.count)
        #expect(Set(list.rows.compactMap { $0.entry?.item }) == Set(reader.reading!.record.entities.map(\.id)))
        let ilse = try #require(list.rows.compactMap(\.entry).first { $0.name.hasPrefix("Ilse") })
        #expect(ilse.line == "First in Chapter 1 · The lamp")
        await session.close()
    }

    @Test func aCardSaysTheFactsEachWithItsChapterAndThenWhereTheNameStands() async throws {
        let (session, reader) = try await open(), card = try #require(try card(id("Tobin", reader), session, reader))
        #expect(card.name == "Tobin" && card.line == "Person")
        // "Her brother Tobin was a baker in Vell": the words before the name don't hide what he is.
        #expect(facts(card).contains { $0.text.hasPrefix("a baker") && $0.sentence == "Her brother Tobin was a baker in Vell." })
        let hair = try #require(facts(card).first { $0.text == "black hair" })
        #expect(hair.line == "Chapter 2 · What the tide left" && hair.sentence == "Tobin had black hair, and salt in it." && !hair.isAuthors)
        #expect(hair.place.passage.map(session.project.stillReads) == true)
        // The one name is over the card already, so it isn't said again.
        #expect(card.rows.first?.id == .heading("Looks") && card.rows.map(\.id).contains([.heading("In the book"), .name("Tobin")]) && Set(card.rows.map(\.id)).count == card.rows.count)
        let nurse = try #require(facts(try self.card(id("Ilse", reader), session, reader)).first { $0.text.hasPrefix("a nurse") })
        #expect(nurse.line == "Earlier · Chapter 3 · A coat on the hook")
        await session.close()
    }

    @Test func aPlaceSaysWhatWasNotFound() async throws {
        let (session, reader) = try await open()
        #expect(try card(id("Larkhouse", reader), session, reader)!.rows.contains(.note("Nothing found about sound.")))
        #expect(try card(id("Ostrey", reader), session, reader)!.rows.contains(.note("Nothing found about look, light, sound or smell.")))
        await session.close()
    }

    @Test func aPlaceLeadsToWhatItIsInAndWhatItHolds() async throws {
        var project = try InventedText.cast(), ids = IdentityMaker(Dice(7))
        let section = try project.addSection(role: .chapter, ids: &ids)
        try project.type("Larkhouse stood in Vell. Ilse went to Larkhouse, and Tobin went to Vell.", replacing: 0..<0, in: section, ids: &ids)
        let session = try desk.open(project), reader = BookReader(session, nil)
        try await wait { reader.isAtRest }
        let house = try id("Larkhouse", reader), town = try id("Vell", reader)
        if let question = reader.questions(about: house).first(where: { $0.replies.contains(.yes) && Set($0.about) == [house, town] }) {
            try reader.answer(question, .yes)
            try await wait { reader.isAtRest }
        }
        func leads(_ from: ItemID) -> [ItemID] { card(from, session, reader)!.rows.compactMap { if case .card(let id, _, _) = $0 { id } else { nil } } }
        #expect(leads(house) == [town] && leads(town) == [house])
        await session.close()
    }

    /// The project opened on another Mac, where the file of one chapter is damaged.
    private func open(_ project: Project, damaging section: SectionID) async throws -> (session: ProjectSession, desk: Desk) {
        let desk = try Desk()
        await (try desk.open(project)).close()
        let place = desk.url.appending(path: "\(project.id).project"), all = FileManager.default.enumerator(at: place, includingPropertiesForKeys: nil)!
        let file = try #require(all.lazy.compactMap { $0 as? URL }.first { $0.lastPathComponent.hasPrefix("\(section)") })
        try Data("{".utf8).write(to: file)
        return (try desk.open(project), desk)
    }

    // MARK: Two sentences that don't match

    private enum Way: CaseIterable { case bothRight, dismissed, notTheirs, misread }

    /// Whatever is true when nothing is wrong, it is said once: the question is gone at once, after the next reading, after
    /// writing around it and in the reopened book. An undo brings it back, and other words are another matter.
    @Test(arguments: [
        ("Everyone liked Mara. Mara had green eyes.\nMara had brown eyes.", ["green eyes", "brown eyes"]),
        ("In 1920 Mara was twenty-five. Mara was born in 1902.", ["1902", "twenty-five"]),
    ])
    func aFalseAlarmIsOverOnceItIsSaid(_ text: String, _ sides: [String]) async throws {
        var ids = IdentityMaker(Dice(5)), project = Project(id: ids.make(), title: "Trial")
        let section = try project.addSection(role: .chapter, ids: &ids), isAge = sides[0] == "1902"
        try project.type(text + "\nMara laughed.", replacing: 0..<0, in: section, ids: &ids)
        let model = ReadingModel(names: Told(names: [.init("Mara", .person)]), phrases: PracticeSorter(PracticeSuggester()))
        for way in Way.allCases {
            let desk = try Desk(), session = try desk.open(project), reader = BookReader(session, model: model, conditions: Weather(), pace: .hurried)
            try await wait { reader.isAtRest }
            let mara = try id("Mara", reader), before = session.project
            func question(_ reader: BookReader, _ session: ProjectSession) -> CardQuestion? {
                let doubts = reader.questions(about: mara).filter {
                    switch $0.subject { case .twoFacts, .dates: true; case .who, .whose, .family, .countedFrom: false }
                }
                return StoryCard(mara, in: reader.reading!, questions: doubts, follow: reader.place, chapter: chapter(session))?.question
            }
            let asked = try #require(question(reader, session))
            #expect(asked.quotes.map(\.sentence.words) == sides && asked.asksToChange && asked.answers.map(\.title) == ["Both are right"])
            // The sentence leads to its row, where "…" has the rest. An age has none.
            let row = facts(card(mara, session, reader)).first { $0.id == asked.quotes[1].row }
            #expect(row?.text == (isAge ? nil : sides[1]))
            switch way {
            case .bothRight: try reader.answer(asked.question, .bothRight)
            case .dismissed: try reader.answer(asked.question, asked.dismissal.reply)
            case .notTheirs, .misread:
                let words = try #require(asked.quotes[1].place.passage)
                let said = row?.corrections[way == .notTheirs ? 0 : 1].answer ?? .facts([way == .notTheirs ? .notAbout(words, mara) : .notAFact(words)])
                if case .facts(let answers) = said { try reader.keep(answers) }
            }
            #expect(session.project.decisions.map(\.kind) == [[.stillFits], [.neverAsk], [.notAbout], [.misread]][Way.allCases.firstIndex(of: way)!])
            #expect(session.undoName == "Answer" && question(reader, session) == nil, "at once")
            try await wait { reader.isAtRest }
            #expect(question(reader, session) == nil, "after the next reading, \(way)")
            // Only what was said to be wrong leaves the card, and the book itself is not touched.
            if !isAge { #expect(facts(card(mara, session, reader)).contains { $0.text == sides[1] } == [.bothRight, .dismissed].contains(way)) }
            #expect(session.project.sections == before.sections)

            session.undo()
            #expect(session.project == before)
            try await wait { reader.isAtRest }
            #expect(question(reader, session)?.id == asked.id)
            session.redo()
            try session.type("Oh. ", replacing: 0..<0, in: section)
            try await wait { reader.isAtRest }
            #expect(question(reader, session) == nil, "after writing, \(way)")
            let written = session.project
            await session.close()

            let again = try desk.open(project), fresh = BookReader(again, model: model, conditions: Weather(), pace: .hurried)
            try await wait { fresh.isAtRest }
            #expect(again.project.decisions == written.decisions && question(fresh, again) == nil, "in the reopened book, \(way)")
            if way == .dismissed {
                let place = Range((again.project.sections[section]!.plainText as NSString).range(of: isAge ? "twenty-five" : "brown"))!
                try again.type(isAge ? "twenty-six" : "black", replacing: place, in: section)
                try await wait { fresh.isAtRest }
                #expect(question(fresh, again) != nil, "with other words")
            }
            await again.close()
        }
    }

    /// Red hair that is a wig in a box is no contradiction, and still something about them.
    @Test func hairThatIsAThingIsNoContradiction() async throws {
        let (session, reader) = try await open(), tobin = try id("Tobin", reader)
        try reader.keep(.fact(try passage("red hair", session), of: tobin, .looks))
        try await wait { reader.isAtRest }
        #expect(!reader.reading!.facts.pairs.isEmpty)
        try reader.keep(.fact(try passage("red hair", session), of: tobin, .belongings))
        try await wait { reader.isAtRest }
        #expect(reader.reading!.facts.pairs.isEmpty && facts(card(tobin, session, reader)).contains { $0.text == "red hair" })
        await session.close()
    }

    // MARK: Words that are gone

    private func gone(_ id: ItemID, _ session: ProjectSession, _ reader: BookReader) -> [LostWords] {
        (StoryCard(id, in: reader.reading!, questions: [], lost: reader.lostAnswers, follow: reader.place, chapter: chapter(session))?.rows ?? [])
            .compactMap { if case .lost(let words) = $0 { words } else { nil } }
    }

    private func goneFromTheList(_ session: ProjectSession, _ reader: BookReader) -> [LostWords] {
        CastList(reader.reading, words(reader), lost: reader.lostAnswers, chapter: chapter(session)).rows
            .compactMap { if case .lost(let words) = $0 { words } else { nil } }
    }

    private func replace(_ words: String, with new: String, _ session: ProjectSession, _ reader: BookReader) async throws {
        for id in session.project.outline.all {
            let place = (session.project.sections[id]!.plainText as NSString).range(of: words)
            guard place.location != NSNotFound else { continue }
            try session.type(new, replacing: Range(place)!, in: id)
            return try await wait { reader.isAtRest }
        }
        Issue.record("\(words) is nowhere")
    }

    private func passage(_ words: String, _ session: ProjectSession) throws -> Passage {
        for id in session.project.outline.all {
            let place = (session.project.sections[id]!.plainText as NSString).range(of: words)
            guard place.location != NSNotFound else { continue }
            let start = session.project.sections[id]!.location(at: place.location)
            return try #require(session.project.passage(in: start.block, start.offset..<(start.offset + place.length)))
        }
        throw CocoaError(.fileNoSuchFile)
    }

    @Test func anAnswerWhoseWordsAreGoneWaitsOnItsCard() async throws {
        let (session, reader) = try await open(), tobin = try id("Tobin", reader)
        try reader.keep(.fact(try passage("a brass key", session), of: tobin, .belongings))
        try await wait { reader.isAtRest }
        #expect(gone(tobin, session, reader).isEmpty)
        try await replace(" and carried a brass key everywhere", with: "", session, reader)
        let lost = try #require(gone(tobin, session, reader).first)
        #expect(lost.text == "a brass key" && lost.line == "You said so · Belongings" && lost.place != nil && goneFromTheList(session, reader).isEmpty)
        #expect(!facts(card(tobin, session, reader)).contains { $0.text == "a brass key" })

        // On other words it is the same answer, and one undo brings it back to where it was.
        let before = session.project
        try reader.move(lost.answer, to: try passage("a crate of apples", session))
        #expect(gone(tobin, session, reader).isEmpty && session.project.decisions.count == before.decisions.count)
        try await wait { reader.isAtRest }
        #expect(facts(card(tobin, session, reader)).contains { $0.text == "a crate of apples" && $0.isAuthors && $0.kinds.contains { $0.isChosen && $0.kind == .belongings } })
        session.undo()
        #expect(session.project == before)
        try await wait { reader.isAtRest }
        #expect(gone(tobin, session, reader) == [lost])

        try reader.forget(lost.id)
        #expect(gone(tobin, session, reader).isEmpty && session.project.decisions.isEmpty)
        session.undo()
        try await wait { reader.isAtRest }
        // Writing the words again is an answer too.
        session.undo()
        try await wait { reader.isAtRest }
        #expect(gone(tobin, session, reader).isEmpty && facts(card(tobin, session, reader)).contains { $0.text == "a brass key" })
        await session.close()
    }

    @Test func whoeverWentWithTheWordsIsNotForgotten() async throws {
        let (session, reader) = try await open(), merrow = try id("Merrow", reader)
        try reader.keep(.fact(try passage("not on the list", session), of: merrow, .habits))
        try await wait { reader.isAtRest }
        try await replace("Merrow had been mentioned twice. Merrow was not on the list.", with: "The rest was silence.", session, reader)
        #expect(reader.reading!.entity(merrow) == nil)
        #expect(goneFromTheList(session, reader).map(\.line) == ["You said so about Merrow · Habits"])
        #expect(goneFromTheList(session, reader).first?.answer.canMove == false)
        await session.close()
    }

    /// The words still stand, and nobody has the name any more.
    @Test func whatWasSaidAboutSomebodyWhoIsGoneIsNotForgotten() async throws {
        let (session, reader) = try await open(), merrow = try id("Merrow", reader)
        try reader.keep(.fact(try passage("not on the list", session), of: merrow, .habits))
        try await wait { reader.isAtRest }
        try await replace("Merrow had been mentioned twice. Merrow was", with: "One of them had been mentioned twice. It was", session, reader)
        #expect(reader.reading!.entity(merrow) == nil)
        let lost = goneFromTheList(session, reader)
        #expect(lost.map(\.text) == ["Merrow"] && lost.map(\.line) == ["You said “not on the list” · Habits"])
        #expect(lost.first?.answer.canMove == false && lost.first?.place?.quote == "not on the list")
        try reader.forget(try #require(lost.first).id)
        #expect(goneFromTheList(session, reader).isEmpty)
        await session.close()
    }

    /// Words this Mac can't open are not gone.
    @Test func whatWasSaidInAChapterThatCantBeOpenedIsNotCalledGone() async throws {
        let (session, reader) = try await open(), tobin = try id("Tobin", reader), merrow = try id("Merrow", reader)
        let hair = try passage("black hair", session), list = try passage("not on the list", session)
        try reader.keep(.fact(hair, of: tobin, .looks))
        try reader.keep(.fact(list, of: merrow, .habits))
        try await wait { reader.isAtRest }
        let project = session.project, away = try #require(reader.reading?.section(of: hair))
        await session.close()

        let (partly, other) = try await open(project, damaging: away), rest = BookReader(partly, nil)
        try await wait { rest.isAtRest }
        #expect(partly.project.sections[away] == nil && partly.project.decisions.count == 2)
        #expect(rest.lostAnswers.isEmpty)
        await partly.close()
        withExtendedLifetime(other) {}
    }

    @Test func aDateWhoseWordsAreGoneIsOnTheList() async throws {
        var project = try InventedText.cast(), ids = IdentityMaker(Dice(8))
        let section = try project.addSection(role: .chapter, ids: &ids)
        try project.type("It was 3 May 1911. Three years later the post was early. On 4 June 1920 the lamp went out.", replacing: 0..<0, in: section, ids: &ids)
        let session = try desk.open(project), reader = BookReader(session, nil)
        try await wait { reader.isAtRest }
        try reader.keep(.anchor(try passage("4 June 1920", session)))
        try reader.keep(.distance(try passage("Three years later", session), from: try passage("3 May 1911", session)))
        try await wait { reader.isAtRest }
        #expect(reader.lostAnswers.isEmpty)
        try await replace("On 4 June 1920 the lamp", with: "The lamp", session, reader)
        #expect(goneFromTheList(session, reader).map(\.line) == ["You said the story hangs on this date"])
        try await replace("It was 3 May 1911. ", with: "", session, reader)
        let rows = goneFromTheList(session, reader)
        #expect(rows.map(\.line) == ["You said the story hangs on this date", "You said “Three years later” counts from this"])
        #expect(rows.last?.text == "3 May 1911")
        // Only the words that are gone are put elsewhere.
        let answer = try #require(rows.last?.answer)
        try await replace("The lamp went", with: "In 1912 the lamp went", session, reader)
        try reader.move(answer, to: try passage("1912", session))
        try await wait { reader.isAtRest }
        #expect(session.project.decisions.last?.passages.map(\.quote.string) == ["Three years later", "1912"] && goneFromTheList(session, reader).count == 1)
        await session.close()
    }

    /// The buttons and what the reader takes are two lists, and only one of them knows the words.
    @Test func everyQuestionOffersOnlyWhatCanBeAnswered() async throws {
        for project in [try InventedText.cast(), try PracticeBook.project(chapters: 4, wordsPerChapter: 1_500)] {
            let session = try desk.open(project), reader = BookReader(session, nil)
            try await wait { reader.isAtRest }
            let reading = reader.reading!
            #expect(!reader.questions.isEmpty)
            for question in reader.questions {
                for id in question.about {
                    let card = StoryCard(id, in: reading, questions: [question], follow: reader.place, chapter: chapter(session))
                    guard let shown = card?.question else { continue }
                    #expect(shown.id == question.id)
                    #expect((shown.answers + [shown.dismissal]).allSatisfy { question.replies.contains($0.reply) && !$0.title.isEmpty })
                    #expect(shown.quotes.allSatisfy { !$0.sentence.words.isEmpty && !$0.place.chapter.isEmpty } && !shown.quotes.isEmpty)
                    #expect(!shown.words.contains("“”") && !shown.words.contains("  ") && reading.entity(id) != nil)
                }
            }
            await session.close()
        }
    }

    @Test func aContradictionShowsBothSentences() async throws {
        let (session, reader) = try await open(), tobin = try id("Tobin", reader)
        var visit = CardVisit()
        /// As the window shows it, with the author in the first chapter.
        func ask() -> CardQuestion? {
            guard let card = card(tobin, session, reader, visit: visit, at: session.project.outline.all[0]) else { return nil }
            visit.show(card)
            return card.question
        }
        visit.open()
        // His red hair is only a question at first. Once it is his, the two don't fit.
        let red = try #require(card(tobin, session, reader)?.question)
        #expect(ask() == red)
        #expect(red.words == "Is this about Tobin?" && red.quotes[0].sentence.words == "red hair")
        try reader.answer(red.question, red.answers[0].reply)
        #expect(card(tobin, session, reader)?.question?.id != red.id)
        try await wait { reader.isAtRest }
        let now = try #require(card(tobin, session, reader))
        #expect(facts(now).first { $0.text == "red hair" }?.line == "You said so · Chapter 1 · The lamp")
        let pair = try #require(now.question)
        #expect(ask() == nil, "Nothing new comes under the pointer")
        visit.open()
        // Also when the other one is only said in a later chapter.
        #expect(ask() == pair)
        #expect(pair.quotes.map(\.sentence.words) == ["red hair", "black hair"] && pair.answers.map(\.title) == ["Both are right"])
        // Writing it right is an answer too.
        let passage = try #require(pair.quotes[1].place.passage), section = pair.quotes[1].place.section
        let place = try #require(PagePlaces(session.project.sections[section]!).range(of: passage))
        try session.type("red hair", replacing: place, in: section)
        try await wait { reader.isAtRest }
        #expect(card(tobin, session, reader)?.question?.id != pair.id)
        await session.close()
    }

    @Test func whatTheAuthorCorrectsHoldsAndAnUndoTakesItBack() async throws {
        let (session, reader) = try await open(), tobin = try id("Tobin", reader), before = session.project
        let hair = try #require(facts(card(tobin, session, reader)).first { $0.text == "black hair" })
        #expect(hair.corrections.map(\.title) == ["Not about Tobin", "This was misread"] && hair.kinds.first { $0.isChosen }?.kind == .looks)
        guard case .facts(let answer) = hair.corrections[0].answer else {
            Issue.record("It is not about a fact")
            return
        }
        try reader.keep(answer)
        try await wait { reader.isAtRest }
        #expect(!facts(card(tobin, session, reader)).contains { $0.text == "black hair" })
        session.undo()
        #expect(session.project == before)
        try await wait { reader.isAtRest }
        #expect(facts(card(tobin, session, reader)).contains { $0.text == "black hair" })
        // Words the reading passed over.
        let section = session.project.outline.all[0], text = session.project.sections[section]!.plainText as NSString
        let place = session.project.sections[section]!.location(at: text.range(of: " a brass key ").location)
        let words = try #require(session.project.passage(in: place.block, place.offset..<(place.offset + 13))?.trimmed)
        #expect(words.quote == "a brass key" && session.project.stillReads(words))
        try reader.keep(.fact(words, of: tobin, .belongings))
        try await wait { reader.isAtRest }
        #expect(facts(card(tobin, session, reader)).contains { $0.text == "a brass key" && $0.isAuthors })
        await session.close()
    }

    @Test func wordsBeingReadAgainSaySoAndFollow() async throws {
        let (session, reader) = try await open(), tobin = try id("Tobin", reader), section = session.project.outline.all[1]
        try session.type("Late. ", replacing: 0..<0, in: section)
        let hair = try #require(facts(card(tobin, session, reader)).first { $0.text == "black hair" })
        let now = try #require(hair.place.passage)
        #expect(hair.place.isBeingReadAgain && session.project.stillReads(now))
        // Written over, they lead nowhere, and nothing can be said about them.
        let place = try #require(PagePlaces(session.project.sections[section]!).range(of: now))
        try session.type("no hat", replacing: place, in: section)
        let gone = facts(card(tobin, session, reader)).first { $0.text == "black hair" }
        #expect(gone == nil || gone?.place.passage == nil && gone?.corrections.isEmpty == true && gone?.kinds.isEmpty == true)
        await session.close()
    }

    @Test func aVisitAsksOneQuestion() async throws {
        let session = try desk.open(try PracticeBook.project(chapters: 4, wordsPerChapter: 1_500)), reader = BookReader(session, nil)
        try await wait { reader.isAtRest }
        let who = try #require(reader.reading!.order.first { reader.questions(about: $0).count > 2 })
        var visit = CardVisit()
        func ask() -> CardQuestion? {
            guard let card = card(who, session, reader, visit: visit) else { return nil }
            visit.show(card)
            return card.question
        }
        // Nothing is asked before the author opens the card.
        #expect(ask() == nil)
        visit.open()
        let first = try #require(ask())
        #expect(ask() == first, "it stays")
        try reader.answer(first.question, first.dismissal.reply)
        #expect(ask() == nil, "and the next one waits")
        try await wait { reader.isAtRest }
        #expect(ask() == nil)
        session.undo()
        try await wait { reader.isAtRest }
        #expect(ask()?.id == first.id, "an undo brings it back")
        session.redo()
        try await wait { reader.isAtRest }
        visit.open()
        let second = try #require(ask())
        #expect(second.id != first.id)
        // Left without an answer, it is there the next time.
        visit.open()
        #expect(ask() == second && session.project.decisions.map(\.kind) == [.neverAsk])
        await session.close()
    }

    /// What a place turns into is shown apart, and who tells of the past there is not taken for the future.
    @Test func aPlaceIsAsItIsWhereTheAuthorIs() async throws {
        var project = try InventedText.cast(), ids = IdentityMaker(Dice(6))
        for text in ["Larkhouse was a wide stone building.", "Larkhouse had been a low wooden chapel."] {
            let id = try project.addSection(role: .chapter, ids: &ids)
            try project.type(text, replacing: 0..<0, in: id, ids: &ids)
        }
        let session = try desk.open(project), reader = BookReader(session, nil), all = project.outline.all
        try await wait { reader.isAtRest }
        let house = try id("Larkhouse", reader)
        func parts(_ point: SectionID?) -> (now: [StoryCard.Words], later: [StoryCard.Words]) {
            let facts = facts(card(house, session, reader, at: point))
            return (facts.filter { !$0.isLater }, facts.filter(\.isLater))
        }
        let known = parts(nil).now
        #expect(parts(nil).later.isEmpty && parts(all.last).later.isEmpty && known.count > 2)
        let first = parts(all[0])
        #expect(first.now.count + first.later.count == known.count && first.later.map(\.place.section) == first.later.map(\.place.section).sorted { all.firstIndex(of: $0)! < all.firstIndex(of: $1)! })
        #expect(first.later.contains { $0.place.section == all[3] && $0.spoken == "Later" } && first.now.allSatisfy { $0.spoken == nil })
        #expect(first.now.contains { $0.place.section == all[4] && $0.line.hasPrefix("Earlier") }, "told as past: \(known.map(\.line))")
        #expect(!parts(all[3]).later.contains { $0.place.section == all[3] })
        let rows = try #require(card(house, session, reader, at: all[0])).rows
        let later = try #require(rows.firstIndex(of: .heading("Later"))), found = try #require(rows.firstIndex { if case .fact = $0.id { true } else { false } })
        #expect(found < later && rows.map(\.id).contains([.heading("In the book"), .name("Larkhouse")]) && Set(rows.map(\.id)).count == rows.count && first.later.allSatisfy { $0.line.contains(" · ") })
        await session.close()
    }

    /// People change as places do. Whose child somebody is and where they come from was so all along.
    @Test func whatSomebodyBecomesIsLaterAndWhereTheyComeFromIsNot() async throws {
        var project = try InventedText.cast(), ids = IdentityMaker(Dice(6))
        let last = try project.addSection(role: .chapter, ids: &ids)
        try project.type(
            "Ilse had long white hair. Ilse worked as a harbour pilot. Ilse had a daughter. Ilse was born in Vell.",
            replacing: 0..<0, in: last, ids: &ids
        )
        let session = try desk.open(project), reader = BookReader(session, nil), first = project.outline.all[0]
        try await wait { reader.isAtRest }
        let ilse = try id("Ilse Brandt", reader)
        let all = facts(card(ilse, session, reader, at: first)), told = all.filter { $0.place.section == last }
        func kinds(_ isLater: Bool) -> Set<FactKind> { Set(told.filter { $0.isLater == isLater }.compactMap { $0.kinds.first(where: \.isChosen)?.kind }) }
        #expect(kinds(true) == [.looks, .work] && kinds(false) == [.ties, .origin], "\(told.map { ($0.text, $0.line) })")
        // She was a nurse before the story began.
        #expect(all.contains { $0.place.section == project.outline.all[2] && $0.line.hasPrefix("Earlier") && !$0.isLater })
        #expect(facts(card(ilse, session, reader, at: last)).allSatisfy { !$0.isLater })
        await session.close()
    }

    @Test func onlyFamilyAndOriginWereSoAllAlong() {
        #expect(KindRow.standard.filter { !$0.canChange }.map(\.kind) == [.ties, .origin])
    }

    @Test func selectedWordsLoseTheirSpaces() {
        let block = BlockID(UUID())
        #expect(Passage(block: block, range: 4..<13, quote: "  a key \u{FFFC}").trimmed == Passage(block: block, range: 6..<11, quote: "a key"))
        #expect(Passage(block: block, range: 4..<6, quote: " \u{FFFC}").trimmed == nil)
    }

    // MARK: How far the reading is

    @Test func everyStateHasItsWords() async throws {
        let (session, reader) = try await open()
        var reading = reader.reading!
        func words(_ progress: ReadingProgress? = nil, isPaused: Bool = false) -> ReadingWords {
            ReadingWords(reading, progress, isPaused: isPaused) { _ in "Romanian" }
        }
        #expect(ReadingWords(nil, nil, isPaused: false) { "\($0)" }.remarks == ["Reading your book…"])
        #expect(ReadingWords.onlyLooking.remarks.count == 1 && ReadingWords.onlyLooking.button == nil)
        let states: [ModelState] = [.none, .notOnThisMac, .switchedOff, .downloading, .busy, .notAnswering, .unknownLanguage("ro")]
        for state in states {
            reading.model = state
            #expect(words().remarks.count == 1, "\(state)")
        }
        #expect(words().remarks[0].contains("Romanian"))
        for other in [ReadingWords.NamesBy.another, .nobody] {
            #expect(ReadingWords(reading, nil, isPaused: false, namesBy: other) { _ in "Romanian" }.remarks.isEmpty, "The Mac’s model has nothing to do with it")
        }
        reading.model = .ready
        #expect(words().remarks.isEmpty && words().line.isEmpty && words().button == nil)
        func progress(_ waiting: Waiting?) -> ReadingProgress {
            ReadingProgress(fraction: 0.2, sectionsRead: 3, sections: 12, timeLeft: .seconds(60), waiting: waiting)
        }
        #expect(words(progress(nil)).line == "Reading, 3 of 12 chapters" && words(progress(nil)).button == .pause)
        #expect(words(progress(.paused), isPaused: true).line == "Paused, 3 of 12 chapters" && words(progress(.paused), isPaused: true).button == .goOn)
        #expect(words(isPaused: true).button == .goOn)
        for waiting in [Waiting.lowPowerMode, .lowBattery, .hot] { #expect(words(progress(waiting)).line.hasPrefix("Waiting")) }
        await session.close()

        // A chapter this Mac can't open, or that has not arrived.
        let cast = try InventedText.cast(), (partly, other) = try await open(cast, damaging: cast.outline.all[1]), rest = BookReader(partly, nil)
        try await wait { rest.isAtRest }
        #expect(self.words(rest).remarks.last == "Chapters that can’t be opened were not read.")
        await partly.close()
        withExtendedLifetime(other) {}

        var ids = IdentityMaker(Dice(9)), blank = Project(id: ids.make())
        _ = try blank.addSection(role: .chapter, ids: &ids)
        let empty = try desk.open(blank), nobody = BookReader(empty, nil)
        try await wait { nobody.isAtRest }
        #expect(self.words(nobody).remarks == ["No people or places yet. They show up here as you write."])
        await empty.close()

        // The model may be at work before how far it is can be told.
        let begun = try desk.open(try InventedText.long(chapters: 1, wordsPerChapter: 700)), early = BookReader(begun, nil)
        try await wait { early.isAtRest }
        reading = early.reading!
        reading.model = .ready
        #expect(!reading.isComplete && reading.record.entities.isEmpty && words().remarks == ["No people or places so far."])
        await begun.close()
    }
}
