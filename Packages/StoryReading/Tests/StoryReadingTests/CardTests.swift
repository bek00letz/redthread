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

    private func chapter(_ session: ProjectSession) -> (SectionID) -> String {
        { Contents(session.project).fullName(of: $0, in: session.project) }
    }

    private func words(_ reader: BookReader) -> ReadingWords { ReadingWords(reader.reading, reader.progress, isPaused: reader.isPaused) { "\($0)" } }

    private func list(_ session: ProjectSession, _ reader: BookReader) -> CastList { CastList(reader.reading, words(reader), chapter: chapter(session)) }

    private func card(_ id: ItemID, _ session: ProjectSession, _ reader: BookReader, asked: BookQuestion.ID? = nil) -> StoryCard? {
        reader.reading.flatMap {
            StoryCard(id, in: $0, questions: reader.questions(about: id), asked: asked, follow: reader.place, chapter: chapter(session))
        }
    }

    private func id(_ name: String, _ reader: BookReader) throws -> ItemID {
        try #require(reader.reading!.record.entities.first { $0.names.contains { $0.text == name } }, "\(reader.reading!.record.entities.map(\.label))").id
    }

    private func facts(_ card: StoryCard?) -> [StoryCard.Words] {
        (card?.rows ?? []).compactMap { if case .words(let words) = $0, case .fact = words.id { words } else { nil } }
    }

    /// What is on a card, for the eye: run by hand when the words change.
    private func text(_ card: StoryCard) -> String {
        var lines = ["# \(card.name) — \(card.line)"]
        for row in card.rows {
            switch row {
            case .heading(let title): lines.append("  \(title)")
            case .words(let words): lines.append("    \(words.text)   [\(words.line)]")
            case .card(_, let name, _): lines.append("    -> \(name)")
            case .note(let words): lines.append("  (\(words))")
            }
        }
        if let question = card.question {
            lines.append("  ? \(question.words)  \((question.answers + question.puttingOff).map(\.title))")
            for quote in question.quotes { lines.append("    \(quote.sentence.before)[\(quote.sentence.words)]\(quote.sentence.after)") }
        }
        return lines.joined(separator: "\n")
    }

    @Test func theListHasPeopleThenPlacesThenTheRest() async throws {
        let (session, reader) = try await open(), list = list(session, reader)
        for row in list.rows { print(row.heading ?? row.entry.map { "  \($0.name) [\($0.line)]" } ?? "  (\(row))") }
        for id in reader.reading!.order { if let card = card(id, session, reader) { print(text(card)) } }
        #expect(list.rows.compactMap(\.heading).prefix(2) == ["People", "Places"])
        #expect(Set(list.rows.map(\.id)).count == list.rows.count)
        #expect(Set(list.rows.compactMap { $0.entry?.id }) == Set(reader.reading!.record.entities.map(\.id)))
        let ilse = try #require(list.rows.compactMap(\.entry).first { $0.name.hasPrefix("Ilse") })
        #expect(ilse.line == "First in Chapter 1 · The lamp")
        await session.close()
    }
}
