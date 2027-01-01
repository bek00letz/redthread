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

/// What another reader concludes, from the card to the file and back.
@MainActor @Suite(.serialized)
struct ConclusionTests {
    /// Says the same about Mara for as long as its words are in the book.
    private struct Reader: FactSource {
        var facts: [(words: String, kind: FactKind, conclusion: String)] = []
        var pairs: [(Int, Int)] = []

        func facts(in project: Project, about record: StoryRecord) -> ReadFacts {
            guard let mara = record.entities.first(where: { $0.label == "Mara" })?.id else { return ReadFacts() }
            let all = facts.compactMap { fact in
                project.outline.all.lazy.compactMap { project.passage(of: fact.words, in: $0) }.first
                    .map { ReadFacts.One(about: mara, fact.kind, $0, Conclusion(fact.conclusion)) }
            }
            return ReadFacts(all, pairs: all.count == facts.count ? pairs.map { .init(all[$0.0], all[$0.1]) } : [])
        }
    }

    private let short = Conclusion("short")!, tall = Conclusion("tall")!
    private let source = Reader(facts: [
        ("took her boots from the rack for children", .looks, "short"), ("took her boots from the rack for children", .habits, "careful with money"),
        ("hung her feet over the end of every bed", .looks, "tall"),
    ], pairs: [(0, 2)])

    private func project() throws -> Project {
        var ids = IdentityMaker(Dice(6)), project = Project(id: ids.make(), title: "Trial")
        for text in ["Everyone liked Mara. In the shop Mara took her boots from the rack for children. Mara had green eyes.", "Mara hung her feet over the end of every bed in the village."] {
            let section = try project.addSection(role: .chapter, ids: &ids)
            try project.type(text, replacing: 0..<0, in: section, ids: &ids)
        }
        return project
    }

    private func open(_ desk: Desk, _ project: Project, _ source: (any FactSource)?) async throws -> (session: ProjectSession, reader: BookReader) {
        let model = ReadingModel(names: Told(names: [.init("Mara", .person)]), phrases: PracticeSorter(PracticeSuggester()))
        let session = try desk.open(project), reader = BookReader(session, model: model, source: source, conditions: Weather(), pace: .hurried)
        try await wait { reader.isAtRest }
        return (session, reader)
    }

    private func card(_ session: ProjectSession, _ reader: BookReader) throws -> StoryCard {
        let mara = try #require(reader.reading!.record.entities.first { $0.label == "Mara" }).id
        return try #require(StoryCard(mara, in: reader.reading!, questions: reader.questions(about: mara), lost: reader.lostAnswers, follow: reader.place) { _ in "Chapter" })
    }

    private func rows(_ card: StoryCard) -> [StoryCard.Words] {
        card.rows.compactMap { if case .words(let words) = $0, case .fact = words.id { words } else { nil } }
    }

    @Test func aRowSaysWhatIsConcludedAndFromWhat() async throws {
        let (session, reader) = try await open(Desk(), project(), source), rows = rows(try card(session, reader))
        #expect(Set(rows.map(\.text)) == ["Short", "Careful with money", "green eyes", "Tall"] && Set(rows.map(\.id)).count == 4)
        let row = try #require(rows.first { $0.text == "Short" })
        #expect(row.line == "Concluded from “took her boots from the rack for children”\nChapter")
        #expect(row.sentence == "In the shop Mara took her boots from the rack for children." && row.place.passage?.quote == "took her boots from the rack for children")
        #expect(rows.first { $0.text == "green eyes" }.map { $0.line == "Chapter" && $0.conclusion == nil } == true)
        await session.close()
    }

    private enum Way: CaseIterable { case bothRight, dismissed, notTheirs, misread }

