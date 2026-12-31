import Foundation
import PracticeStories
import StoryMemory
import Testing

/// Counts the names in the model's recorded answers about the marked passages.
struct PassageTests {
    @Test func theRecordedAnswersKeepTheirScore() throws {
        let recording = try JSONDecoder().decode(Recording.self, from: Data(contentsOf: PracticeStory.recording(of: "passages")))
        let passages = try PracticePassage.all()
        var lines = [PassageScore.head]
        for (set, title) in [("seen", "Seen before"), ("first", "First new set"), ("second", "Second new set")] {
            var score = PassageScore()
            for passage in passages where passage.set == set {
                let entry = try #require(recording.entries.first { $0.passage == passage.text }, "Record \(passage.name) again")
                score.add(passage, entry.answer, entry.problem)
            }
            #expect(score.refused == 0 && score.unanswered == 0 && score.invented.isEmpty)
            lines.append(score.line(title))
        }
        let table = lines.joined(separator: "\n")
        print(table)
        #expect(table == (try String(contentsOf: PracticeStory.fixtures.appending(path: "passages-scores.md"), encoding: .utf8)))
    }

    @Test func aScoreTellsWholeNamesFromPartsAndInventions() throws {
        let knife = try #require(try PracticePassage.all().first { $0.name == "knife" })
        var score = PassageScore()
        score.add(knife, Suggestion(names: [
            .init("Oda", .person), .init("Mr. Pell", .place), .init("bread knife", .person), .init("Eleanor", .person),
        ]), nil)
        #expect(score.whole == 0 && score.cut == ["Oda Brandt"] && score.wrongKind == ["Mr. Pell"] && score.missed == ["Pim"])
        #expect(score.parts == ["Oda"] && score.notNames == ["bread knife"] && score.invented == ["Eleanor"])
        score.add(knife, nil, .refused)
        #expect(score.refused == 1 && score.missed.count == 4)
    }
}
