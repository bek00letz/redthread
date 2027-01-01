import Foundation
import OnlineClient
import OnlineModels
import Testing
@testable import ModelPages

/// Three steps for whoever has a key, and a key that nobody sees again.
@MainActor final class AddingTests {
    private let bench = Bench()
    private var isDone = false
    private lazy var adding = Adding(bench.models) { [weak self] in self?.isDone = true }

    private var works: Bool { if case .works = adding.check { true } else { false } }
    private var problem: OnlineProblem? { if case .problem(let problem) = adding.check { problem } else { nil } }

    @Test func aServiceAKeyAndAdd() async throws {
        bench.helper.answer(models: ["Claude Sonnet 5.6", "Claude Opus 5.6"])
        adding.choose(Invented.anthropic)
        adding.key = " \(Invented.secret)\n"
        #expect(adding.canCheck && !adding.canAdd)
        adding.go()
        try await wait { works }
        #expect(adding.chosen?.name == "Claude Sonnet 5.6" && adding.found.count == 2)
        #expect(adding.words?.title == "It works")
        #expect(await bench.keys.all.isEmpty && !bench.models.hasAdded, "Nothing is kept before Add")
        adding.go()
        try await wait { isDone }
        #expect(bench.models.choices.line == "Read by Claude Sonnet 5.6")
        #expect(await bench.keys.all[Invented.anthropic.address]?.secret == Invented.secret)
        #expect(adding.key.isEmpty, "Nothing shows the key again")
        #expect(bench.helper.told == ["models", "tryOut"])
        #expect(bench.helper.requests.allSatisfy { $0.url?.host() == "api.anthropic.com" })
        let kept = bench.defaults.dictionaryRepresentation().values.map { ($0 as? Data).map { String(decoding: $0, as: UTF8.self) } ?? "\($0)" }
        #expect(!kept.contains { $0.contains(Invented.secret) })
    }

    @Test func aKeyGoesNowhereByItself() async throws {
        bench.helper.answer(models: ["lamp"])
        adding.choose(Invented.anthropic)
        adding.key = Invented.secret
        try await Task.sleep(for: .milliseconds(700))
        #expect(bench.helper.requests.isEmpty, "Nothing is tried before the author says so")
        adding.back()
        adding.choose(nil)
        adding.key = Invented.secret
        for address in ["https://m", "https://models.ex", "https://models.example/v1"] {
            adding.address = address
            try await Task.sleep(for: .milliseconds(30))
        }
        #expect(bench.helper.requests.isEmpty)
        #expect(adding.canCheck)
        adding.again()
        try await wait { adding.found.count == 1 }
        #expect(Set(bench.helper.requests.compactMap { $0.url?.host() }) == ["models.example"])
        #expect(adding.currentService?.name == "models.example")
        // Another address is another place, and has to be looked at anew.
        adding.address = "https://elsewhere.example"
        #expect(adding.found.isEmpty && !adding.canAdd)
        adding.address = "http://models.example"
        #expect(adding.currentService == nil && !adding.canCheck)
    }

    @Test func everyProblemSaysWhatToDoNext() async throws {
        adding.choose(Invented.anthropic)
        func check(_ answer: () -> Void) async throws -> String {
            answer()
            adding.key = ""
            adding.key = Invented.secret
            adding.go()
            try await wait { problem != nil }
            #expect(!adding.canAdd)
            return try #require(adding.words).text
        }
        #expect(try await check { bench.helper.refuse(401, "authentication_error") }.contains("didn’t accept the key"))
        #expect(try await check { bench.helper.refuse(402, "billing_error") }.contains("no credit left"))
        #expect(adding.page == Invented.anthropic.creditPage)
        #expect(try await check { bench.helper.refuse(529, "overloaded_error") } == "Anthropic is busy just now. Try again in a moment.")
        #expect(try await check { bench.helper.answer { _ in throw URLError(.notConnectedToInternet) } } == "This Mac is offline. Try again when it is back.")
        #expect(try await check { bench.helper.answer(models: []) } == "Anthropic offers no model with this key.")
        // And then it works, without typing anything again.
        bench.helper.answer(models: ["lamp"])
        adding.again()
        try await wait { works }
    }

    @Test func aModelThatCantBeUsedLeavesTheOthers() async throws {
        bench.helper.answer(models: ["lamp-2", "lamp-1"])
        adding.choose(Invented.anthropic)
        adding.key = Invented.secret
        adding.go()
        try await wait { works }
        bench.helper.refuse(404, "not_found_error")
        adding.choose("lamp-1")
        try await wait { problem != nil }
        #expect(adding.words?.text == "lamp-1 is no longer offered. Pick another one.")
        bench.helper.answer(models: [], "I would be happy to help.")
        adding.choose("lamp-2")
        try await wait { works }
        #expect(adding.canAdd, "It can still read names")
        adding.add()
        try await wait { isDone }
        #expect(bench.models.choices.doing(.ties) == .nobody)
    }

    @Test func aSecondModelNeedsNoSecondKey() async throws {
        try await bench.keys.keep(ServiceKey(Invented.secret, for: Invented.anthropic.address)!)
        bench.helper.answer(models: ["lamp"])
        adding.choose(Invented.anthropic)
        try await wait { works }
        #expect(adding.usesKeptKey && adding.key.isEmpty)
        adding.useAnotherKey()
        #expect(adding.found.isEmpty && !adding.canAdd)
    }

