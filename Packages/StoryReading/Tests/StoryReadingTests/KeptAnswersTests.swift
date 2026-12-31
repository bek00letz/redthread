import AppleReading
import Foundation
import LanguageModels
import PracticeBook
import PracticeModel
import ProjectModel
import Testing
@testable import StoryReading

/// An invented book as the first build that people have read it: every question it asked, to the letter, and the file it
/// kept on the Mac. The answers were made up, in the shape Apple's model gives them, with a refusal and one that makes no
/// sense. Never record these anew. They stand for files on people's Macs.
@MainActor struct KeptAnswersTests {
    private static func fixture(_ name: String) throws -> Data {
        try Data(contentsOf: URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Fixtures/\(name)-by-the-first-build.json"))
    }

    private let recording: ModelRecording, kept: Data

    init() throws {
        recording = try JSONDecoder().decode(ModelRecording.self, from: Self.fixture("asked"))
        kept = try Self.fixture("kept")
    }

    private func book() throws -> Project {
        var book = try PracticeBook.project(chapters: 3, wordsPerChapter: 700), ids = IdentityMaker()
        for (chapter, words) in zip(book.outline.all, [
            "Mara Voss had a laugh. Tobin Hale was out of breath. Ilse Brandt kept a boarding house in Vell. ", "Greta Holm had a cough. Oskar Lind had a plan. ",
            "Pim Arden had a stammer. Larkhouse had three rooms. ",
        ]) { try book.type(words, replacing: 0..<0, in: chapter, ids: &ids) }
        return book
    }

    /// What came from the model, as it stands in the file. The rest is worked out again at every reading.
    private func answers(_ file: Data) throws -> NSDictionary {
        let all = try #require(try JSONSerialization.jsonObject(with: file) as? [String: Any]), memory = try #require(all["memory"] as? [String: Any])
        return try ["version": #require(all["version"]), "names": #require(memory["answers"]), "phrases": #require(all["facts"]), "setAside": #require(all["setAside"])]
    }

    @Test func whatPeopleHaveIsNeitherReadAgainNorLost() async throws {
        let desk = try Desk(), book = try book(), file = desk.folders.reading(book.id), model = PracticeModel(recording)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try kept.write(to: file)
        let reader = BookReader(try desk.open(book), model: ReadingModel(SharedModel(model)), conditions: Weather(), pace: .hurried)
        try await wait { reader.isAtRest }
        await reader.close()
        #expect(model.asked == 0)
        #expect(reader.reading?.gaps.count == 2)
        #expect(try answers(Data(contentsOf: file)) == answers(kept))

        let anew = PracticeModel(recording), other = try Desk()
        let first = BookReader(try other.open(book), model: ReadingModel(SharedModel(anew)), conditions: Weather(), pace: .hurried)
        try await wait { first.isAtRest }
        await first.close()
        #expect(reader.reading!.difference(from: first.reading!) == [])
    }

    @Test func asksTheSameToTheLetterAndKeepsTheSame() async throws {
        let desk = try Desk(), book = try book(), model = PracticeModel(recording)
        let reader = BookReader(try desk.open(book), model: ReadingModel(SharedModel(model)), conditions: Weather(), pace: .hurried)
        try await wait { reader.isAtRest }
        await reader.close()
        #expect(model.unknown.isEmpty)
        #expect(model.asked == recording.answers.count)
        #expect(try answers(Data(contentsOf: desk.folders.reading(book.id))) == answers(kept))
    }

    /// Two open books read by one model take turns, and waiting for the other is not taken for a model that doesn't answer.
    @Test func booksTakeTurnsAndWaitingIsNoFailure() async throws {
        let desks = [try Desk(), try Desk()], model = PracticeModel(recording, time: .milliseconds(5)), shared = SharedModel(model)
        let readers = try desks.map { BookReader(try $0.open(book()), model: ReadingModel(shared), conditions: Weather(), pace: .hurried) }
        // The author asks something that takes longer than any one question of the reading may.
        let limit = ReadingPace.hurried.limits.timePerPiece
        try await shared.line.turn(.author) { try await Task.sleep(for: limit * 3) }
        try await wait { readers.allSatisfy(\.isAtRest) }
        #expect(model.mostAtOnce == 1)
        #expect(model.unknown.isEmpty)
        for reader in readers {
            #expect(reader.reading?.model == .ready && reader.reading?.gaps.count == 2)
            await reader.close()
        }
        #expect(model.asked == recording.answers.count * 2)
    }

    /// Builds that people have can't read a file with a problem they don't know.
    @Test func anOlderBuildKnowsEveryProblemThatIsKept() async throws {
        let desk = try Desk(), project = try PracticeBook.project(chapters: 1, wordsPerChapter: 300)
        let reader = BookReader(try desk.open(project), PracticeSuggester(.failing(.tooLong)))
        try await wait { reader.isAtRest }
        await reader.close()
        let file = try JSONDecoder().decode(StoredReading.self, from: Data(contentsOf: desk.folders.reading(project.id)))
        #expect(!file.setAside.isEmpty && Set(file.setAside.values) == [.unreadable])
    }
}
