import AppKit
import Foundation
import LanguageModels
import OffScreen
import OnlineClient
import OnlineHelper
import OnlineModels
import ProjectModel
import StoryReading
import SwiftUI
import Synchronization
import Testing
@testable import ModelPages

/// The real helper, with an invented network and a notebook in memory. Nothing here reaches a network, a file or the keychain.
final class PretendHelper: OnlineHelping, Transport, Notebook {
    struct State {
        var pages: [String: Data] = [:]
        var answer: @Sendable (URLRequest) throws -> (Int, String) = { _ in (200, "{}") }
        var requests: [URLRequest] = []
        var asked: [OnlineRequest] = []
        var isFull = false, isHeld = false
    }

    private let state = Mutex(State())
    private let now: Date
    init(now: Date = Date(timeIntervalSince1970: 1_798_700_000)) { self.now = now }

    var requests: [URLRequest] { state.withLock { $0.requests } }
    /// What the app told it, in short.
    var told: [String] { state.withLock { $0.asked }.map { "\($0)".prefix { $0 != "(" } }.map(String.init) }
    var isFull: Bool { get { state.withLock { $0.isFull } } set { state.withLock { $0.isFull = newValue } } }
    var isHeld: Bool { get { state.withLock { $0.isHeld } } set { state.withLock { $0.isHeld = newValue } } }
    func answer(_ body: @escaping @Sendable (URLRequest) throws -> (Int, String)) { state.withLock { $0.answer = body } }

    /// The list of models, and then this for every question.
    func answer(models: [String], _ answer: String = Invented.good) {
        let list = models.map { #"{"id":"\#($0)","display_name":"\#($0)","max_input_tokens":200000,"max_tokens":64000}"# }.joined(separator: ",")
        let message = #"{"content":[{"type":"text","text":"\#(answer)"}],"stop_reason":"end_turn","usage":{"input_tokens":1200,"output_tokens":300}}"#
        self.answer { request in (200, request.httpMethod == "GET" ? #"{"data":[\#(list)],"has_more":false}"# : message) }
    }
    func refuse(_ status: Int, _ type: String = "") { answer { _ in (status, #"{"type":"error","error":{"type":"\#(type)","message":"x"}}"#) } }

    func send(_ request: OnlineRequest) async throws(CancellationError) -> OnlineReply {
        state.withLock { $0.asked.append(request) }
        return await Helper(self, self, now: { [now] in now }).reply(to: request)
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        state.withLock { $0.requests.append(request) }
        while isHeld { try await Task.sleep(for: .milliseconds(5)) }
        let (status, body) = try state.withLock { $0.answer }(request)
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }

    func read(_ name: String) throws -> Data? { state.withLock { $0.pages[name] } }
    func write(_ data: Data, _ name: String) throws {
        if isFull { throw CocoaError(.fileWriteOutOfSpace) }
        state.withLock { $0.pages[name] = data }
    }
    func setAside(_ name: String) throws { state.withLock { $0.pages[name + " aside"] = $0.pages.removeValue(forKey: name) } }
    func hasSetAside(_ name: String) throws -> Bool { state.withLock { $0.pages[name + " aside"] != nil } }
    /// The file is damaged, or gone.
    func put(_ text: String?, _ name: String) { state.withLock { $0.pages[name] = text.map { Data($0.utf8) } } }
    var yeses: [Yes] { get async { if case .yeses(let all, _) = await Helper(self, self).reply(to: .yeses(book: nil)) { all } else { [] } } }
    var sent: [Sent] { get async { if case .sent(let all, _) = await Helper(self, self).reply(to: .sent(book: nil)) { all } else { [] } } }
}

actor PretendKeys: KeyStore {
    private(set) var all: [ServiceAddress: ServiceKey] = [:]
    var problem: KeyProblem?
    /// Called while a key is being kept, before that is done.
    var whileKeeping: (@Sendable () async -> Void)?
    func fail(_ problem: KeyProblem?) { self.problem = problem }
    func whileKeeping(_ body: (@Sendable () async -> Void)?) { whileKeeping = body }
    func key(for address: ServiceAddress) throws(KeyProblem) -> ServiceKey? {
        if problem == .ofAnotherBuild { throw .ofAnotherBuild }
        return all[address]
    }
    func keep(_ key: ServiceKey) async throws(KeyProblem) {
        let body = whileKeeping
        whileKeeping = nil
        await body?()
        if let problem { throw problem } else { all[key.address] = key }
    }
    func forget(_ address: ServiceAddress) throws(KeyProblem) { if let problem { throw problem } else { all[address] = nil } }
}

enum Invented {
    static let anthropic = Service.known[0], openAI = Service.known[1], google = Service.known[2]
    static let copy = Service("Tarrow Models", at: ServiceAddress("https://models.example/v1")!)
    static let secret = "invented-key-0123456789"
    /// Three ties of the page we made up.
    static let good = #"Corin | brother | Wenna Tarrow | Her brother Corin\nIsolde Pask | wife | Corin | She had married Corin\nWenna Tarrow | works for | Captain Drewe | He paid Wenna"#
    static let sonnet = AddedModel(OnlineCard(id: "claude-sonnet", name: "Claude Sonnet 5.6", holds: 200_000), at: anthropic)
    static let small = AddedModel(OnlineCard(id: "gpt-small", name: "GPT small"), at: openAI, isGoodForChapters: false)
    static let book = Book(id: "book-1", title: "The Salt Ferry")
    static let waiting = ReadingAmounts([.ties: ReadingAmount(chapters: 41, words: 96_412, questions: 44, tokens: 210_424)], chapters: 41)

    /// Stands in for Apple's model. It is never asked.
    static var apple: SharedModel {
        struct Nobody: LanguageModel {
            let card = ModelCard(name: "nobody", version: "1")
            func problem(in language: LanguageTag?) -> ModelProblem? { nil }
            func answer(_ question: ModelQuestion) async throws -> String { throw ModelProblem.notAsked }
        }
        return SharedModel(Nobody())
    }
}

/// Models with everything invented, and settings of their own.
@MainActor final class Bench {
    let helper = PretendHelper(), keys = PretendKeys(), defaults: UserDefaults, models: Models
    private let suite = "ModelPagesTests-\(UUID().uuidString)"

    /// - Parameter apple: another one in its place.
    init(_ added: AddedModel..., hasApple: Bool = true, apple: SharedModel = Invented.apple, offersWording: Bool = false) {
        defaults = UserDefaults(suiteName: suite)!
        models = Models(helper: helper, keys: keys, apple: hasApple ? apple : nil, defaults: defaults, offersWording: offersWording)
        models.change { choices in for model in added { choices.add(model) } }
    }

    deinit { UserDefaults.standard.removePersistentDomain(forName: suite) }

    /// The app is started again.
    func again() -> Models { Models(helper: helper, keys: keys, apple: Invented.apple, defaults: defaults) }
}

@MainActor func wait(_ isTrue: () async -> Bool) async throws {
    for _ in 0..<2_000 {
        if await isTrue() { return }
        try await Task.sleep(for: .milliseconds(5))
    }
    Issue.record("It took too long")
}
