// Asks Apple's on-device model about the invented practice stories and keeps its raw answers for the tests.
// Nothing leaves this Mac. Run it in Packages/StoryMemory:
//
//   swift run -c release RecordAnswers              everything
//   swift run -c release RecordAnswers passages     only these, by name
//
// It writes Tests/StoryMemoryTests/Fixtures/recorded-<story>.json, and one for each file of marked passages. Existing recordings are replaced only when
// every passage got an answer or a refusal.
import AppleLanguageModel
import AskingNames
import Foundation
import LanguageModels
import PracticeStories
import StoryMemory
import Synchronization

/// Passes questions on and writes down what comes back.
final class Recorder: NameSuggester {
    let inner = NameAsker(AppleModel())
    private let entries = Mutex<[Recording.Entry]>([])
    var fingerprint: String { inner.fingerprint }
    var recording: Recording { Recording(model: fingerprint, entries: entries.withLock { $0 }) }

    func suggest(_ request: SuggestionRequest) async throws -> Suggestion {
        do {
            let answer = try await inner.suggest(request)
            entries.withLock { $0.append(Recording.Entry(passage: request.passage, answer: answer, problem: nil)) }
            return answer
        } catch {
            let problem = error as? ModelProblem ?? .failed
            entries.withLock { $0.append(Recording.Entry(passage: request.passage, answer: nil, problem: problem)) }
            throw error
        }
    }
}

let wanted = Set(CommandLine.arguments.dropFirst())
let stories = try PracticeStory.all() + PracticeStory.novels() + [PracticeStory.third()], files = ["passages", "third-passages"]
guard wanted.isSubset(of: stories.map(\.name) + files) else {
    print("Asks Apple's on-device model about the practice stories and keeps its answers for the tests. Takes a few minutes.")
    print("Name some of these to record only them: \((stories.map(\.name) + files).joined(separator: ", "))")
    exit(64)
}
func isWanted(_ name: String) -> Bool { wanted.isEmpty || wanted.contains(name) }
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
guard AppleModel().problem(in: nil) == nil else {
    print("Apple's model is not available on this Mac. Nothing was recorded.")
    exit(2)
}
var isWhole = true
for story in stories where isWanted(story.name) {
    let recorder = Recorder()
    let clock = ContinuousClock.now
    let reading = await MemoryReader(suggester: recorder).read(story.project)
    let problems = reading.report.unread.map(\.problem)
    print("\(story.name): \(reading.report.pieces) passages in \((ContinuousClock.now - clock).components.seconds) s, not read: \(problems.map(\.rawValue))")
    guard problems.allSatisfy({ [.refused, .unreadable, .tooLong, .unsupportedLanguage].contains($0) }) else {
        print("  Not recorded, because some passages were never answered. Try again later.")
        isWhole = false
        continue
    }
    try encoder.encode(recorder.recording).write(to: PracticeStory.recording(of: story.name))
}
for file in files where isWanted(file) {
    let recorder = Recorder()
    var score = PassageScore()
    for passage in try PracticePassage.passages(in: file) {
        do { score.add(passage, try await recorder.suggest(passage.request), nil) } catch { score.add(passage, nil, error as? ModelProblem ?? .failed) }
        // Where the memory cuts a passage, it asks about the parts.
        for part in await MemoryReader(suggester: nil, finder: nil).read(passage.story.project).open where part.request != passage.request {
            _ = try? await recorder.suggest(part.request)
        }
    }
    print(PassageScore.head + "\n" + score.line(file))
    if recorder.recording.entries.allSatisfy({ [nil, .refused, .unreadable, .tooLong].contains($0.problem) }) {
        try encoder.encode(recorder.recording).write(to: PracticeStory.recording(of: file))
    } else {
        print("  Not recorded, because some passages were never answered. Try again later.")
        isWhole = false
    }
}
exit(isWhole ? 0 : 1)
