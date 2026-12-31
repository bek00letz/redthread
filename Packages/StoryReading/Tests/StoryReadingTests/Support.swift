import Foundation
import LanguageModels
import PracticeBook
import ProjectFile
import ProjectModel
import ProjectSession
import StoryFacts
import StoryMemory
import StoryTime
import Synchronization
@testable import StoryReading

/// Working folders for one test, and projects opened in them.
final class Desk {
    let url: URL
    let folders: WorkFolders

    init() throws {
        url = FileManager.default.temporaryDirectory.appending(path: "reading-\(UUID().uuidString)", directoryHint: .isDirectory)
        folders = WorkFolders(root: url.appending(path: "Work", directoryHint: .isDirectory), fileExtension: "project")
        try FileManager.default.createDirectory(at: folders.root, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: url) }

    @MainActor func open(_ project: Project) throws -> ProjectSession {
        let place = url.appending(path: "\(project.id).project", directoryHint: .isDirectory)
        if !FileManager.default.fileExists(atPath: place.path) {
            var package = ProjectPackage(project: project)
            try package.save(to: place)
        }
        return ProjectSession(try OpenedProject.open(place, folders: folders))
    }
}

/// A battery and a power switch for the tests.
final class Weather: ReadingConditions {
    private let now: Mutex<Waiting?>
    init(_ waiting: Waiting? = nil) { now = Mutex(waiting) }
    var waiting: Waiting? { now.withLock { $0 } }
    func turn(_ waiting: Waiting?) { now.withLock { $0 = waiting } }
}

extension ReadingPace {
    /// Everything as in the app, a hundred times faster, but for the limits of an answer. An invented model answers at once, and
    /// when the Mac is busy with something else even that can take a while. A slow answer is rightly asked for again, so with short
    /// limits a test couldn't count on anything.
    static var hurried: ReadingPace {
        var pace = ReadingPace()
        pace.pause = .milliseconds(20)
        pace.betweenResults = .milliseconds(50)
        pace.retry = .milliseconds(30)
        pace.betweenSaves = .milliseconds(20)
        return pace
    }

    /// For tests about models that are too slow.
    static var impatient: ReadingPace {
        var pace = hurried
        pace.limits.timePerPiece = .milliseconds(200)
        pace.timePerPhrase = .milliseconds(200)
        pace.timePerChapter = .milliseconds(400)
        return pace
    }
}

extension ReadingModel {
    static func practice(_ suggester: PracticeSuggester, state: @escaping @Sendable (LanguageTag) -> ModelState = { _ in .ready }) -> ReadingModel {
        // One that hangs counts as lost sooner than for people.
        ReadingModel(names: suggester, phrases: PracticeSorter(suggester), line: ModelLine(patience: .milliseconds(100)), state: state)
    }
}

extension BookReader {
    convenience init(_ session: ProjectSession, _ suggester: PracticeSuggester?, _ weather: Weather = Weather(), pace: ReadingPace = .hurried) {
        self.init(session, model: suggester.map { .practice($0) }, conditions: weather, pace: pace)
    }
}

struct TookTooLong: Error {}

/// Waits for something to become true. It counts how often it looked and not how long it took, because on a busy Mac
/// seconds pass without a single look.
@MainActor func wait(until isTrue: () -> Bool) async throws {
    for _ in 0..<12_000 {
        if isTrue() { return }
        try await Task.sleep(for: .milliseconds(5))
    }
    throw TookTooLong()
}

/// A reading of this project from nothing, by a Mac that never saw it.
@MainActor func readingFromNothing(_ project: Project, _ suggester: PracticeSuggester? = PracticeSuggester()) async throws -> BookReading {
    let desk = try Desk(), session = try desk.open(project), reader = BookReader(session, suggester)
    try await wait { reader.isAtRest }
    await reader.close()
    return reader.reading!
}

extension BookReading {
    /// All it says, with a name for every identity. Which identity somebody has depends on what they were called first.
    var gist: [String] {
        var lines = record.entities.map { "\($0)" }
        lines += record.containments.map { "\($0)" } + facts.facts.map { "\($0)" } + facts.questions.map { "\($0)" }
        lines += facts.pairs.map { "\($0)" } + timeline.moments.map { "\($0)" } + timeline.mismatches.map { "\($0)" }
        lines += questions.map { "\($0.subject) \($0.passages)" } + gaps.map { "\($0)" } + lostAnswers.map { "\($0)" }
        let labels = Dictionary(record.entities.map { ($0.id.uuid.uuidString, $0.label) }, uniquingKeysWith: { first, _ in first })
        return lines.map { line in
            line.replacing(/[0-9A-Fa-f]{8}(-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}/) { labels[String($0.output.0).uppercased()] ?? String($0.output.0).uppercased() }
        }.sorted()
    }

    /// What one says and the other doesn't. Empty when they say the same.
    func difference(from other: BookReading) -> [String] {
        gist.difference(from: other.gist).map { change in
            switch change {
            case .insert(_, let line, _): "+ \(line)"
            case .remove(_, let line, _): "- \(line)"
            }
        }
    }

    /// Every passage it speaks of.
    var everyPassage: [Passage] {
        record.entities.flatMap { $0.mentions.map(\.passage) } + facts.facts.flatMap { [$0.words, $0.sentence] + $0.alsoAt }
            + questions.flatMap(\.passages) + timeline.moments.compactMap { $0.expression?.passage }
    }
}

extension ProjectSession {
    func type(_ text: String, replacing range: Range<Int>, in id: SectionID) throws {
        try change("Typing") { project, ids in
            try project.type(text, replacing: range, in: id, ids: &ids)
            return nil
        }
    }
}
