// Shows what the plain rules find without a model, next to Apple's recorded answers. Asks no model and sends nothing.
//
//   swift run -c release TryNames            the marked texts, with everything that went wrong
//   swift run -c release TryNames <file> [language]     the names in a text of your own, and how long it took
import Foundation
import PracticeStories
import ProjectModel
import StoryMemory

struct Replay: NameSuggester {
    let recording: Recording
    var fingerprint: String { recording.model }

    init(_ name: String) throws { recording = try JSONDecoder().decode(Recording.self, from: Data(contentsOf: PracticeStory.recording(of: name))) }

    func suggest(_ request: SuggestionRequest) async throws -> Suggestion {
        guard let answer = recording.entries.first(where: { $0.passage == request.passage })?.answer else { throw SuggesterProblem.refused }
        return answer
    }
}

if let file = CommandLine.arguments.dropFirst().first {
    let text = try String(contentsOfFile: file, encoding: .utf8)
    let story = try PracticeStory(name: "text", chapters: ("\n" + text).components(separatedBy: "\n# "), language: LanguageTag(stringLiteral: CommandLine.arguments.dropFirst(2).first ?? "en"))
    let reader = MemoryReader(suggester: nil), clock = ContinuousClock.now
    let reading = await reader.read(story.project), first = clock.duration(to: .now)
    let again = await reader.read(story.project, cache: reading.cache), second = clock.duration(to: .now) - first
    let bare = ContinuousClock.now
    _ = await MemoryReader(suggester: nil, finder: nil).read(story.project)
    print("First reading \(first), again \(second), without the rules \(bare.duration(to: .now)). Same: \(again.record == reading.record)")
    for entity in reading.record.entities.sorted(by: { $0.mentions.count > $1.mentions.count }) {
        let kind = if case .known(let kind) = entity.kind { kind.rawValue + (entity.kindJudgement.certainty == .question ? "?" : "") } else { "?" }
        print("\(entity.mentions.count) \(kind): \(entity.names.map(\.text).joined(separator: ", "))")
    }
    print("Passed over: \(reading.report.passedOver.joined(separator: ", "))")
} else {
    print(NameScore.head)
    var details: [String] = []
    func score(_ title: String, _ stories: [PracticeStory], _ suggester: (any NameSuggester)?, _ finder: NameFinder?) async {
        var score = NameScore()
        for story in stories { score.add(story, await MemoryReader(suggester: suggester, finder: finder).read(story.project).record) }
        print(score.line(title))
        details += ["", title] + score.details
    }
    let passages = try PracticePassage.all(), second = try PracticeStory.second()
    await score("Second story, plain rules", [second], nil, NameFinder())
    await score("Second story, Apple's model", [second], try Replay("second-story"), nil)
    for set in ["seen", "first", "second"] {
        let stories = passages.filter { $0.set == set }.map(\.story)
        await score("Passages, \(set), plain rules", stories, nil, NameFinder())
        await score("Passages, \(set), Apple's model", stories, try Replay("passages"), nil)
    }
    for novel in try PracticeStory.novels() {
        await score("\(novel.name), plain rules", [novel], nil, NameFinder())
        await score("\(novel.name), Apple's model", [novel], try Replay(novel.name), nil)
    }
    let third = try PracticeStory.third(), last = try PracticePassage.passages(in: "third-passages").map(\.story)
    await score("Third story, plain rules", [third], nil, NameFinder())
    await score("Third story, Apple's model", [third], try Replay(third.name), nil)
    await score("Passages, third, plain rules", last, nil, NameFinder())
    await score("Passages, third, Apple's model", last, try Replay("third-passages"), nil)
    print(details.joined(separator: "\n"))
}
