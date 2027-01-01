import Foundation
import OnlineModels

/// https://platform.claude.com/docs/en/api/messages/create, read on 31 December 2026.
struct AnthropicWay: Talking {
    private static let headers = ["anthropic-version": "2026-10-21"]
    /// Today's models think before they answer, and that counts as part of the answer.
    private static let thinking = 16_000

    private struct Listing: Decodable {
        struct Model: Decodable {
            var id: String
            var display_name: String?
            var lifecycle: String?
            var retires_at: String?
            var max_input_tokens: Number?
            var max_tokens: Number?
        }
        var data: [Model]
        var has_more: Bool?
        var last_id: String?
    }

    private struct Asking: Encodable {
        struct Message: Encodable { var role = "user", content: String }
        var model: String
        var max_tokens: Int
        var system: String
        var messages: [Message]
    }

    private struct Answer: Decodable {
        struct Block: Decodable { var type: String, text: String? }
        struct Usage: Decodable {
            var input_tokens: Number?
            var cache_creation_input_tokens: Number?
            var cache_read_input_tokens: Number?
            var output_tokens: Number?
        }
        var content: [Block]
        var stop_reason: String?
        var usage: Usage?
    }

    func listing(after: String?) -> Letter {
        Letter(path: "models", query: [URLQueryItem(name: "limit", value: "1000")] + (after.map { [URLQueryItem(name: "after_id", value: $0)] } ?? []), headers: Self.headers)
    }

    func models(in data: Data) throws(OnlineProblem) -> (models: [OnlineCard], next: String?) {
        guard let listing = try? JSONDecoder().decode(Listing.self, from: data) else { throw .unreadable }
        let models = listing.data.filter { $0.lifecycle != "retired" }.map {
            OnlineCard(id: $0.id, name: $0.display_name, holds: $0.max_input_tokens?.value, mostTokens: $0.max_tokens?.value, ends: $0.retires_at)
        }
        return (models, listing.has_more == true ? listing.last_id : nil)
    }

    func asking(_ question: OnlineQuestion, _ model: OnlineCard) -> Letter {
        let most = min(question.mostTokens + Self.thinking, model.mostTokens ?? .max)
        let asking = Asking(model: model.id, max_tokens: most, system: question.instructions, messages: [.init(content: question.text)])
        return Letter(path: "messages", headers: Self.headers, body: try? JSONEncoder().encode(asking))
    }

    func answer(in data: Data, to letter: Letter) -> (Result<String, OnlineProblem>, Used) {
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { return (.failure(.unreadable), Used()) }
        let usage = answer.usage
        let read = [usage?.input_tokens, usage?.cache_creation_input_tokens, usage?.cache_read_input_tokens].compactMap { $0?.value }
        let used = Used(read: read.isEmpty ? nil : read.reduce(0, +), written: usage?.output_tokens?.value)
        switch answer.stop_reason {
        case "end_turn", "stop_sequence":
            let text = answer.content.filter { $0.type == "text" }.compactMap(\.text).joined()
            return (text.isEmpty ? .failure(.unreadable) : .success(text), used)
        case "refusal": return (.failure(.refused), used)
        case "max_tokens", "model_context_window_exceeded": return (.failure(.cutOff), used)
        default: return (.failure(.unreadable), used)
        }
    }

    func problem(_ refusal: Refusal, about: Asked) -> OnlineProblem {
        switch refusal.code {
        // The same number as "too fast", and waiting a minute is no use.
        case "enforced_spend_limit_reached", "contract_spend_limit_reached": return .serviceLimit
        case "organization_on_hold": return .notAllowed
        default: break
        }
        // These have no code of their own.
        if refusal.status == 400 {
            if refusal.says("You have reached your specified") { return .ownLimit }
            if refusal.says("not scoped to a workspace") { return .notAllowed }
            if refusal.says("prompt is too long") { return .tooLong }
        }
        return refusal.plainly(about: about)
    }
}
