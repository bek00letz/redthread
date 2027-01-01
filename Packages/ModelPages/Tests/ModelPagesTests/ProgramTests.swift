import Foundation
import LanguageModels
import OnlineClient
import OnlineModels
import StoryMemory
import StoryReading
import Testing
@testable import ModelPages

/// Models of a program on this Mac: found by themselves, chosen by the author, and never asked about a yes or a key.
@MainActor final class ProgramTests {
    private static let ollama = Service.onThisMac[0]
    /// As the program itself: nil is closed.
    private final class Room { var list: String?, isThere = true, opened = 0 }
    private let bench = Bench(), room = Room()
    private lazy var models = Models(helper: bench.helper, keys: bench.keys, apple: Invented.apple, programs: programs, defaults: bench.defaults)
    private lazy var adding = Adding(models) { [weak self] in self?.isDone = true }
    private var isDone = false

    private var programs: Programs {
        Programs(memory: 16 << 30, start: .milliseconds(5), isThere: { [room] _ in room.isThere }, open: { [room] _ in room.opened += 1; return true })
    }

    private static func model(_ name: String, _ size: Int, _ more: String = "") -> String { #"{"name":"\#(name)","size":\#(size)\#(more)}"# }
    private static let several = [
        model("huge:30b", 19_000_000_000), model("lamp:400b-cloud", 384, #","remote_host":"https://ollama.com:443""#), model("lamp:14b", 9_300_000_000),
        model("wick:1b", 1_300_000_000), model("lamp:8b", 5_200_000_000),
    ].joined(separator: ",")

    /// - Parameter list: nil if it isn't open.
    private func answer(_ list: String?, _ text: String = Invented.good) {
        bench.helper.answer { request in
            guard let list else { throw URLError(.cannotConnectToHost) }
            return (200, request.httpMethod == "GET" ? "{\"models\":[\(list)]}" : #"{"message":{"role":"assistant","content":"\#(text)"},"done":true,"done_reason":"stop"}"#)
        }
    }

    private func look() -> Task<Void, Never> { Task { await adding.lookAround(every: .milliseconds(5)) } }
    private var standing: Standing? { adding.programs.first { $0.service == Self.ollama }?.standing }
    private var works: Bool { if case .works = adding.check { true } else { false } }
    private var paths: [String] { bench.helper.requests.map { $0.url!.path() } }

    @Test func fromTheListToReading() async throws {
        answer(Self.several)
        let looking = look()
        try await wait { if case .models = standing { true } else { false } }
        #expect(Set(paths).isSubset(of: ["/api/tags", "/api/v1/models"]), "Looking loads nothing")
        adding.press(Self.ollama)
        await looking.value
        #expect(adding.found.map(\.id) == ["lamp:8b", "wick:1b", "lamp:14b", "huge:30b", "lamp:400b-cloud"])
        #expect(adding.chosen?.id == "lamp:8b" && adding.check == .nothingYet && adding.canCheck && !adding.canAdd)
        // Going through the list loads nothing either.
        for id in ["huge:30b", "lamp:8b"] { adding.choose(id) }
        try await Task.sleep(for: .milliseconds(50))
        #expect(!paths.contains("/api/chat"))
        adding.go()
        try await wait { works }
        adding.go()
        try await wait { isDone }
        #expect(models.choices.line == "Read by lamp:8b" && models.choices.added[0].isOnThisMac)
        #expect(bench.helper.told.allSatisfy { ["models", "tryOut"].contains($0) })
        let reading = models.readingModel(for: { "book-1" })
        #expect(ReadingJob.allCases.allSatisfy { !reading.access(for: $0).waitsForAuthor && reading.access(for: $0).extraTime > .zero })
        #expect(bench.helper.requests.allSatisfy { $0.url?.host() == "127.0.0.1" })
    }

    /// The keychain would be a surprise here, and macOS could ask for a password.
    @Test func nobodyLooksForAKey() async throws {
        await bench.keys.fail(.notAllowed)
        answer(Self.several)
        models.change { $0.add(AddedModel(OnlineCard(id: "lamp:8b", holds: 8_192, place: .thisMac), at: Self.ollama)) }
        let names = try #require(models.readingModel(for: { "book-1" }).names)
        _ = try? await names.suggest(SuggestionRequest(passage: "Wenna climbed the stairs.", language: "en"))
        #expect(paths.contains("/api/chat") && models.trouble(in: "book-1") == nil)
        #expect(await models.remove(models.choices.added[0]) == [])
        #expect(models.choices.everything == .apple)
    }

    @Test func oneThatRunsOnlineAsksLikeAnyOther() {
        let model = AddedModel(OnlineCard(id: "lamp:400b-cloud", place: .online), at: Self.ollama)
        models.change { $0.add(model) }
        #expect(!model.isOnThisMac && model.whereabouts == "Online, Ollama")
        #expect(ReadingJob.allCases.allSatisfy { models.readingModel(for: { "b" }).access(for: $0).waitsForAuthor })
        let consent = Consent(Invented.book, to: model, for: [.ties], Invented.waiting[.ties]!)
        #expect(consent.title == "Send “The Salt Ferry” to Ollama?" && consent.promise.text.contains("not on this Mac") && consent.tokens.contains("your plan there"))
    }

    /// Nobody can tell which computer answers there, so it is never taken for this one.
    @Test func lmStudioAlwaysAsks() {
        let studio = Service.onThisMac[1], card = OnlineCard(id: "lamp", place: .thisMacOrAnother, bytes: 4_600_000_000), model = AddedModel(card, at: studio)
        models.change { $0.add(model) }
        #expect(!model.isOnThisMac && model.whereabouts == "On this Mac or another of yours, LM Studio")
        #expect(ReadingJob.allCases.allSatisfy { models.readingModel(for: { "b" }).access(for: $0).waitsForAuthor })
        #expect(models.readingModel(for: { "b" }).access(for: .ties).extraTime > .zero, "It has to be loaded too")
        #expect(card.long(studio, memory: 16 << 30).contains("You are asked before") && Fit(card, memory: 16 << 30) == .fine)
        let consent = Consent(Invented.book, to: model, for: [.ties], Invented.waiting[.ties]!)
        #expect(consent.promise.text.contains("another computer") && consent.tokens.contains("They cost nothing."))
    }

    @Test func whatIsMissingIsSaidAndAppearsByItself() async throws {
        answer(nil)
        room.isThere = false
        let looking = look()
        try await wait { standing == .missing }
        #expect(Shown(AddModelPage(adding)).says("you can get it on their site"))
        room.isThere = true
        try await wait { standing == .closed }
        #expect(room.opened == 0, "Nothing opens by itself")
        adding.press(Self.ollama)
        try await wait { room.opened == 1 }
        #expect(standing == .opening)
        answer("")
        try await wait { standing == .empty }
        #expect(Shown(AddModelPage(adding)).says("Download one there"))
        answer(Self.several)
        try await wait { if case .models = standing { true } else { false } }
        #expect(Shown(AddModelPage(adding)).says("4 models, and 1 online"))
        looking.cancel()
    }

    @Test func closedWhileItIsTriedItCanBeOpened() async throws {
        answer(Self.several)
        let looking = look()
        try await wait { if case .models = standing { true } else { false } }
        adding.press(Self.ollama)
        await looking.value
        answer(nil)
        adding.go()
        try await wait { adding.check == .problem(.notOpen) }
        answer(Self.several)
        adding.openAndTry()
        try await wait { works }
        #expect(room.opened == 1)
    }

    /// Where the reading is: what is wrong, and the button that helps.
    @Test func theStripOpensIt() async throws {
        let model = AddedModel(OnlineCard(id: "lamp:8b", place: .thisMac), at: Self.ollama)
        models.change { $0.add(model) }
        models.state.note(.notOpen, Self.ollama.address, model: model.card.id, book: "book-1")
        var pressed = false
        let strip = Shown(ModelStrip(ModelStrip.Content(models, Invented.book, nil), Invented.book, models) { if case .open(let one) = $0 { pressed = one == model } }, width: 300)
        #expect(strip.says("Ollama isn’t open. Reading goes on by itself once it answers."))
        try strip.press("Open Ollama")
        #expect(pressed)
        await models.open(Self.ollama)
        #expect(room.opened == 1 && models.trouble(in: "book-1") == nil)
    }

    @Test(arguments: [(5, 16, Fit.fine), (9, 16, .slow), (19, 16, .tooBig), (9, 32, .fine), (19, 32, .slow)]) func whatFits(_ size: Int, _ memory: Int, _ fit: Fit) {
        let card = OnlineCard(id: "a", holds: 8_192, place: .thisMac, bytes: size * 1_000_000_000)
        #expect(Fit(card, memory: memory << 30) == fit)
        #expect(card.long(Self.ollama, memory: memory << 30).contains("\(memory)\u{a0}GB"))
    }

    /// Whoever hands in no programs, such as every other test, has nothing on this Mac looked for.
    @Test func withoutProgramsNobodyLooks() async {
        let plain = Adding(bench.models) {}
        await plain.lookAround()
        #expect(plain.programs.isEmpty && bench.helper.told.isEmpty)
    }
}
