import Foundation
import OnlineModels

/// https://developers.openai.com/api/docs/api-reference/chat/create, read on 31 December 2026. Most other services copied it,
/// and a copy may not know what came later.
struct OpenAIWay: Talking {
    let isCopy: Bool

    /// Models that think count it as part of the answer. A copy may refuse more than its model can write.
    private var thinking: Int { isCopy ? 4_000 : 16_000 }

    private struct Listing: Decodable {
        struct Model: Decodable { var id: String, created: Number? }
        var data: [Model]
        var has_more: Bool?
        var last_id: String?
    }

    private struct Asking: Encodable {
        struct Message: Encodable { var role: String, content: String }
        var model: String
        var messages: [Message]
        var max_completion_tokens: Int?
        var max_tokens: Int?
        /// The question isn't kept there for the author to look at, only as long as the service keeps everything.
        var store: Bool?
    }

    private struct Answer: Decodable {
        struct Choice: Decodable {
            struct Message: Decodable { var content: String?, refusal: String? }
            var message: Message
            var finish_reason: String?
        }
        struct Usage: Decodable { var prompt_tokens: Number?, completion_tokens: Number? }
        var choices: [Choice]
        var usage: Usage?
    }

    func listing(after: String?) -> Letter { Letter(path: "models", query: after.map { [URLQueryItem(name: "after", value: $0)] } ?? []) }

    func models(in data: Data) throws(OnlineProblem) -> (models: [OnlineCard], next: String?) {
        guard let listing = try? JSONDecoder().decode(Listing.self, from: data) else { throw .unreadable }
        // Their list has no order, and nobody looks for an old one first.
        let newest = listing.data.enumerated().sorted { ($1.element.created?.value ?? 0, $0.offset) < ($0.element.created?.value ?? 0, $1.offset) }.map(\.element.id)
        let writers = newest.filter { id in !Self.others.contains(where: id.lowercased().contains) }
        return ((writers.isEmpty ? newest : writers).map { OnlineCard(id: $0) }, listing.has_more == true ? listing.last_id : nil)
    }

    /// Models for sound, pictures and search stand in the same list, and it doesn't say which they are.
    private static let others = ["embed", "whisper", "tts", "dall-e", "image", "audio", "realtime", "moderation", "transcribe", "sora"]

    func asking(_ question: OnlineQuestion, _ model: OnlineCard) -> Letter {
        let most = min(question.mostTokens + thinking, model.mostTokens ?? .max)
        let asking = Asking(
            model: model.id,
            messages: [.init(role: isCopy ? "system" : "developer", content: question.instructions), .init(role: "user", content: question.text)],
            max_completion_tokens: isCopy ? nil : most, max_tokens: isCopy ? most : nil, store: isCopy ? nil : false
        )
        return Letter(path: "chat/completions", body: try? JSONEncoder().encode(asking))
    }

    func answer(in data: Data) -> (Result<String, OnlineProblem>, Used) {
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { return (.failure(.unreadable), Used()) }
        let used = Used(read: answer.usage?.prompt_tokens?.value, written: answer.usage?.completion_tokens?.value)
        guard let choice = answer.choices.first else { return (.failure(.unreadable), used) }
        if choice.message.refusal?.isEmpty == false { return (.failure(.refused), used) }
        switch choice.finish_reason {
        case "stop":
            let text = choice.message.content ?? ""
            return (text.isEmpty ? .failure(.unreadable) : .success(text), used)
        case "content_filter": return (.failure(.refused), used)
        case "length": return (.failure(.cutOff), used)
        default: return (.failure(.unreadable), used)
        }
    }

    func problem(_ refusal: Refusal, about: Asked) -> OnlineProblem {
        switch refusal.code {
        case "credit_balance_exhausted", "insufficient_quota": return .noCredit
        case "organization_spend_limit_exceeded", "project_spend_limit_exceeded", "api_key_spend_limit_exceeded": return .ownLimit
        case "organization_usage_limit_exceeded": return .serviceLimit
        case "context_length_exceeded": return .tooLong
        case "invalid_prompt", "misalignment_policy_violation": return .refused
        case "model_not_found": return .modelGone
        default: break
        }
        if refusal.type == "insufficient_quota" { return .noCredit }
        return refusal.plainly(about: about)
    }
}
