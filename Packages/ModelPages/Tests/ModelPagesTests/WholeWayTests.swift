import Foundation
import InventedText
import LanguageModels
import OnlineClient
import OnlineModels
import ProjectFile
import ProjectModel
import ProjectSession
import StoryReading
import Testing
@testable import ModelPages

/// A book, the reading, the app's choices and the helper together. Only the network is invented. These began as attempts to get
/// a book out without a yes.
@MainActor @Suite(.serialized) final class WholeWayTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "whole-\(UUID().uuidString)", directoryHint: .isDirectory)
    deinit { try? FileManager.default.removeItem(at: root) }

    private struct Dice: RandomNumberGenerator {
        var at: UInt64
        mutating func next() -> UInt64 { at = at &* 6364136223846793005 &+ 1442695040888963407; return at ^ (at >> 29) }
    }
    private struct Fine: ReadingConditions { var waiting: Waiting? { nil } }

    private static let paragraphs = [
        "Wenna Tarrow climbed the stairs of the lighthouse with a can of lamp oil in each hand, and she counted them aloud as her father had. At the top Captain Drewe was waiting, and he looked at the sky and not at her.",
        "In the kitchen Isolde Pask cut the bread. She had told Corin about the letter from Fennick, and he had read it twice and put it in the stove. Neither of them had spoken since then.",
        "By noon the boats were in. Old Merrin Hale stood on the quay in Port Sennet with his hat in his hands, and when Wenna came down he told her what the sea had given back, and what it had kept.",
    ]

    private func save(chapters: Int, _ name: String = "Book", _ seed: UInt64 = 7) throws -> URL {
        var ids = IdentityMaker(Dice(at: seed)), project = Project(id: ids.make(), title: "Trial")
        for number in 0..<chapters {
            let id = try project.addSection(role: .chapter, ids: &ids)
            let blocks = (0..<4).map { TextBlock(id: ids.make(), text: ExactString("On day \(number * 4 + $0) it began again. " + Self.paragraphs[$0 % 3])) }
            try project.setSection(ProjectSection(header: project.sections[id]!.header, scenes: [ProjectScene(id: ids.make(), blocks: blocks)]))
        }
        let place = root.appending(path: name + ".project", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root.appending(path: "Work"), withIntermediateDirectories: true)
        var package = ProjectPackage(project: project)
        try package.save(to: place)
        return place
    }

    private func open(_ file: URL) throws -> ProjectSession {
        ProjectSession(try OpenedProject.open(file, folders: WorkFolders(root: root.appending(path: "Work", directoryHint: .isDirectory), fileExtension: "project")))
    }

    private func reader(_ session: ProjectSession, _ bench: Bench) -> BookReader {
        var pace = ReadingPace()
        (pace.pause, pace.betweenResults, pace.retry, pace.betweenSaves) = (.milliseconds(20), .milliseconds(50), .milliseconds(30), .milliseconds(20))
        return BookReader(session, model: bench.models.readingModel(for: { [file = session.bookFile] in file.id }), conditions: Fine(), pace: pace)
    }

    /// A model that does what it is told, as well as it can.
    nonisolated private static func honest(_ request: URLRequest) -> (Int, String) {
        let body = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
        let text = body.contains("\\nWords: ") ? "Corin: person\\nFennick: place\\nWenna: person"
            : ["Wenna Tarrow", "Captain Drewe", "Isolde Pask", "Merrin Hale"].filter(body.contains).map { "person: " + $0 }.joined(separator: "\\n")
        return (200, #"{"content":[{"type":"text","text":"\#(text.isEmpty ? "none" : text)"}],"stop_reason":"end_turn","usage":{"input_tokens":12,"output_tokens":3}}"#)
    }

    private func bench(ties: Bool = false) async throws -> Bench {
        let bench = Bench(AddedModel(OnlineCard(id: "claude-sonnet", name: "Claude Sonnet 5.6", holds: 200_000), at: Invented.anthropic, isGoodForChapters: ties))
        try await bench.keys.keep(ServiceKey(Invented.secret, for: Invented.anthropic.address)!)
        bench.helper.answer { Self.honest($0) }
        return bench
    }

    /// What was shown is what went, give or take what the first answers decide.
    @Test(arguments: [false, true]) func aBookIsReadToItsEndAfterOneYes(_ ties: Bool) async throws {
        let bench = try await bench(ties: ties), session = try open(try save(chapters: 6)), reader = reader(session, bench)
        try await wait { reader.isAtRest }
        let waiting = try #require(reader.waitingForAuthor), shown = bench.models.amounts(waiting).reduce(0) { $0 + $1.amount.words }
        #expect(bench.helper.requests.isEmpty)
        _ = try await bench.helper.send(.sayYes(book: session.bookFile.id, Invented.anthropic, words: shown))
        reader.readNow()
        try await wait { reader.isAtRest || bench.models.trouble(in: session.bookFile.id) != nil }
        #expect(bench.models.trouble(in: session.bookFile.id) == nil)
        #expect(await reader.leftForAuthor() == nil, "Nothing is left")
        let went = await bench.helper.sent.reduce(0) { $0 + $1.words }
        #expect(went > shown * 8 / 10 && went < shown * 12 / 10, "\(shown) shown and \(went) sent")
        await reader.close()
    }

    /// A model of a program on this Mac reads by itself, as Apple's does. Nobody says yes, nothing is noted as sent, and nothing
    /// goes anywhere but to this Mac.
    @Test func aBookIsReadOnThisMacWithoutAYes() async throws {
        let model = AddedModel(OnlineCard(id: "lamp:8b", holds: 8_192, place: .thisMac), at: Service.onThisMac[0]), bench = Bench(model)
        bench.helper.answer { request in
            if request.httpMethod == "GET" { return (200, #"{"models":[{"name":"lamp:8b","size":5200000000}]}"#) }
            let body = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
            let text = body.contains("Say how they are tied") || body.contains("How old somebody looks") ? "none" : body.contains("\\nWords: ") ? "Corin: person"
                : ["Wenna Tarrow", "Captain Drewe", "Isolde Pask", "Merrin Hale"].filter(body.contains).map { "person: " + $0 }.joined(separator: "\\n")
            return (200, #"{"message":{"role":"assistant","content":"\#(text.isEmpty ? "none" : text)"},"done":true,"done_reason":"stop"}"#)
        }
        let session = try open(try save(chapters: 2)), reader = reader(session, bench)
        try await wait { reader.isAtRest && reader.reading?.isComplete == true }
        #expect(reader.waitingForAuthor == nil && bench.models.trouble(in: session.bookFile.id) == nil)
        #expect(bench.helper.requests.contains { $0.httpMethod == "POST" })
        #expect(bench.helper.requests.allSatisfy { $0.url?.host() == ServiceAddress.thisMac })
        let sent = await bench.helper.sent, yeses = await bench.helper.yeses
        #expect(sent.isEmpty && yeses.isEmpty)
        await reader.close()
    }

    @Test func aCopyInTheFinderAsksAgain() async throws {
        let bench = try await bench(), file = try save(chapters: 2), first = try open(file)
        _ = try await bench.helper.send(.sayYes(book: first.bookFile.id, Invented.anthropic, words: 10_000))
        first.bookFile.keep()
        await first.close()
        let other = root.appending(path: "Book copy.project", directoryHint: .isDirectory)
        try FileManager.default.copyItem(at: file, to: other)
        for (place, mayGo) in [(other, false), (file, true)] {
            let session = try open(place), reader = reader(session, bench)
            try await wait { reader.isAtRest }
            reader.readNow()
            try await wait { reader.isAtRest || bench.models.trouble(in: session.bookFile.id) != nil }
            #expect(bench.helper.requests.isEmpty == !mayGo, "\(place.lastPathComponent)")
            await reader.close()
            await session.close()
        }
    }

    /// The yes was for the file from before.
    @Test func saveAsStopsWhatIsBeingRead() async throws {
        let bench = try await bench(), session = try open(try save(chapters: 6)), reader = reader(session, bench), first = session.bookFile.id
        _ = try await bench.helper.send(.sayYes(book: first, Invented.anthropic, words: 10_000))
        try await wait { reader.isAtRest }
        bench.helper.isHeld = true
        reader.readNow()
        try await wait { bench.helper.requests.count == 1 }
        let copy = await session.snapshot(), file = session.file
        session.saved(try file.write(copy, to: root.appending(path: "Second.project", directoryHint: .isDirectory), isNewPlace: true), isNamed: true)
        bench.helper.isHeld = false
        try await wait { bench.models.trouble(in: session.bookFile.id) != nil }
        #expect(session.bookFile.id != first)
        #expect(bench.helper.requests.count == 1)
        await reader.close()
    }

    /// Two books and one model. The second waits in line while its author changes their mind.
    @Test(arguments: ["closed", "no model", "paused"]) func aBookThatWaitsInLine(_ what: String) async throws {
        let bench = try await bench(), sessions = [try open(try save(chapters: 2, "One", 7)), try open(try save(chapters: 2, "Two", 99))]
        let readers = sessions.map { reader($0, bench) }
        for session in sessions { _ = try await bench.helper.send(.sayYes(book: session.bookFile.id, Invented.anthropic, words: 10_000)) }
        try await wait { readers.allSatisfy { $0.isAtRest } }
        bench.helper.isHeld = true
        readers[0].readNow()
        try await wait { bench.helper.requests.count == 1 }
        readers[1].readNow()
        try await Task.sleep(for: .milliseconds(200))
        switch what {
        case "closed": await readers[1].close()
        case "paused": readers[1].pause()
        default: readers[1].use(nil)
        }
        bench.helper.isHeld = false
        try await wait { readers[0].isAtRest }
        try await Task.sleep(for: .milliseconds(200))
        #expect(await bench.helper.sent.allSatisfy { $0.errand.book == sessions[0].bookFile.id })
        for reader in readers { await reader.close() }
    }

    /// One passage is two questions. Pause comes between them.
    @Test func pauseHoldsBetweenTwoQuestionsOfOnePassage() async throws {
        let bench = try await bench(), session = try open(try save(chapters: 2)), reader = reader(session, bench)
        _ = try await bench.helper.send(.sayYes(book: session.bookFile.id, Invented.anthropic, words: 10_000))
        try await wait { reader.isAtRest }
        bench.helper.isHeld = true
        reader.readNow()
        try await wait { bench.helper.requests.count == 1 }
        reader.pause()
        bench.helper.isHeld = false
        try await Task.sleep(for: .milliseconds(300))
        #expect(bench.helper.requests.count == 1)
        reader.resume()
        reader.readNow()
        try await wait { reader.isAtRest && reader.waitingForAuthor == nil }
        #expect(await reader.leftForAuthor() == nil)
        await reader.close()
    }

    /// The author pays for all that is read, our instructions as well. So the estimate is held against every letter that goes.
    @Test func theTokensShownAreWhatGoes() async throws {
        let bench = try await bench(ties: true)
        bench.helper.answer { request in
            let body = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
            let names = ["Ilse Brandt", "Tobin", "Greta Holm"].filter(body.contains).map { "person: " + $0 }.joined(separator: "\\n")
            let text = body.contains("You sort a short phrase") ? "moment" : body.contains("Say how they are tied") || names.isEmpty ? "none" : body.contains("\\nWords: ") ? "Merrow: neither" : names
            return (200, #"{"content":[{"type":"text","text":"\#(text)"}],"stop_reason":"end_turn"}"#)
        }
        let place = root.appending(path: "Cast.project", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root.appending(path: "Work"), withIntermediateDirectories: true)
        var package = ProjectPackage(project: try InventedText.cast())
        try package.save(to: place)
        let session = try open(place), reader = reader(session, bench)
        try await wait { reader.isAtRest }
        let waiting = try #require(reader.waitingForAuthor), part = try #require(bench.models.amounts(waiting).first)
        _ = try await bench.helper.send(.sayYes(book: session.bookFile.id, Invented.anthropic, words: part.amount.words))
        reader.readNow()
        try await wait { reader.isAtRest && reader.waitingForAuthor == nil }
        let sent = try bench.helper.requests.compactMap(\.httpBody).map { try JSONDecoder().decode(Body.self, from: $0) }
        let letters = sent.reduce(0) { $0 + $1.system.count + $1.messages.reduce(0) { $0 + $1.content.count } }
        #expect(!sent.isEmpty && sent.allSatisfy { !$0.system.isEmpty })
        // English has about four letters to a token. Too much is better than too little, but not by much.
        #expect(part.amount.tokens >= letters / 4 && part.amount.tokens <= letters * 2 / 5, "\(part.amount.tokens) shown for \(letters) letters")
        await reader.close()
    }

    private struct Body: Decodable {
        struct Message: Decodable { var content: String }
        var system: String, messages: [Message]
    }
}
