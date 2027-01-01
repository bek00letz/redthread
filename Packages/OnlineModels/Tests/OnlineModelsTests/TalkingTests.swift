import Foundation
import OnlineHelper
import OnlineModels
import Testing

/// What goes to a service, and every row of "When something is wrong" in docs/MODELS.md. The answers have the shape of the
/// services' own pages, read on 31 December 2026, with invented words.
struct TalkingTests {
    static func anthropic(_ type: String, _ message: String, code: String? = nil) -> String {
        let details = code.map { ",\"details\":{\"error_code\":\"\($0)\"}" } ?? ""
        return "{\"type\":\"error\",\"error\":{\"type\":\"\(type)\",\"message\":\"\(message)\"\(details)},\"request_id\":\"req_1\"}"
    }
    static func openAI(_ type: String, code: String?, _ message: String = "No.") -> String {
        "{\"error\":{\"message\":\"\(message)\",\"type\":\"\(type)\",\"param\":null,\"code\":\(code.map { "\"\($0)\"" } ?? "null")}}"
    }

    private func reply(_ service: Service, _ answer: InventedNetwork.Answer) async -> OnlineReply {
        await helper(InventedNetwork(answer), yesTo: service).reply(to: Invented.ask(service))
    }

    @Test(arguments: [
        (401, anthropic("authentication_error", "invalid credentials"), OnlineProblem.wrongKey),
        (402, anthropic("billing_error", "Check your payment details."), .noCredit),
        (400, anthropic("invalid_request_error", "You have reached your specified API usage limits. You will regain access on 2027-01-01."), .ownLimit),
        (400, anthropic("invalid_request_error", "You have reached your specified workspace API usage limits."), .ownLimit),
        (429, anthropic("rate_limit_error", "You have reached your API usage limits: ...", code: "enforced_spend_limit_reached"), .serviceLimit),
        (429, anthropic("rate_limit_error", "Too many tokens a minute."), .busy(wait: nil)),
        (429, anthropic("rate_limit_error", "Growing too fast.", code: "ramp_limit_exceeded"), .busy(wait: nil)),
        (529, anthropic("overloaded_error", "Overloaded"), .busy(wait: nil)),
        (504, anthropic("timeout_error", "Took too long."), .tooSlow),
        (500, anthropic("api_error", "Internal server error"), .failed),
        (404, anthropic("not_found_error", "model: lamp-1"), .modelGone),
        (403, anthropic("permission_error", "Not this one."), .notAllowed),
        (400, anthropic("invalid_request_error", "This API key is not scoped to a workspace."), .notAllowed),
        (400, anthropic("invalid_request_error", "On hold.", code: "organization_on_hold"), .notAllowed),
        (400, anthropic("invalid_request_error", "prompt is too long: 1000001 tokens"), .tooLong),
        (413, anthropic("request_too_large", "Too large."), .tooLong),
        (400, anthropic("invalid_request_error", "Something new."), .failed),
        (418, anthropic("something_new", "Something new."), .failed),
    ]) func anthropicSaysNo(_ status: Int, _ body: String, _ problem: OnlineProblem) async {
        #expect(await reply(Invented.anthropic, .init(status: status, body: body)) == .problem(problem))
    }

    /// OpenAI's list has no order, and models for sound and pictures stand in it without a word about it.
    @Test func theNewestModelsComeFirstAndOnlyThoseThatWrite() async {
        let list = [("lamp-1", 10), ("lamp-image-2", 40), ("lamp-3", 30), ("text-embedding-lamp", 50), ("lamp-2", 20)]
        let body = "{\"data\":[" + list.map { "{\"id\":\"\($0)\",\"created\":\($1)}" }.joined(separator: ",") + "]}"
        let reply = await helper(InventedNetwork(.init(body: body)), yesTo: nil).reply(to: .models(Invented.openAI, Invented.key(Invented.openAI)))
        guard case .models(let models) = reply else { Issue.record("\(reply)"); return }
        #expect(models.map(\.id) == ["lamp-3", "lamp-2", "lamp-1"])
    }

    @Test(arguments: [
        (401, openAI("invalid_request_error", code: "invalid_api_key"), OnlineProblem.wrongKey),
        // "Too fast" and "no credit" have the same number.
        (429, openAI("rate_limit_error", code: "rate_limit_exceeded"), .busy(wait: nil)),
        (429, openAI("rate_limit_error", code: "slow_down"), .busy(wait: nil)),
        (429, openAI("insufficient_quota", code: "credit_balance_exhausted"), .noCredit),
        (429, openAI("insufficient_quota", code: nil), .noCredit),
        (429, openAI("billing", code: "organization_spend_limit_exceeded"), .ownLimit),
        (429, openAI("billing", code: "project_spend_limit_exceeded"), .ownLimit),
        (429, openAI("billing", code: "api_key_spend_limit_exceeded"), .ownLimit),
        (429, openAI("billing", code: "organization_usage_limit_exceeded"), .serviceLimit),
        (503, openAI("server_error", code: "server_is_overloaded"), .busy(wait: nil)),
        (500, openAI("server_error", code: nil), .failed),
        (404, openAI("invalid_request_error", code: "model_not_found"), .modelGone),
        (403, openAI("request_forbidden", code: "unsupported_country_region_territory"), .notAllowed),
        (403, openAI("invalid_request_error", code: "misalignment_policy_violation"), .refused),
        (400, openAI("invalid_request_error", code: "invalid_prompt"), .refused),
        (400, openAI("invalid_request_error", code: "context_length_exceeded"), .tooLong),
        (400, openAI("invalid_request_error", code: "unsupported_parameter"), .failed),
        // Copies: a number for a code, no error at all, a page for people.
        (402, "{\"error\":{\"message\":\"Pay\",\"code\":402}}", .noCredit),
        (429, "{\"detail\":\"slow down\"}", .busy(wait: nil)),
        (502, "<html>Bad gateway</html>", .failed),
    ]) func openAISaysNo(_ status: Int, _ body: String, _ problem: OnlineProblem) async {
        #expect(await reply(Invented.openAI, .init(status: status, body: body)) == .problem(problem))
        #expect(await reply(Invented.copy, .init(status: status, body: body)) == .problem(problem))
    }

    @Test(arguments: [
        (["Retry-After": "90"], 90.0), (["retry-after-ms": "1500", "Retry-After": "2"], 1.5), (["Retry-After": "Fri, 15 Jan 2027 08:02:00 GMT"], 120),
        (["Retry-After": "Fri, 15 Jan 2027 07:00:00 GMT"], 0), (["Retry-After": "soon"], nil), ([:], nil),
    ] as [([String: String], Double?)]) func howLongToWait(_ headers: [String: String], _ wait: Double?) async {
        for service in [Invented.anthropic, Invented.openAI] {
            #expect(await reply(service, .init(status: 429, headers: headers)) == .problem(.busy(wait: wait)))
        }
    }

    @Test(arguments: [
        (URLError.Code.notConnectedToInternet, OnlineProblem.offline), (.timedOut, .tooSlow), (.cannotFindHost, .nobodyThere), (.networkConnectionLost, .failed),
        (.serverCertificateUntrusted, .nobodyThere),
    ]) func nothingComesBack(_ error: URLError.Code, _ problem: OnlineProblem) async {
        #expect(await reply(Invented.anthropic, .init(error: error)) == .problem(problem))
    }

    @Test(arguments: [
        (Invented.message("Wenna | sist", stop: "max_tokens"), OnlineProblem.cutOff),
        (Invented.message("Wenna | sist", stop: "model_context_window_exceeded"), .cutOff),
        (Invented.message("", stop: "refusal"), .refused),
        (Invented.message("Wenna", stop: "something_new"), .unreadable),
        (Invented.message(""), .unreadable),
        ("{\"content\":[],\"stop_reason\":\"end_turn\"}", .unreadable),
        ("{\"content\":\"Wenna\"", .unreadable), ("<html>Hello</html>", .unreadable), ("", .unreadable), ("{}", .unreadable),
    ]) func anAnswerOfNoUseFromAnthropic(_ body: String, _ problem: OnlineProblem) async {
        #expect(await reply(Invented.anthropic, .init(body: body)) == .problem(problem))
    }

    @Test(arguments: [
        (Invented.completion("Wenna | sist", finish: "length"), OnlineProblem.cutOff),
        (Invented.completion("Wenna", finish: "content_filter"), .refused),
        ("{\"choices\":[{\"message\":{\"content\":null,\"refusal\":\"No.\"},\"finish_reason\":\"stop\"}]}", .refused),
        ("{\"choices\":[{\"message\":{\"content\":null},\"finish_reason\":\"stop\"}]}", .unreadable),
        (Invented.completion("Wenna", finish: "something_new"), .unreadable),
        ("{\"choices\":[]}", .unreadable), ("{\"choices\":", .unreadable), ("OK", .unreadable),
    ]) func anAnswerOfNoUseFromOpenAI(_ body: String, _ problem: OnlineProblem) async {
        #expect(await reply(Invented.openAI, .init(body: body)) == .problem(problem))
        #expect(await reply(Invented.copy, .init(body: body)) == .problem(problem))
    }

    @Test func whatIsSentToEach() async throws {
        func sent(_ service: Service, _ answer: String) async throws -> (URLRequest, NSDictionary) {
            let network = InventedNetwork(.init(body: answer))
            #expect(await helper(network, yesTo: service).reply(to: Invented.ask(service)) == .answer("Wenna", Used(read: 25, written: 7)))
            let request = try #require(network.sent.first)
            return (request, try #require(try JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? NSDictionary))
        }
        let (first, one) = try await sent(Invented.anthropic, Invented.message("Wenna"))
        #expect(first.url?.absoluteString == "https://api.anthropic.com/v1/messages")
        #expect(first.httpMethod == "POST")
        #expect(first.allHTTPHeaderFields == [
            "Authorization": "Bearer \(Invented.secret)", "anthropic-version": "2026-10-21", "Content-Type": "application/json", "Accept": "application/json", "User-Agent": "Mac",
        ])
        #expect(one == ["model": "lamp-1", "max_tokens": 16_300, "system": "Who is there?", "messages": [["role": "user", "content": Invented.page]]] as NSDictionary)

        let (second, two) = try await sent(Invented.openAI, Invented.completion("Wenna"))
        #expect(second.url?.absoluteString == "https://api.openai.com/v1/chat/completions")
        #expect(two == [
            "model": "lamp-1", "max_completion_tokens": 16_300, "store": false,
            "messages": [["role": "developer", "content": "Who is there?"], ["role": "user", "content": Invented.page]],
        ] as NSDictionary)

        // A copy gets only what the first version knew.
        let (third, three) = try await sent(Invented.copy, Invented.completion("Wenna"))
        #expect(third.url?.absoluteString == "https://models.example/v1/chat/completions")
        #expect(three == ["model": "lamp-1", "max_tokens": 4_300, "messages": [["role": "system", "content": "Who is there?"], ["role": "user", "content": Invented.page]]] as NSDictionary)
    }

    @Test func noMoreThanTheModelCanWrite() async {
        let network = InventedNetwork(.init(body: Invented.message("Wenna")))
        let small = OnlineCard(id: "lamp-0", mostTokens: 8_192)
        _ = await helper(network, yesTo: Invented.anthropic).reply(to: .ask(Invented.question, Invented.anthropic, Invented.key(Invented.anthropic), model: small, for: Invented.errand))
        #expect(network.bodies[0].contains("\"max_tokens\":8192"))
    }

    @Test func theListOfModels() async {
        let first = """
            {"data":[{"id":"lamp-1","type":"model","display_name":"Lamp 1","lifecycle":"active","max_input_tokens":200000,"max_tokens":64000,"retires_at":null},
            {"id":"lamp-0","display_name":"Lamp 0","lifecycle":"retired"}],"has_more":true,"last_id":"lamp 0&x"}
            """
        let second = #"{"data":[{"id":"wick","display_name":"Wick","lifecycle":"deprecated","retires_at":"2027-03-01T00:00:00Z","max_input_tokens":null}],"has_more":false}"#
        let network = InventedNetwork(.init(body: first), .init(body: second))
        #expect(await helper(network).reply(to: .models(Invented.anthropic, Invented.key(Invented.anthropic))) == .models([
            Invented.model, OnlineCard(id: "wick", name: "Wick", ends: "2027-03-01T00:00:00Z"),
        ]))
        #expect(network.sent.map { $0.url?.absoluteString } == ["https://api.anthropic.com/v1/models?limit=1000", "https://api.anthropic.com/v1/models?limit=1000&after_id=lamp%200%26x"])

        let plain = InventedNetwork(.init(body: #"{"object":"list","data":[{"id":"lamp-1","object":"model","created":1,"owned_by":"tarrow"}]}"#))
        #expect(await helper(plain).reply(to: .models(Invented.openAI, Invented.key(Invented.openAI))) == .models([OnlineCard(id: "lamp-1")]))
        // There is no such place, so the address is wrong and not a model.
        let wrong = InventedNetwork(.init(status: 404))
        #expect(await helper(wrong).reply(to: .models(Invented.copy, Invented.key(Invented.copy))) == .problem(.nobodyThere))
    }

    @Test func aListWithoutAnEndIsLeft() async {
        let network = InventedNetwork(.init(body: #"{"data":[],"has_more":true,"last_id":"a"}"#))
        #expect(await helper(network).reply(to: .models(Invented.openAI, Invented.key(Invented.openAI))) == .models([]))
        #expect(network.sent.count == 2)
    }
}
