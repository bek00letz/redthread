import AskingIdeas
import Foundation
import IdeaReader
import LanguageModels
import PracticeIdeas
import PracticeModel
import Testing

/// How a model is asked about an idea, and how its lines are read. One question of every sort, to the letter as the trial
/// with Apple's model asked it.
struct AskingTests {
    private struct Asked: Decodable {
        struct Expected: Decodable { var question: IdeaQuestion, answer: IdeaAnswer }
        var recording: ModelRecording
        var expected: [Expected]
    }

    @Test func asksTheSameToTheLetterAndReadsTheSame() async throws {
        let asked = try JSONDecoder().decode(Asked.self, from: Data(contentsOf: PracticeIdea.fixtures.appending(path: "asked-by-the-first-trial.json")))
        let model = PracticeModel(asked.recording), asker = IdeaAsker(SharedModel(model))
        #expect(asker.name == "apple-on-device/7/27.2")
        #expect(asked.expected.count == 7)
        for one in asked.expected { #expect(try await asker.answer(one.question) == one.answer) }
        #expect(model.unknown.isEmpty)
    }
}
