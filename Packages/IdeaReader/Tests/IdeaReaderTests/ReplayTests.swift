import Foundation
import IdeaReader
import PracticeIdeas
import Testing

/// The invented ideas again, with the answers Apple's model gave on a real Mac.
struct ReplayTests {
    @Test func theRecordedAnswersStillGiveTheSameScores() async throws {
        let model = Replay(try JSONDecoder().decode(Recording.self, from: Data(contentsOf: Recording.file)))
        var rows = [Score.heading], scores: [Score] = []
        for idea in try PracticeIdea.all() where idea.language != "ro" {
            let reading = await IdeaReader(model: model).read(idea.text)
            #expect(!reading.unread.contains { $0.problem == .unreadable }, "\(idea.id): no recorded answer")
            #expect(reading.isWhole)
            let score = Score(reading, idea)
            rows.append(score.row(idea.id))
            scores.append(score)
            if let more = idea.more {
                let later = await IdeaReader(model: model).read(more.text, known: reading.known)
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
}
