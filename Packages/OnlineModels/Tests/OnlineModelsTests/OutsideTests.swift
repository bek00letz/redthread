import Foundation
import LanguageModels
@testable import OnlineClient
@testable import OnlineHelper
@testable import OnlineModels
import Synchronization
import Testing

/// What comes from outside can be anything, and what goes out can get lost on the way. Most of these began as an attack.
struct OutsideTests {
    private let words = OnlineQuestion.words(in: Invented.page), service = Invented.copy

    private func sent(_ helper: Helper) async -> [Sent] { if case .sent(let all, _) = await helper.reply(to: .sent(book: nil)) { all } else { [] } }
    private func gone(_ helper: Helper) async -> Int? { if case .yeses(let all, _) = await helper.reply(to: .yeses(book: nil)) { all.first?.gone } else { nil } }

    // MARK: Lost on the way

    /// Through the app's side, a minute at a time, as the reading does it.
    @Test func awayFromTheNetworkNothingIsUsedUp() async throws {
        let network = InventedNetwork(.init(error: .notConnectedToInternet)), clock = OnlineModelTests.Clock(), state = OnlineState(now: { clock.now })
        let helper = Helper(network, InventedNotebook(), now: { clock.now })
        _ = await helper.reply(to: .sayYes(book: "book-1", service, words: words))
        let model = OnlineModel(Invented.model, at: service, for: "ties", of: { "book-1" }, helper: Direct(helper: helper), keys: InventedKeys(Invented.key(service)), state: state)
        for _ in 0..<5 {
            _ = try? await model.answer(ModelQuestion("Who?", about: Invented.page, mostTokens: 300))
            #expect(model.halt?.problem == .offline)
            clock.pass(61)
        }
        #expect(network.sent.count == 5)
        #expect(await sent(helper).isEmpty, "What never left isn't listed")
        #expect(await gone(helper) == 0)
    }

    @Test(arguments: [URLError.Code.cannotFindHost, .cannotConnectToHost, .serverCertificateUntrusted, .dataNotAllowed]) func whatSurelyStayedDoesntCount(_ code: URLError.Code) async {
        let helper = await helper(InventedNetwork(.init(error: code)), yesTo: service)
        _ = await helper.reply(to: Invented.ask(service))
        #expect(await sent(helper).isEmpty)
        #expect(await gone(helper) == 0)
    }

    @Test(arguments: [URLError.Code.timedOut, .networkConnectionLost, .cancelled, .secureConnectionFailed, .unknown]) func whatMayHaveLeftIsListedAsThatAndCounts(_ code: URLError.Code) async {
        let network = InventedNetwork(.init(error: code), .init(body: Invented.completion("Yes"))), helper = await helper(network, yesTo: service)
        _ = await helper.reply(to: Invented.ask(service))
        #expect(await sent(helper).map { [$0.questions, $0.words, $0.maybeQuestions, $0.maybeWords] } == [[0, 0, 1, words]])
        #expect(await gone(helper) == words)
        _ = await helper.reply(to: Invented.ask(service))
        #expect(await sent(helper).map { [$0.questions, $0.words, $0.maybeQuestions, $0.maybeWords] } == [[1, words, 1, words]])
    }

    /// Somebody read it and said no.
    @Test func aRefusalIsSentForSure() async {
        let helper = await helper(InventedNetwork(.init(status: 429)), yesTo: service)
        _ = await helper.reply(to: Invented.ask(service))
        #expect(await sent(helper).map { [$0.words, $0.maybeWords] } == [[words, 0]])
    }

