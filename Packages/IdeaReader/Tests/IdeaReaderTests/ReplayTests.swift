import Foundation
import IdeaReader
import PracticeIdeas
import Testing

/// The invented ideas again, with the answers Apple's model gave on a real Mac.
struct ReplayTests {
    @Test func theRecordedAnswersStillGiveTheSameScores() async throws {
        let model = Replay(try JSONDecoder().decode(Recording.self, from: Data(contentsOf: Recording.file)))
        let words = try RecordedWords.load()
        var rows = [Score.heading], scores: [Score] = []
        for idea in try PracticeIdea.all() where idea.language != "ro" {
            let reading = await IdeaReader(model: model, words: words).read(idea.text)
            #expect(!reading.unread.contains { $0.problem == .unreadable }, "\(idea.id): no recorded answer")
            #expect(reading.isWhole && words.texts[idea.text] != nil)
            let score = Score(reading, idea)
            rows.append(score.row(idea.id))
            scores.append(score)
            if let more = idea.more {
                let later = await IdeaReader(model: model, words: words).read(more.text, known: reading.known)
                #expect(later.isWhole && later.unread.isEmpty)
            }
        }
        let total = try #require(Score.total(scores))
        rows.append(total.row("All"))
        let table = rows.joined(separator: "\n")
        print(table)
        if let path = ProcessInfo.processInfo.environment["IDEA_SCORES"] { try table.write(toFile: path, atomically: true, encoding: .utf8) }
        #expect(table == (try String(contentsOf: PracticeIdea.fixtures.appending(path: "scores.md"), encoding: .utf8)))
    }

    /// A pure mood stays words on a Mac that has no word data too.
    @Test func moodsStayWordsWithAndWithoutWordData() async throws {
        let model = Replay(try JSONDecoder().decode(Recording.self, from: Data(contentsOf: Recording.file))), words = try RecordedWords.load()
        let bare = RecordedWords(texts: words.texts.mapValues { WordFacts(language: $0.language, verbs: nil) })
        let moods = try PracticeIdea.all().filter { $0.language != "ro" && $0.people.isEmpty && $0.places.isEmpty && $0.scenes.isEmpty }
        #expect(moods.count == 14)
        for mood in moods {
            for reader in [IdeaReader(model: model, words: words), IdeaReader(model: model, words: bare)] {
                #expect(await reader.read(mood.text).isOnlyWords, "\(mood.id)")
            }
        }
    }
}
