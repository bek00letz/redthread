// Shows what the plain rules find, Apple's recorded answers, and the two together. Asks no model and sends nothing.
//
//   swift run -c release TryNames            the marked texts, with everything that went wrong
//   swift run -c release TryNames <file> [language]     the names in a text of your own, and how long it took
import Foundation
import LanguageModels
import PracticeStories
import ProjectModel
import StoryMemory

struct Replay: NameSuggester {
    let entries: [Recording.Entry], fingerprint = "recorded"

    init(_ names: [String]) throws {
        entries = try names.flatMap { try JSONDecoder().decode(Recording.self, from: Data(contentsOf: PracticeStory.recording(of: $0))).entries }
    }

    func suggest(_ request: SuggestionRequest) async throws -> Suggestion {
        guard let answer = entries.first(where: { $0.passage == request.passage })?.answer else { throw ModelProblem.refused }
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
    /// Rules alone, a model alone, and both as the app does it.
    func compare(_ title: String, _ stories: [PracticeStory], _ recording: [String]) async throws {
        await score("\(title), rules alone", stories, nil, NameFinder())
        let model = try Replay(recording)
        await score("\(title), model alone", stories, model, nil)
        await score("\(title), rules and then the model", stories, model, NameFinder())
    }
    let passages = try PracticePassage.all().map(\.story), second = try PracticeStory.second(), novels = try PracticeStory.novels()
    try await compare("Second story", [second], [second.name])
    try await compare("Passages", passages, ["passages"])
    try await compare("Novels", novels, novels.map(\.name))
    try await compare("All of these", [second] + passages + novels, [second.name, "passages"] + novels.map(\.name))
    let third = try PracticeStory.third(), last = try PracticePassage.passages(in: "third-passages").map(\.story)
    try await compare("Third set", [third] + last, [third.name, "third-passages"])
    await score("Names of several words, rules alone", try PracticePassage.passages(in: "phrase-passages").map(\.story), nil, NameFinder())
    print(details.joined(separator: "\n"))
}