    /// The Mac goes off while a question is on its way.
    @Test func whatIsOnItsWayStandsThereAsMaybe() async throws {
        final class Slow: Transport {
            let isAsked = Mutex(false)
            func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
                isAsked.withLock { $0 = true }
                try await Task.sleep(for: .seconds(60))
                throw URLError(.timedOut)
            }
        }
        let slow = Slow(), notebook = InventedNotebook(), helper = Helper(slow, notebook)
        _ = await helper.reply(to: .sayYes(book: "book-1", service, words: 100))
        let question = Task { await helper.reply(to: Invented.ask(service)) }
        while !slow.isAsked.withLock({ $0 }) { await Task.yield() }
        let after = Helper(slow, notebook)
        #expect(await sent(after).map(\.maybeWords) == [words])
        #expect(await gone(after) == words)
        question.cancel()
        _ = await question.value
    }

    @Test func manyAtOnceStayBelowTheAmount() async {
        let network = InventedNetwork(.init(body: Invented.completion("Yes"))), helper = Helper(network, InventedNotebook())
        _ = await helper.reply(to: .sayYes(book: "book-1", service, words: words * 5))
        await withTaskGroup(of: Void.self) { group in for _ in 0..<100 { group.addTask { _ = await helper.reply(to: Invented.ask(service)) } } }
        #expect(network.sent.count == 10)
    }

    // MARK: The last moment

    @Test func whoeverHungUpSendsNothing() async {
        let network = InventedNetwork(.init(body: Invented.completion("Yes"))), helper = await helper(network, yesTo: service)
        let question = Task {
            while !Task.isCancelled { await Task.yield() }
            return await helper.reply(to: Invented.ask(service))
        }
        question.cancel()
        #expect(await question.value == .problem(.failed))
        #expect(network.sent.isEmpty)
        #expect(await sent(helper).isEmpty)
    }

    /// The keychain can ask somebody, and meanwhile the book is closed.
    @Test func itIsAskedWhetherItMayGoAfterTheKeyIsThere() async {
        struct SlowKeys: KeyStore {
            let mayGo: Flag, one: ServiceKey
            func key(for address: ServiceAddress) async throws(KeyProblem) -> ServiceKey? { mayGo.set(false); return one }
            func keep(_ key: ServiceKey) async throws(KeyProblem) {}
            func forget(_ address: ServiceAddress) async throws(KeyProblem) {}
        }
        let network = InventedNetwork(.init(body: Invented.completion("Yes"))), helper = await helper(network, yesTo: service), mayGo = Flag(true)
        let model = OnlineModel(Invented.model, at: service, for: "ties", of: { "book-1" }, helper: Direct(helper: helper), keys: SlowKeys(mayGo: mayGo, one: Invented.key(service)), state: OnlineState())
        await #expect(throws: ModelProblem.notAsked) {
            try await Asking.$mayGo.withValue({ mayGo.get() }) { try await model.answer(ModelQuestion("Who?", about: Invented.page, mostTokens: 300)) }
        }
        #expect(network.sent.isEmpty)
        #expect(model.halt == nil)
    }

    // MARK: Numbers and sizes

    @Test(arguments: ["1e300", "999999999999", "-5", "nan", "inf"]) func aLongWaitIsADay(_ wait: String) async throws {
        let helper = await helper(InventedNetwork(.init(status: 429, headers: ["Retry-After": wait], body: "{}")), yesTo: service)
        guard case .problem(.busy(let seconds)) = await helper.reply(to: Invented.ask(service)) else { return #expect(Bool(false)) }
        #expect(seconds.map { (0...86_400).contains($0) } ?? true)
    }

    @Test func waitsInWords() {
        func words(_ wait: Double?) -> String { OnlineProblem.busy(wait: wait).words(Service.known[0], model: "x").text }
        #expect(words(nil).contains("in a minute") && words(-1).contains("in a minute") && words(600).contains("10 minutes"))
        #expect(words(1e300).contains("24 hours") && words(6_000).contains("2 hours"))
    }

    @Test(arguments: ["9223372036854775807", "1e300", "-7", "\"many\"", "null", "3.5"]) func anyNumberCanStandInAnAnswer(_ number: String) async throws {
        let answers: [(Service, String)] = [
            (Invented.copy, #"{"choices":[{"message":{"content":"Yes"},"finish_reason":"stop"}],"usage":{"prompt_tokens":\#(number),"completion_tokens":\#(number)}}"#),
            (Invented.anthropic, #"{"content":[{"type":"text","text":"Yes"}],"stop_reason":"end_turn","usage":{"input_tokens":\#(number),"cache_creation_input_tokens":\#(number),"cache_read_input_tokens":\#(number),"output_tokens":\#(number)}}"#),
        ]
        for (service, body) in answers {
            let helper = await helper(InventedNetwork(.init(body: body)), yesTo: service)
            for _ in 0..<3 {
                guard case .answer("Yes", _) = await helper.reply(to: Invented.ask(service)) else { return #expect(Bool(false), "\(service.name) \(number)") }
            }
            let used = try #require(await sent(helper).first).used
            #expect((0...Count.most).contains(used.read ?? 0) && (0...Count.most).contains(used.written ?? 0))
        }
        let list = InventedNetwork(.init(body: #"{"data":[{"id":"lamp-1","max_input_tokens":\#(number),"max_tokens":\#(number)}]}"#))
        guard case .models(let cards) = await helper(list).reply(to: .models(Invented.anthropic, Invented.key(Invented.anthropic))) else { return #expect(Bool(false)) }
        #expect(cards.map { $0.holds.map { $0 > 0 } ?? true } == [true])
    }

    @Test func aFileWithHugeNumbersIsNoTrouble() async throws {
        let notebook = InventedNotebook(), helper = await helper(InventedNetwork(.init(body: Invented.completion("Yes"))), notebook, yesTo: service)
        _ = await helper.reply(to: Invented.ask(service))
        for name in ["yeses", "sent"] {
            let text = String(decoding: try #require(try notebook.read(name)), as: UTF8.self)
            notebook.put(text.replacing(/:(\d+)([,}])/) { ":9223372036854775807\($0.2)" }, name)
        }
        _ = await helper.reply(to: Invented.ask(service))
        #expect(await sent(helper).allSatisfy { $0.words <= Count.most })
    }

    @Test func anEndlessListOfModelsEnds() async {
        let many = (0..<5_000).map { #"{"id":"lamp-\#($0)"}"# }.joined(separator: ","), long = String(repeating: "x", count: 5_000)
        let network = InventedNetwork(.init(body: #"{"data":[{"id":"\#(long)"},{"id":"named","display_name":"\#(long)"},\#(many)]}"#))
        guard case .models(let cards) = await helper(network).reply(to: .models(Invented.anthropic, Invented.key(Invented.anthropic))) else { return #expect(Bool(false)) }
        #expect(cards.count == Helper.mostModels)
        #expect(cards.allSatisfy { $0.id.count <= 200 && $0.name.count <= 200 })
    }

    @Test func anEndlessAnswerIsOfNoUse() async {
        let helper = await helper(InventedNetwork(.init(body: Invented.completion(String(repeating: "Wenna ", count: 100_000)))), yesTo: service)
        #expect(await helper.reply(to: Invented.ask(service)) == .problem(.unreadable))
    }

    // MARK: Lists that can't be read

    @Test func aBrokenListIsNotAnEmptyOne() async {
        let notebook = InventedNotebook(), helper = await helper(InventedNetwork(.init(body: Invented.completion("Yes"))), notebook, yesTo: service)
        _ = await helper.reply(to: Invented.ask(service))
        notebook.put("[{\"half\":", "sent")
        // It is said now and later, also after new lines came.
        #expect(await helper.reply(to: .sent(book: nil)) == .sent([], isWhole: false))
        _ = await helper.reply(to: Invented.ask(service))
        guard case .sent(let lines, let isWhole) = await helper.reply(to: .sent(book: nil)) else { return #expect(Bool(false)) }
        #expect(lines.count == 1 && !isWhole)
        #expect(notebook.names.contains("sent aside"), "The old one is kept")
        notebook.put("[{\"half\":", "yeses")
        #expect(await helper.reply(to: .yeses(book: nil)) == .yeses([], isWhole: false))
    }

    @Test func aFileWithYesesStaysOutOfBackups() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString), notebook = FileNotebook(in: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        for name in ["yeses", "sent"] { for _ in 0..<2 { try notebook.write(Data("[]".utf8), name) } }
        func isLeftOut(_ name: String) throws -> Bool? { try URL(filePath: folder.path + "/\(name).json").resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup }
        #expect(try isLeftOut("yeses") == true)
        #expect(try isLeftOut("sent") == false)
        #expect(try !notebook.hasSetAside("sent"))
        try notebook.setAside("sent")
        #expect(try notebook.hasSetAside("sent"))
    }

    @Test func aServiceLosesAllItsYeses() async {
        let helper = await helper(InventedNetwork(.init()), yesTo: service)
        _ = await helper.reply(to: .sayYes(book: "book-2", service, words: 1))
        _ = await helper.reply(to: .sayYes(book: "book-2", Invented.openAI, words: 1))
        #expect(await helper.reply(to: .takeBack(book: nil, service.address)) == .done)
        guard case .yeses(let left, _) = await helper.reply(to: .yeses(book: nil)) else { return #expect(Bool(false)) }
        #expect(left.map(\.address) == [Invented.openAI.address])
    }

    // MARK: Whose key it is

    @Test func aKeySaysWhoseItIs() {
        #expect(Service.owner(ofKey: " sk-ant-invented") == Invented.anthropic)
        #expect(Service.owner(ofKey: "sk-proj-invented") == Invented.openAI)
        for text in ["sk-invented", "invented", ""] { #expect(Service.owner(ofKey: text) == nil) }
    }
}

/// To hand one on.
private final class Flag: Sendable {
    private let value: Mutex<Bool>
    init(_ value: Bool) { self.value = Mutex(value) }
    func set(_ new: Bool) { value.withLock { $0 = new } }
    func get() -> Bool { value.withLock { $0 } }
}
