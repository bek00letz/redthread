// Asks Apple's on-device model about the phrases of the invented practice texts and keeps its raw answers for the tests.
// Nothing leaves this Mac. Run it in Packages/StoryFacts:
//
//   swift run -c release RecordFacts
//
// It writes Tests/StoryFactsTests/Fixtures/recorded-<text>.json. Phrases already in a recording by the same model are not
// asked about again. A recording is replaced only when every phrase got an answer.
import AppleLanguageModel
import AskingPhrases
import Foundation
import LanguageModels
import PracticeFacts
import StoryFacts
import StoryMemory
import Synchronization

/// Passes questions on and writes down what comes back.
final class Recorder: PhraseSorter {
    let inner = PhraseAsker(AppleModel())
    private let known: [String: [String: String]]
    private let answers = Mutex<[String: [String: String]]>([:])
    var fingerprint: String { inner.fingerprint }
    var recording: Recording { Recording(model: fingerprint, answers: answers.withLock { $0 }) }

    init(_ old: Recording?) { known = old.flatMap { $0.model == PhraseAsker(AppleModel()).fingerprint ? $0.answers : nil } ?? [:] }

    func sort(_ question: PhraseQuestion) async throws -> String {
        let old = known[question.about.rawValue]?[question.phrase]
        let answer = if let old { old } else { try await inner.sort(question) }
        answers.withLock { $0[question.about.rawValue, default: [:]][question.phrase] = answer }
        return answer
    }
}

guard AppleModel().problem(in: nil) == nil else {
    print("Apple's model is not available on this Mac. Nothing was recorded.")
    exit(2)
}
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
let names = CommandLine.arguments.count > 1 ? Array(CommandLine.arguments.dropFirst()) : ["first-story", "single-sentences", "second-story"]
var isWhole = true
for name in names {
    let texts = name == "single-sentences" ? try PracticeText.sentences().map(\.text) : [try PracticeText.story(name)]
    let recorder = Recorder(try? Recording.load(name)), clock = ContinuousClock.now
    var asked = 0, problems: [ModelProblem] = []
    for text in texts {
        let report = await FactReader(sorter: recorder).read(text.project, record: text.record()).report
        asked += report.asked
        problems += report.problems
    }
    print("\(name): \(asked) phrases in \((ContinuousClock.now - clock).components.seconds) s, problems: \(problems.map(\.rawValue))")
    guard problems.isEmpty else {
        print("  Not recorded, because some phrases got no answer. Try again later.")
        isWhole = false
        continue
    }
    try encoder.encode(recorder.recording).write(to: PracticeText.recording(name))
}
exit(isWhole ? 0 : 1)
