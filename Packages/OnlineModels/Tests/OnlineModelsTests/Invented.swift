import Foundation
import OnlineClient
import OnlineHelper
import OnlineModels
import Synchronization

/// Stands in for the network. It answers with what a test wrote down, and remembers what was sent.
final class InventedNetwork: Transport {
    struct Answer: Sendable {
        var status = 200
        var headers: [String: String] = [:]
        var body = ""
        var error: URLError.Code?
    }

    private let state: Mutex<(answers: [Answer], sent: [URLRequest])>

    init(_ answers: Answer...) { state = Mutex((answers, [])) }

    var sent: [URLRequest] { state.withLock { $0.sent } }
    var bodies: [String] { sent.map { String(decoding: $0.httpBody ?? Data(), as: UTF8.self) } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let answer = state.withLock { state in
            state.sent.append(request)
            // The last one stays.
            return state.answers.count > 1 ? state.answers.removeFirst() : state.answers[0]
        }
        if let error = answer.error { throw URLError(error, userInfo: [NSURLErrorFailingURLStringErrorKey: request.url!.absoluteString]) }
        return (Data(answer.body.utf8), HTTPURLResponse(url: request.url!, statusCode: answer.status, httpVersion: nil, headerFields: answer.headers)!)
    }
}

/// Paper that can run out.
final class InventedNotebook: Notebook {
    private let state = Mutex((pages: [String: Data](), isFull: false))

    var isFull: Bool {
        get { state.withLock { $0.isFull } }
        set { state.withLock { $0.isFull = newValue } }
    }
    var text: String { state.withLock { $0.pages.values.map { String(decoding: $0, as: UTF8.self) }.joined(separator: "\n") } }
    var names: [String] { state.withLock { $0.pages.keys.sorted() } }

    func put(_ text: String, _ name: String) { state.withLock { $0.pages[name] = Data(text.utf8) } }
    func read(_ name: String) throws -> Data? { state.withLock { $0.pages[name] } }
    func write(_ data: Data, _ name: String) throws {
        try state.withLock { state in
            if state.isFull { throw CocoaError(.fileWriteOutOfSpace) }
            state.pages[name] = data
        }
    }
    func hasSetAside(_ name: String) throws -> Bool { state.withLock { $0.pages[name + " aside"] != nil } }
    func setAside(_ name: String) throws { state.withLock { $0.pages[name + " aside"] = $0.pages.removeValue(forKey: name) } }
}

/// Stands in for the keychain.
actor InventedKeys: KeyStore {
    var keys: [ServiceAddress: ServiceKey] = [:]
    var problem: KeyProblem?

    init(_ keys: ServiceKey...) { for key in keys { self.keys[key.address] = key } }

    func fail(_ problem: KeyProblem?) { self.problem = problem }
    func key(for address: ServiceAddress) throws(KeyProblem) -> ServiceKey? {
        if let problem { throw problem }
        return keys[address]
    }
    func keep(_ key: ServiceKey) { keys[key.address] = key }
    func forget(_ address: ServiceAddress) { keys[address] = nil }
}

/// The helper without a process of its own.
struct Direct: OnlineHelping {
    let helper: Helper
    func send(_ request: OnlineRequest) async throws(CancellationError) -> OnlineReply { await helper.reply(to: request) }
}

enum Invented {
    static let anthropic = Service.known[0], openAI = Service.known[1], google = Service.known[2]
    static let copy = Service("Tarrow Models", at: ServiceAddress("https://models.example/v1")!)
    /// Made up, and long enough to be found again wherever it shouldn't be.
    static let secret = "invented-key-0123456789"
    static func key(_ service: Service) -> ServiceKey { ServiceKey(secret, for: service.address)! }
    static let model = OnlineCard(id: "lamp-1", name: "Lamp 1", holds: 200_000, mostTokens: 64_000)
    static let page = "Wenna climbed the stairs, and Corin stayed below."
    static let question = OnlineQuestion("Who is there?", about: page, mostTokens: 300)
    static let errand = Errand(book: "book-1", job: "ties", chapters: ["chapter-1"])
    static let day = Date(timeIntervalSince1970: 1_800_000_000)

    static func ask(_ service: Service, for errand: Errand = errand) -> OnlineRequest { .ask(question, service, key(service), model: model, for: errand) }

    /// In the shape of the page on the messages of Anthropic.
    static func message(_ text: String, stop: String = "end_turn") -> String {
        """
        {"id":"msg_1","type":"message","role":"assistant","model":"lamp-1","content":[{"type":"thinking","thinking":"","signature":"x"},\
        {"type":"text","text":"\(text)","citations":null}],"stop_reason":"\(stop)","stop_details":null,"stop_sequence":null,\
        "usage":{"input_tokens":20,"cache_creation_input_tokens":0,"cache_read_input_tokens":5,"output_tokens":7}}
        """
    }

    /// In the shape of the page on chat completions of OpenAI.
    static func completion(_ text: String, finish: String = "stop") -> String {
        """
        {"id":"chatcmpl-1","object":"chat.completion","created":1800000000,"model":"lamp-1","choices":[{"index":0,"message":{"role":"assistant",\
        "content":"\(text)","refusal":null},"logprobs":null,"finish_reason":"\(finish)"}],"usage":{"prompt_tokens":25,"completion_tokens":7,"total_tokens":32}}
        """
    }
}

/// A helper with an invented network, and a yes for the first book.
func helper(_ network: InventedNetwork, _ notebook: InventedNotebook = InventedNotebook(), yesTo service: Service? = nil) async -> Helper {
    let helper = Helper(network, notebook, now: { Invented.day })
    if let service { _ = await helper.reply(to: .sayYes(book: Invented.errand.book, service, words: 1_000)) }
    return helper
}
