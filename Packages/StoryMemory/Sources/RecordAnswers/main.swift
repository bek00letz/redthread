// Asks Apple's on-device model about the invented practice stories and keeps its raw answers for the tests.
// Nothing leaves this Mac. Run it in Packages/StoryMemory:
//
//   swift run -c release RecordAnswers
//
// It writes Tests/StoryMemoryTests/Fixtures/recorded-<story>.json. Existing recordings are replaced only when
// every passage got an answer or a refusal.
import AppleSuggester
import Foundation
import PracticeStories
import StoryMemory
import Synchronization

/// Passes questions on and writes down what comes back.
final class Recorder: NameSuggester {
    let inner = AppleSuggester()
    private let entries = Mutex<[Recording.Entry]>([])
    var fingerprint: String { inner.fingerprint }
    var recording: Recording { Recording(model: fingerprint, entries: entries.withLock { $0 }) }

    func suggest(_ request: SuggestionRequest) async throws -> Suggestion {
        do {
            let answer = try await inner.suggest(request)
            entries.withLock { $0.append(Recording.Entry(passage: request.passage, answer: answer, problem: nil)) }
            return answer
        } catch {
            let problem = error as? SuggesterProblem ?? .failed
            entries.withLock { $0.append(Recording.Entry(passage: request.passage, answer: nil, problem: problem)) }
            throw error
        }
    }
}

if CommandLine.arguments.contains("--passages") {
    let onlySeen = CommandLine.arguments.contains("--seen")
    for isSeen in onlySeen ? [true] : [true, false] {
        for isTyped in [true, false] {
            if isTyped, onlySeen, CommandLine.arguments.contains("--plain") { continue }
            let suggester = AppleSuggester(isTyped: isTyped), start = ContinuousClock.now
            var score = PassageScore()
            for passage in try PracticePassage.all() where passage.isSeen == isSeen {
                do { score.add(passage, try await suggester.suggest(passage.request), nil) } catch {
                    print("  \(passage.name): \(error)")
                    score.add(passage, nil, error as? SuggesterProblem ?? .failed)
                }
            }
            print(PassageScore.head)
            print(score.line("\(isTyped ? "Typed" : "Plain"), \(isSeen ? "seen" : "new")"))
            print(score.details.joined(separator: "\n"), ContinuousClock.now - start)
        }
    }
    exit(0)
}

guard CommandLine.arguments.count == 1 else {
    print("Asks Apple's on-device model about the practice stories and keeps its answers for the tests. Takes a few minutes and no options.")
    exit(64)
}
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
guard AppleSuggester().isAvailable else {
    print("Apple's model is not available on this Mac. Nothing was recorded.")
    exit(2)
}
var isWhole = true
for story in try PracticeStory.all() {
    let recorder = Recorder()
    let clock = ContinuousClock.now
    let reading = await MemoryReader(suggester: recorder).read(story.project)
    let problems = reading.report.unread.map(\.problem)
    print("\(story.name): \(reading.report.pieces) passages in \((ContinuousClock.now - clock).components.seconds) s, not read: \(problems.map(\.rawValue))")
    guard problems.allSatisfy({ [.refused, .unreadable, .unsupportedLanguage].contains($0) }) else {
        print("  Not recorded, because some passages were never answered. Try again later.")
        isWhole = false
        continue
    }
    try encoder.encode(recorder.recording).write(to: PracticeStory.recording(of: story.name))
}
exit(isWhole ? 0 : 1)
