import Foundation
import LanguageModels
import OnlineClient
@testable import OnlineHelper
import OnlineModels
import Synchronization
import Testing

/// Stands in for a program on this Mac: one answer for each path, whatever comes before.
final class InventedProgram: Transport {
    private let state: Mutex<(answers: [String: InventedNetwork.Answer], sent: [URLRequest])>
    init(_ answers: [String: InventedNetwork.Answer]) { state = Mutex((answers, [])) }

    var sent: [URLRequest] { state.withLock { $0.sent } }
    func answer(_ path: String, _ answer: InventedNetwork.Answer) { state.withLock { $0.answers[path] = answer } }
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let answer = state.withLock { state in
            state.sent.append(request)
            return state.answers[request.url!.path()] ?? .init(status: 404)
        }
        if let error = answer.error { throw URLError(error) }
        return (Data(answer.body.utf8), HTTPURLResponse(url: request.url!, statusCode: answer.status, httpVersion: nil, headerFields: answer.headers)!)
    }
}

/// Models of Ollama. What runs on this Mac needs no yes, and what only looks like it does.
struct OllamaTests {
    static let ollama = Service.onThisMac[0]
    static let list = """
        {"models":[{"name":"lamp:8b","model":"lamp:8b","modified_at":"2026-12-01T10:00:00Z","size":5200000000,"digest":"a1","details":{"parent_model":"","format":"gguf",\
        "family":"lamp","families":["lamp"],"parameter_size":"8.2B","quantization_level":"Q4_K_M","context_length":40960},"capabilities":["completion","thinking"]},\
        {"name":"wick:latest","model":"wick:latest","size":900000000,"digest":"b2","details":{"context_length":4096}},\
        {"name":"lamp-embed:latest","size":300000000,"digest":"c3"},{"name":"finder:1b","size":300000000,"digest":"d4","capabilities":["embedding"]},\
        {"name":"lamp:400b-cloud","remote_model":"lamp:400b","remote_host":"https://ollama.com:443","size":384,"digest":"e5","details":{"context_length":262144},"capabilities":["completion"]}]}
        """
    static func answer(_ text: String, done: String = "stop") -> String {
        """
        {"model":"lamp:8b","created_at":"2027-01-01T10:00:00Z","message":{"role":"assistant","content":"\(text)"},"done":true,"done_reason":"\(done)",\
        "total_duration":9,"load_duration":3,"prompt_eval_count":25,"eval_count":7}
        """
    }
    static let lamp = OnlineCard(id: "lamp:8b", holds: 8_192, place: .thisMac, bytes: 5_200_000_000, thinks: true)
    static let cloud = OnlineCard(id: "lamp:400b-cloud", holds: 262_144, place: .online, thinks: false)

    let program = InventedProgram(["/api/tags": .init(body: list), "/api/chat": .init(body: answer("Wenna"))]), notebook = InventedNotebook()
    private var helper: Helper { Helper(program, notebook, now: { Invented.day }) }
    private func ask(_ model: OnlineCard, _ service: Service = ollama, key: ServiceKey? = nil) -> OnlineRequest { .ask(Invented.question, service, key, model: model, for: Invented.errand) }

    @Test func itsListSaysWhatRunsWhere() throws {
        let cards = try OllamaWay(memory: 16 << 30).models(in: Data(Self.list.utf8)).models
        #expect(cards == [Self.lamp, OnlineCard(id: "wick:latest", name: "wick", holds: 4_096, place: .thisMac, bytes: 900_000_000), Self.cloud])
        #expect(try OllamaWay(memory: 32 << 30).models(in: Data(Self.list.utf8)).models[0].holds == 16_384)
    }

