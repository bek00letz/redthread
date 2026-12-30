// Asks Apple's on-device model to sort the invented ideas, scores the result, and can keep the raw answers for the
// tests. Nothing leaves this Mac. Run it in Packages/IdeaReader:
//
//   swift run -c release TryIdeas [--way atOnce|inSteps|byPiece] [--only <id>] [--held] [--varied] [--show] [--record]
//
// --held adds the ideas kept aside for the final score. --show prints every reading in full.
import AppleIdeaModel
import Foundation
import IdeaReader
import PracticeIdeas
import Synchronization

/// Passes questions on and writes down what comes back.
final class Recorder: IdeaModel {
    let inner: AppleIdeaModel
    private let entries = Mutex<[Recording.Entry]>([])
    init(_ inner: AppleIdeaModel) { self.inner = inner }
    var name: String { inner.name }
    var recording: Recording { Recording(model: name, entries: entries.withLock { $0 }) }
    func check(_ text: String) throws { try inner.check(text) }
    func answer(_ question: IdeaQuestion) async throws -> IdeaAnswer {
        do {
            let answer = try await inner.answer(question)
            entries.withLock { $0.append(.init(question: question, answer: answer, problem: nil)) }
            return answer
        } catch {
            entries.withLock { $0.append(.init(question: question, answer: nil, problem: error as? IdeaProblem ?? .failed)) }
            throw error
        }
    }
}

let arguments = CommandLine.arguments
func value(after flag: String) -> String? { arguments.firstIndex(of: flag).map { arguments[$0 + 1] } }
let way = value(after: "--way").flatMap(IdeaReader.Way.init) ?? .inSteps
let recorder = Recorder(AppleIdeaModel(varied: arguments.contains("--varied")))
do { try recorder.check("") } catch {
    print("Apple's model cannot be used here: \(error). Nothing was tried.")
    exit(2)
}
let reader = IdeaReader(model: recorder, way: way)
var scores: [Score] = [], rows: [String] = []
for idea in try PracticeIdea.all() where arguments.contains("--held") || !idea.heldBack {
    if let only = value(after: "--only"), only != idea.id { continue }
    let clock = ContinuousClock.now
    let reading = await reader.read(idea.text)
    let seconds = Double((ContinuousClock.now - clock).components.seconds) + Double((ContinuousClock.now - clock).components.attoseconds) / 1e18
    let score = Score(reading, idea)
    print("\n## \(idea.id): \(String(format: "%.1f", seconds)) s, not read: \(reading.unread.map(\.problem.rawValue))")
    if arguments.contains("--show") { print(reading.summary) }
    for note in score.notes { print("  - \(note)") }
    for drop in reading.dropped { print("  - dropped \(drop)") }
    if reading.unread.isEmpty { scores.append(score) }
    rows.append(score.row(idea.id))
    if let more = idea.more {
        let later = await reader.read(more.text, known: reading.known)
        print("### Told later\n" + (arguments.contains("--show") ? later.summary : ""))
        for match in later.matches {
            print("  ? \(later.known[later.index(match.new)].title) = \(reading.known[match.known].title)\(match.sharesWords ? "" : " (model only)")")
        }
    }
}
print("\n" + Score.heading)
rows.forEach { print($0) }
if let total = Score.total(scores) { print(total.row("All")) }
if arguments.contains("--record") {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes, .prettyPrinted]
    try encoder.encode(recorder.recording).write(to: Recording.file)
    print("Recorded \(recorder.recording.entries.count) answers.")
}