    /// At once, after the next reading, in the reopened book, and never about anything else that the same words say.
    @Test func whatIsSaidAboutAConclusionHoldsForThatOneOnly() async throws {
        let project = try project()
        for way in Way.allCases {
            let desk = try Desk(), (session, reader) = try await open(desk, project, source), before = session.project
            let asked = try #require(try card(session, reader).question)
            #expect(asked.asksToChange && asked.quotes.map(\.concluded) == ["Concluded: short", "Concluded: tall"])
            let row = try #require(rows(try card(session, reader)).first { $0.id == asked.quotes[0].row })
            #expect(row.text == "Short")
            switch way {
            case .bothRight: try reader.answer(asked.question, .bothRight)
            case .dismissed: try reader.answer(asked.question, asked.dismissal.reply)
            case .notTheirs, .misread: if case .facts(let answers) = row.corrections[way == .notTheirs ? 0 : 1].answer { try reader.keep(answers) }
            }
            let made = try #require(session.project.decisions.last)
            #expect(session.project.decisions.count == 1 && made.kind == [.concludedStillFits, .neverAsk, .concludedNotAbout, .concludedMisread][Way.allCases.firstIndex(of: way)!])
            #expect(made.conclusions == (made.passages.count == 2 ? ["short", "tall"] : ["short"]))
            #expect(try card(session, reader).question == nil, "at once, \(way)")
            func check(_ session: ProjectSession, _ reader: BookReader, _ when: String) throws {
                let card = try card(session, reader), left: Set = ["Careful with money", "green eyes", "Tall"]
                #expect(card.question == nil && Set(rows(card).map(\.text)) == ([.bothRight, .dismissed].contains(way) ? left.union(["Short"]) : left), "\(when), \(way)")
                #expect(reader.lostAnswers.isEmpty)
            }
            try await wait { reader.isAtRest }
            try check(session, reader, "read again")
            await session.close()
            let (again, second) = try await open(desk, project, source)
            #expect(again.project.decisions == session.project.decisions)
            try check(again, second, "reopened")
            try again.change("Take back") { project, _ in
                project.removeDecision(made.id)
                return nil
            }
            #expect(again.project == before)
            try await wait { second.isAtRest }
            #expect(try card(again, second).question != nil && rows(try card(again, second)).contains { $0.text == "Short" })
            await again.close()
        }
    }

    @Test func aLaterAnswerReplacesOnlyTheOneAboutTheSameConclusion() throws {
        var project = try project(), ids = IdentityMaker(Dice(8))
        let words = try #require(project.passage(of: "the rack for children", in: project.outline.all[0])), mara: ItemID = ids.make(), other = Conclusion("weak")!
        func kinds() -> [Decision.Kind] { project.decisions.map(\.kind) }
        project.keep(.notAFact(words), ids: &ids)
        project.keep(.notAbout(words, mara, other), ids: &ids)
        project.keep(.notAFact(words, short), ids: &ids)
        #expect(kinds() == [.misread, .concludedNotAbout, .concludedMisread])
        project.keep(.fact(words, of: mara, .looks, Conclusion("Short.")), called: "Mara", ids: &ids)
        #expect(kinds() == [.misread, .concludedNotAbout, .concludedFact])
        project.keep(.fact(words, of: mara, .looks), called: "Mara", ids: &ids)
        #expect(kinds() == [.concludedNotAbout, .concludedFact, .fact])
        let fits: FactAnswer = .bothRight(words, words, short, tall)
        project.keep(.bothRight(words, words), ids: &ids)
        project.keep(fits, ids: &ids)
        project.keep(fits, ids: &ids)
        #expect(kinds() == [.concludedNotAbout, .concludedFact, .fact, .stillFits, .concludedStillFits])
        // An answer about time is never one about a conclusion.
        #expect(project.timeAnswers(StoryRecord()).count == 1)
    }

    /// Kept without anybody who concludes it, and put on other words when its own are gone.
    @Test func whatTheAuthorConfirmedStays() async throws {
        let (session, reader) = try await open(Desk(), project(), source), row = try #require(rows(try card(session, reader)).first { $0.text == "Short" })
        try reader.keep(row.passages.map { .fact($0, of: try card(session, reader).item!, .body, row.conclusion) })
        try await wait { reader.isAtRest }
        let own = try #require(rows(try card(session, reader)).first { $0.text == "Short" })
        #expect(own.isAuthors && own.line == "Concluded from “took her boots from the rack for children”\nYou said so · Chapter")
        let section = session.project.outline.all[0], at = (session.project.sections[section]!.plainText as NSString).range(of: "took her boots from the rack for children")
        try session.change("Typing") { project, ids in
            try project.type("paid", replacing: at.location..<(at.location + at.length), in: section, ids: &ids)
            return nil
        }
        try await wait { reader.isAtRest }
        let lost = try #require(try card(session, reader).rows.compactMap { if case .lost(let words) = $0 { words } else { nil } }.first)
        #expect(lost.line == "You said this means “short” · Health" && lost.answer.canMove)
        try reader.move(lost.answer, to: try #require(session.project.passage(of: "In the shop Mara", in: section)))
        try await wait { reader.isAtRest }
        #expect(rows(try card(session, reader)).contains { $0.text == "Short" && $0.isAuthors } && session.project.decisions.map(\.conclusions) == [["short"]])
        await session.close()
    }
}

extension Project {
    fileprivate func passage(of words: String, in section: SectionID) -> Passage? {
        for block in sections[section]?.blocks ?? [] {
            let found = (block.plainText as NSString).range(of: words)
            if found.location != NSNotFound { return passage(in: block.id, found.location..<(found.location + found.length)) }
        }
        return nil
    }
}