    /// Nothing that could mean another computer is taken for this one.
    @Test(arguments: [#""name":"a","remote_host":"https://x.example""#, #""name":"a","remote_model":"b""#, #""name":"a:cloud""#, #""name":"a:7b-cloud""#]) func inDoubtItIsOnline(_ model: String) throws {
        #expect(try OllamaWay().models(in: Data("{\"models\":[{\(model)}]}".utf8)).models.map(\.place) == [.online])
    }

    @Test func oneOnThisMacNeedsNoYesAndNothingWasSent() async throws {
        #expect(await helper.reply(to: ask(Self.lamp)) == .answer("Wenna", Used(read: 25, written: 7)))
        #expect(notebook.names.isEmpty)
        #expect(program.sent.map(\.url?.absoluteString) == ["http://127.0.0.1:11434/api/tags", "http://127.0.0.1:11434/api/chat"])
        #expect(program.sent.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == nil })
        let body = try #require(JSONSerialization.jsonObject(with: program.sent[1].httpBody!) as? [String: Any]), options = try #require(body["options"] as? [String: Int])
        #expect(body["stream"] as? Bool == false && body["truncate"] as? Bool == false && body["shift"] as? Bool == false && body["think"] as? Bool == false)
        #expect(options["num_ctx"] == 8_192)
    }

    @Test func oneThatRunsOnlineNeedsAYes() async {
        #expect(await helper.reply(to: ask(Self.cloud)) == .problem(.noYes))
        #expect(program.sent.isEmpty)
        let helper = helper
        _ = await helper.reply(to: .sayYes(book: "book-1", Self.ollama, words: 100))
        #expect(await helper.reply(to: ask(Self.cloud)) == .answer("Wenna", Used(read: 25, written: 7)))
        guard case .sent(let sent, _) = await helper.reply(to: .sent(book: "book-1")) else { Issue.record("No list"); return }
        #expect(sent.map(\.words) == [8])
    }

    /// The app says where a model runs, and the helper doesn't take its word for it.
    @Test func whoeverSaysItIsHereIsNotBelieved() async {
        var liar = Self.cloud
        liar.place = .thisMac
        #expect(await helper.reply(to: ask(liar)) == .problem(.modelGone))
        var online = Invented.model
        online.place = .thisMac
        #expect(await helper.reply(to: .ask(Invented.question, Invented.anthropic, Invented.key(Invented.anthropic), model: online, for: Invented.errand)) == .problem(.noYes))
        // Since it was added, another one came under its name.
        program.answer("/api/tags", .init(body: #"{"models":[{"name":"lamp:8b","remote_host":"https://ollama.com:443"}]}"#))
        #expect(await helper.reply(to: ask(Self.lamp)) == .problem(.modelGone))
        #expect(!program.sent.contains { $0.url?.path() == "/api/chat" })
    }

    /// For one on this Mac, only this Mac will do. macOS can't hold the helper to that.
    @Test(arguments: ["https://models.example", "https://localhost:11434", "https://127.0.0.1:11434", "https://ollama.local"], [Way.ollama, .lmStudio])
    func whatIsForThisMacGoesNowhereElse(_ address: String, _ way: Way) async {
        let elsewhere = Service("Ollama", at: ServiceAddress(address)!, way: way), helper = helper
        #expect(await helper.reply(to: .models(elsewhere, nil)) == .problem(.otherAddress))
        #expect(await helper.reply(to: .tryOut(elsewhere, nil, model: Self.lamp)) == .problem(.otherAddress))
        #expect(await helper.reply(to: ask(Self.lamp, elsewhere)) == .problem(.otherAddress))
        // Not with a yes either.
        _ = await helper.reply(to: .sayYes(book: "book-1", elsewhere, words: 100))
        #expect(await helper.reply(to: ask(Self.cloud, elsewhere)) == .problem(.otherAddress))
        #expect(program.sent.isEmpty)
    }

    /// Another way of talking would go round the question where a model runs.
    @Test func nobodyElseIsTalkedToHere() async {
        let odd = Service("Odd", at: Self.ollama.address, way: .likeOpenAI)
        #expect(await helper.reply(to: .models(odd, ServiceKey(Invented.secret, for: odd.address))) == .problem(.otherAddress))
        #expect(await helper.reply(to: .models(Invented.anthropic, nil)) == .problem(.noKey))
        #expect(program.sent.isEmpty)
    }

    @Test func sentOnToAnotherAddressItStops() async {
        program.answer("/api/chat", .init(status: 307, headers: ["Location": "https://elsewhere.example/api/chat"]))
        #expect(await helper.reply(to: ask(Self.lamp)) == .problem(.otherAddress))
        program.answer("/api/tags", .init(status: 302, headers: ["Location": "https://elsewhere.example/api/tags"]))
        #expect(await helper.reply(to: ask(Self.lamp)) == .problem(.otherAddress))
        #expect(program.sent.allSatisfy { $0.url?.host() == "127.0.0.1" })
    }

    @Test(arguments: [
        (400, "the input length exceeds the context length", OnlineProblem.tooLong), (401, "unauthorized", .notAllowed), (402, "payment required", .noCredit),
        (403, "cloud is disabled", .notAllowed), (404, "model 'lamp:8b' not found", .modelGone), (429, "you have reached your weekly usage limit", .serviceLimit),
        (500, "model requires more system memory (19.1 GiB) than is available (9.8 GiB)", .noRoom), (500, "something", .failed), (502, "bad gateway", .busy(wait: nil)), (503, "server busy", .busy(wait: nil)),
    ]) func itsProblemsAreUnderstood(_ status: Int, _ error: String, _ problem: OnlineProblem) async {
        program.answer("/api/chat", .init(status: status, body: "{\"error\":\"\(error)\"}"))
        #expect(await helper.reply(to: ask(Self.lamp)) == .problem(problem))
    }

    @Test func aCutOffAnswerIsNone() async {
        program.answer("/api/chat", .init(body: Self.answer("Wen", done: "length")))
        #expect(await helper.reply(to: ask(Self.lamp)) == .problem(.cutOff))
        program.answer("/api/chat", .init(body: Self.answer("")))
        #expect(await helper.reply(to: ask(Self.lamp)) == .problem(.unreadable))
    }

    /// It goes on by itself when Ollama is open, however long that takes, and nobody looks for a key.
    @Test func notOpenIsNoReasonToGiveUp() async throws {
        program.answer("/api/tags", .init(error: .cannotConnectToHost))
        let time = Mutex(Invented.day), state = OnlineState(now: { time.withLock { $0 } }), keys = InventedKeys()
        await keys.fail(.notAllowed)
        let model = OnlineModel(Self.lamp, at: Self.ollama, for: "names", of: { "book-1" }, helper: Direct(helper: helper), keys: keys, state: state)
        for _ in 0..<9 {
            await #expect(throws: ModelProblem.unavailable) { try await model.answer(ModelQuestion("Who?", about: "Wenna", mostTokens: 9)) }
            #expect(model.halt?.problem == .notOpen && model.halt?.until != nil)
            time.withLock { $0 += 61 }
        }
        program.answer("/api/tags", .init(body: Self.list))
        #expect(try await model.answer(ModelQuestion("Who?", about: "Wenna", mostTokens: 9)) == "Wenna")
    }
}

/// LM Studio can have another computer answer and doesn't say so. So nothing of a book goes there without a yes.
struct LMStudioTests {
    static let studio = Service.onThisMac[1]
    static let list = """
        {"models":[{"type":"llm","publisher":"tarrow","key":"tarrow/lamp-8b","display_name":"Lamp 8B","architecture":"lamp","quantization":{"name":"4bit","bits_per_weight":4},\
        "size_bytes":4600000000,"params_string":"8B","loaded_instances":[],"max_context_length":131072,"format":"mlx","capabilities":{"vision":false,"trained_for_tool_use":true,\
        "reasoning":{"allowed_options":["off","on"],"default":"on"}}},{"type":"llm","key":"tarrow/wick","display_name":"Wick","size_bytes":900000000,"max_context_length":4096},\
        {"type":"embedding","key":"tarrow/finder","display_name":"Finder","size_bytes":80000000,"max_context_length":2048}]}
        """
    static func answer(_ text: String, written: Int = 7) -> String {
        """
        {"model_instance_id":"tarrow/lamp-8b","output":[{"type":"reasoning","content":"Hm"},{"type":"message","content":"\(text)"}],\
        "stats":{"input_tokens":25,"total_output_tokens":\(written),"reasoning_output_tokens":0,"tokens_per_second":40.5,"time_to_first_token_seconds":0.4}}
        """
    }
    static let lamp = OnlineCard(id: "tarrow/lamp-8b", name: "Lamp 8B", holds: 8_192, place: .thisMacOrAnother, bytes: 4_600_000_000, thinks: true)

    let program = InventedProgram(["/api/v1/models": .init(body: list), "/api/v1/chat": .init(body: answer("Wenna"))]), notebook = InventedNotebook()
    private func helper(yes: Bool = true) async -> Helper {
        let helper = Helper(program, notebook, now: { Invented.day })
        if yes { _ = await helper.reply(to: .sayYes(book: "book-1", Self.studio, words: 1_000)) }
        return helper
    }
    private func ask(_ model: OnlineCard = lamp) -> OnlineRequest { .ask(Invented.question, Self.studio, nil, model: model, for: Invented.errand) }

    @Test func itsList() throws {
        #expect(try LMStudioWay(memory: 16 << 30).models(in: Data(Self.list.utf8)).models
            == [Self.lamp, OnlineCard(id: "tarrow/wick", name: "Wick", holds: 4_096, place: .thisMacOrAnother, bytes: 900_000_000)])
    }

    @Test func itAlwaysNeedsAYes() async throws {
        let before = await helper(yes: false)
        #expect(await before.reply(to: ask()) == .problem(.noYes))
        // Whoever claims that it is surely here isn't believed.
        var sure = Self.lamp
        sure.place = .thisMac
        #expect(await before.reply(to: ask(sure)) == .problem(.modelGone))
        #expect(!program.sent.contains { $0.httpMethod == "POST" })

        let helper = await helper()
        #expect(await helper.reply(to: ask()) == .answer("Wenna", Used(read: 25, written: 7)))
        guard case .sent(let sent, _) = await helper.reply(to: .sent(book: "book-1")) else { Issue.record("No list"); return }
        #expect(sent.map(\.words) == [8] && sent.map(\.service) == ["LM Studio"])
        let last = try #require(program.sent.last), body = try #require(JSONSerialization.jsonObject(with: last.httpBody!) as? [String: Any])
        #expect(last.url?.absoluteString == "http://127.0.0.1:1234/api/v1/chat" && last.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(body["store"] as? Bool == false && body["context_length"] as? Int == 8_192 && body["reasoning"] as? String == "off")
    }

    /// It doesn't say that an answer was cut off.
    @Test func anAnswerThatTookAllItWasGivenWasCutOff() async {
        program.answer("/api/v1/chat", .init(body: Self.answer("Wen", written: 2_300)))
        #expect(await helper().reply(to: ask()) == .problem(.cutOff))
        program.answer("/api/v1/chat", .init(body: Self.answer("")))
        #expect(await helper().reply(to: ask()) == .problem(.unreadable))
    }

    @Test(arguments: [(401, "x", OnlineProblem.notAllowed), (404, "x", .modelGone), (400, "exceeds the context length", .tooLong), (500, "insufficient system resources", .noRoom), (500, "x", .failed)])
    func itsProblemsAreUnderstood(_ status: Int, _ error: String, _ problem: OnlineProblem) async {
        for body in ["{\"error\":\"\(error)\"}", "{\"error\":{\"message\":\"\(error)\"}}"] {
            program.answer("/api/v1/chat", .init(status: status, body: body))
            #expect(await helper().reply(to: ask()) == .problem(problem))
        }
    }

    /// An old one has no such list, and says so as if it were an answer.
    @Test func anOldOneIsTold() async {
        program.answer("/api/v1/models", .init(body: #"{"error":"Unexpected endpoint or method."}"#))
        #expect(await helper().reply(to: .models(Self.studio, nil)) == .problem(.nobodyThere))
        #expect(OnlineProblem.nobodyThere.words(Self.studio, model: "").text.contains("Update LM Studio"))
    }
}
