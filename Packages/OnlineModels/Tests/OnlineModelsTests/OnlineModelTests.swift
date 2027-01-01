import Foundation
import LanguageModels
@testable import OnlineClient
import OnlineHelper
import OnlineModels
import Synchronization
import Testing

/// An online model behind the one door to all models.
struct OnlineModelTests {
    final class Clock: Sendable {
        private let time = Mutex(Invented.day)
        var now: Date { time.withLock { $0 } }
        func pass(_ seconds: TimeInterval) { time.withLock { $0 += seconds } }
    }

    let clock = Clock()
    let question = ModelQuestion("Who is there?", about: Invented.page, mostTokens: 300)

    private func model(_ network: InventedNetwork, keys: InventedKeys = InventedKeys(Invented.key(Invented.anthropic)), yes: Bool = true, state: OnlineState? = nil) async -> OnlineModel {
        OnlineModel(
            Invented.model, at: Invented.anthropic, for: Invented.errand.job, of: { Invented.errand.book }, helper: Direct(helper: await helper(network, yesTo: yes ? Invented.anthropic : nil)), keys: keys,
            state: state ?? OnlineState(now: { [clock] in clock.now })
        )
    }

    @Test func itAnswersLikeAnyOther() async throws {
        let model = await model(InventedNetwork(.init(body: Invented.message("Wenna"))))
        #expect(model.problem(in: nil) == nil)
        #expect(try await model.answer(question) == "Wenna")
        #expect(model.card.holds == 200_000)
        // Another service may have a model of the same name.
        #expect(model.card.fingerprint(asking: "ties 1") == "Lamp 1/ties 1/https://api.anthropic.com/v1#lamp-1")
    }