    @Test func aKeyTheKeychainDoesntTakeAddsNothing() async throws {
        bench.helper.answer(models: ["lamp"])
        await bench.keys.fail(.notAllowed)
        adding.choose(Invented.anthropic)
        adding.key = Invented.secret
        adding.go()
        try await wait { works }
        adding.add()
        try await wait { adding.check == .notKept }
        #expect(!isDone && !bench.models.hasAdded)
    }

    @Test func anotherKeyTakesThePlaceOfTheOldOneOnlyWhenItWorks() async throws {
        let bench = Bench(Invented.sonnet)
        try await bench.keys.keep(ServiceKey("old", for: Invented.anthropic.address)!)
        bench.models.state.note(.wrongKey, Invented.anthropic.address, model: "claude-sonnet", book: "book-1")
        #expect(bench.models.trouble(in: "book-1")?.steps == [.pasteKey])
        var isDone = false
        let adding = Adding(bench.models, newKeyFor: Invented.sonnet) { isDone = true }
        bench.helper.refuse(401)
        adding.key = Invented.secret
        adding.go()
        try await wait { adding.check == .problem(.wrongKey) }
        #expect(await bench.keys.all.values.first?.secret == "old")
        bench.helper.answer(models: ["Claude Sonnet 5.6"])
        adding.again()
        try await wait { adding.canAdd }
        adding.add()
        try await wait { isDone }
        #expect(await bench.keys.all.values.first?.secret == Invented.secret)
        #expect(bench.models.trouble(in: "book-1") == nil && bench.models.choices.added.count == 1)
    }

    @Test func closingTheSheetStopsAndForgets() async throws {
        bench.helper.isHeld = true
        adding.choose(Invented.anthropic)
        adding.key = Invented.secret
        adding.go()
        try await wait { !bench.helper.requests.isEmpty }
        adding.cancel()
        bench.helper.isHeld = false
        try await Task.sleep(for: .milliseconds(30))
        #expect(isDone && adding.key.isEmpty && adding.found.isEmpty && adding.check == .nothingYet)
    }

    /// Two buttons, or Return and the button, at the same moment.
    @Test func pressingTwiceTriesOnce() async throws {
        bench.helper.answer(models: ["lamp"])
        adding.choose(Invented.anthropic)
        adding.key = Invented.secret
        adding.go()
        adding.go()
        try await wait { works }
        #expect(bench.helper.told == ["models", "tryOut"])
        adding.go()
        adding.go()
        try await wait { isDone }
        #expect(bench.models.choices.added.count == 1)
    }

    @Test func aKeyOfAnotherServiceIsToldAndNotSent() async throws {
        bench.helper.answer(models: ["lamp"])
        adding.choose(Invented.openAI)
        adding.key = "sk-ant-invented-0123456789"
        #expect(adding.words?.title == "This is a key for Anthropic")
        #expect(!adding.canCheck && !adding.canAdd)
        adding.go()
        adding.again()
        try await Task.sleep(for: .milliseconds(30))
        #expect(bench.helper.requests.isEmpty)
        // Nor to an address somebody typed.
        adding.choose(nil)
        adding.key = "sk-ant-invented-0123456789"
        adding.address = "https://models.example/v1"
        #expect(!adding.canCheck)
        adding.chooseOwner()
        #expect(adding.service == Invented.anthropic && adding.canCheck)
        adding.go()
        try await wait { works }
        #expect(Set(bench.helper.requests.compactMap { $0.url?.host() }) == ["api.anthropic.com"])
    }

    /// Cancel is pressed while the keychain asks something or takes its time.
    @Test(arguments: [nil, "old"]) func cancelWhileItIsAddedAddsNothing(_ before: String?) async throws {
        if let before { try await bench.keys.keep(ServiceKey(before, for: Invented.anthropic.address)!) }
        bench.helper.answer(models: ["lamp"])
        adding.choose(Invented.anthropic)
        if before != nil {
            try await wait { works }
            adding.useAnotherKey()
        }
        adding.key = Invented.secret
        adding.go()
        try await wait { works }
        await bench.keys.whileKeeping { [adding] in await adding.cancel() }
        adding.add()
        try await wait { isDone }
        try await Task.sleep(for: .milliseconds(50))
        #expect(!bench.models.hasAdded)
        #expect(await bench.keys.all.values.map(\.secret) == [before].compactMap(\.self), "The key from before is there again")
    }

    @Test func aKeyOfAnotherBuildIsSaid() async throws {
        await bench.keys.fail(.ofAnotherBuild)
        adding.choose(Invented.anthropic)
        try await wait { adding.check == .problem(.keyOfAnotherBuild) }
        #expect(try #require(adding.words).text.contains("Another version of this app keeps the key"))
        #expect(!adding.canCheck && adding.key.isEmpty)
    }

    /// Its address, typed in as another service, is the service itself and no second one.
    @Test func aKnownAddressIsTheKnownService() {
        adding.choose(nil)
        (adding.name, adding.address) = ("Mine", "generativelanguage.googleapis.com/v1beta/openai/")
        #expect(adding.currentService == Invented.google)
    }

    @Test func googleIsARowOfItsOwn() throws {
        let page = Shown(AddModelPage(adding))
        for words in ["Claude", "GPT", "Gemini", "Another service"] { #expect(page.says(words)) }
        #expect(adding.services == Service.known)
    }
}