    @Test(arguments: [401, 402, 403, 404]) func whatTheAuthorHasToMendStopsEverything(_ status: Int) async {
        let network = InventedNetwork(.init(status: status), .init(body: Invented.message("Wenna")))
        let state = OnlineState(now: { [clock] in clock.now }), model = await model(network, state: state)
        for _ in 0..<3 { await #expect(throws: ModelProblem.unavailable) { try await model.answer(question) } }
        clock.pass(100_000)
        #expect(model.problem(in: nil) == .unavailable)
        #expect(network.sent.count == 1, "It isn't asked again before the author did something")
        state.goOn(Invented.anthropic.address)
        await #expect(throws: Never.self) { try await model.answer(question) }
    }

    @Test func theChaptersAreNotedAndNotSent() async throws {
        let network = InventedNetwork(.init(body: Invented.message("Wenna")))
        let helper = await helper(network, yesTo: Invented.anthropic)
        let model = OnlineModel(
            Invented.model, at: Invented.anthropic, for: Invented.errand.job, of: { Invented.errand.book }, helper: Direct(helper: helper), keys: InventedKeys(Invented.key(Invented.anthropic)), state: OnlineState()
        )
        _ = try await Asking.$chapters.withValue(["chapter-7"]) { try await model.answer(question) }
        guard case .sent(let sent, _) = await helper.reply(to: .sent(book: Invented.errand.book)) else { return #expect(Bool(false)) }
        #expect(sent.map(\.errand.chapters) == [["chapter-7"]])
        #expect(!String(decoding: network.sent[0].httpBody ?? Data(), as: UTF8.self).contains("chapter-7"))
    }

    @Test func withoutAYesOnlyThatBookStops() async {
        let network = InventedNetwork(.init(body: Invented.message("Wenna")))
        let state = OnlineState(now: { [clock] in clock.now }), model = await model(network, yes: false, state: state)
        await #expect(throws: ModelProblem.unavailable) { try await model.answer(question) }
        #expect(model.halt?.problem == .noYes)
        #expect(state.halt(Invented.anthropic.address, model: "lamp-1", book: "book-2") == nil)
        #expect(network.sent.isEmpty)
    }

    /// They click and wait for it. What stopped the reading is no reason not to try, and the other way round.
    @Test func whatTheAuthorAsksThemselvesIsAlwaysAsked() async throws {
        let network = InventedNetwork(.init(status: 529), .init(body: Invented.message("Wenna"))), state = OnlineState(now: { [clock] in clock.now })
        let address = Invented.anthropic.address, helper = await helper(network, yesTo: Invented.anthropic)
        let own = OnlineModel(
            Invented.model, at: Invented.anthropic, for: "wording", of: { "book-1" }, helper: Direct(helper: helper), keys: InventedKeys(Invented.key(Invented.anthropic)), state: state, isForAuthor: true
        )
        state.note(.amountReached, address, model: "lamp-1", book: "book-1")
        await #expect(throws: OnlineProblem.busy(wait: nil)) { try await own.answer(question) }
        #expect(own.problem(in: nil) == nil)
        #expect(try await own.answer(question) == "Wenna")
        #expect(state.halt(address, model: "lamp-1", book: "book-1")?.problem == .amountReached, "The reading still waits for the author")

        _ = await helper.reply(to: .takeBack(book: "book-1", address))
        state.goOn(address)
        await #expect(throws: OnlineProblem.noYes) { try await own.answer(question) }
        #expect(state.halt(address, model: "lamp-1", book: "book-1") == nil)
    }

    @Test func busyWaitsAMinuteAndGivesUpAfterThreeTimes() async {
        let network = InventedNetwork(.init(status: 529))
        let model = await model(network)
        for time in 1...3 {
            await #expect(throws: ModelProblem.unavailable) { try await model.answer(question) }
            #expect(model.halt?.until == clock.now + 60)
            clock.pass(59)
            #expect(model.problem(in: nil) == .unavailable)
            clock.pass(1)
            #expect(model.problem(in: nil) == nil, "\(time)")
        }
        await #expect(throws: ModelProblem.unavailable) { try await model.answer(question) }
        #expect(model.halt?.problem == .busy(wait: nil) && model.halt?.until == nil)
        clock.pass(100_000)
        #expect(model.problem(in: nil) == .unavailable)
        #expect(network.sent.count == 4)
    }

    @Test func itWaitsAsLongAsTheServiceAsks() async {
        let model = await model(InventedNetwork(.init(status: 429, headers: ["Retry-After": "300"])))
        await #expect(throws: ModelProblem.unavailable) { try await model.answer(question) }
        #expect(model.halt?.until == clock.now + 300)
    }

    @Test func anAnswerBeginsTheCountAnew() async throws {
        let busy = InventedNetwork.Answer(status: 529), good = InventedNetwork.Answer(body: Invented.message("Wenna"))
        let model = await model(InventedNetwork(busy, busy, busy, good, busy))
        for _ in 0..<3 { _ = try? await model.answer(question); clock.pass(60) }
        _ = try await model.answer(question)
        _ = try? await model.answer(question)
        #expect(model.halt?.until != nil)
    }

    @Test func offlineNeverGivesUp() async {
        let model = await model(InventedNetwork(.init(error: .notConnectedToInternet)))
        for _ in 0..<10 {
            _ = try? await model.answer(question)
            #expect(model.halt?.until != nil)
            clock.pass(60)
        }
    }

    @Test func aRefusedPassageStopsNothing() async {
        let model = await model(InventedNetwork(.init(body: Invented.message("", stop: "refusal")), .init(body: Invented.message("Wen", stop: "max_tokens"))))
        await #expect(throws: ModelProblem.refused) { try await model.answer(question) }
        #expect(model.problem(in: nil) == nil)
        await #expect(throws: ModelProblem.unreadable) { try await model.answer(question) }
        #expect(model.problem(in: nil) == nil)
    }

    @Test func withoutAKeyNothingIsAsked() async {
        let network = InventedNetwork(.init(body: Invented.message("Wenna")))
        let none = await model(network, keys: InventedKeys())
        await #expect(throws: ModelProblem.unavailable) { try await none.answer(question) }
        #expect(none.halt?.problem == .noKey)

        let keys = InventedKeys(Invented.key(Invented.anthropic))
        await keys.fail(.notAllowed)
        let locked = await model(network, keys: keys)
        await #expect(throws: ModelProblem.unavailable) { try await locked.answer(question) }
        #expect(locked.halt?.problem == .keyNotRead)
        #expect(network.sent.isEmpty)
    }
}
