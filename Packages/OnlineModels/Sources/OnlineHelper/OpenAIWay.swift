import Foundation
import OnlineModels

/// https://developers.openai.com/api/docs/api-reference/chat/create, read on 31 December 2026. Most other services copied it,
/// and a copy may not know what came later.
///
/// Google's copy: https://aistudio.google.com/docs/openai, /docs/models and /docs/api-errors, read on 1 January 2027.
struct OpenAIWay: Talking {
    let way: Way
    /// Gets only what the first version knew.
    private var isCopy: Bool { way != .openAI }

    /// Models that think count it as part of the answer. A copy may refuse more than its model can write. Google's write 65,536.
    private var thinking: Int { way == .likeOpenAI ? 4_000 : 16_000 }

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
        var newest = listing.data.enumerated().sorted { ($1.element.created?.value ?? 0, $0.offset) < ($0.element.created?.value ?? 0, $1.offset) }.map(\.element.id)
        // Google may not say when one came. The number in the name does, and those without one come after.
        if way == .google, listing.data.allSatisfy({ $0.created == nil }) {
            newest = newest.enumerated().sorted { (Self.number($1.element), $0.offset) < (Self.number($0.element), $1.offset) }.map(\.element)
        }
        let writers = newest.filter(writes)
        return ((writers.isEmpty ? newest : writers).map(card), listing.has_more == true ? listing.last_id : nil)
    }

    private func writes(_ id: String) -> Bool {
        let id = OnlineCard(id: id).bareID.lowercased()
        if Self.others.contains(where: id.contains) { return false }
        return way != .google || Self.googleWriters.contains(where: id.hasPrefix) && Set(id.split(separator: "-").map(String.init)).isDisjoint(with: Self.googleOthers)
    }

    /// Google's list may not say how much one takes. Each Gemini that writes takes 1,048,576 tokens on the pages that say it. Far
    /// less is claimed here, and it is more than any question needs.
    private func card(_ id: String) -> OnlineCard { OnlineCard(id: id, holds: way == .google && OnlineCard(id: id).bareID.hasPrefix("gemini-") ? 200_000 : nil) }

    /// The 3.8 of "gemini-3.8-flash".
    private static func number(_ id: String) -> Double { id.split(separator: "-").lazy.compactMap { Double($0) }.first { $0 > 0 && $0 < 100 } ?? 0 }

    /// Families that write. Video, music and worlds have names of their own.
    private static let googleWriters = ["gemini-", "gemma-"]
    /// A part of the name between two hyphens: talking live, moving robots, clicking, yes or no.
    private static let googleOthers: Set<String> = ["live", "robotics", "computer", "decision", "omni", "banana"]

    /// Models for sound, pictures and search stand in the same list, and it doesn't say which they are.
    private static let others = ["embed", "whisper", "tts", "dall-e", "image", "audio", "realtime", "moderation", "transcribe", "sora"]

    func asking(_ question: OnlineQuestion, _ model: OnlineCard) -> Letter {
        let most = min(question.mostTokens + thinking, model.mostTokens ?? .max)
        let asking = Asking(
            // Google's own examples ask without "models/", whatever its list says.
            model: way == .google ? model.bareID : model.id,
            messages: [.init(role: isCopy ? "system" : "developer", content: question.instructions), .init(role: "user", content: question.text)],
            max_completion_tokens: isCopy ? nil : most, max_tokens: isCopy ? most : nil, store: isCopy ? nil : false
        )
        return Letter(path: "chat/completions", body: try? JSONEncoder().encode(asking))
    }

    func answer(in data: Data, to letter: Letter) -> (Result<String, OnlineProblem>, Used) {
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { return (.failure(.unreadable), Used()) }
        let used = Used(read: answer.usage?.prompt_tokens?.value, written: answer.usage?.completion_tokens?.value)
        guard let choice = answer.choices.first else { return (.failure(.unreadable), used) }
        if choice.message.refusal?.isEmpty == false { return (.failure(.refused), used) }
        switch choice.finish_reason {
        case "stop":
            let text = choice.message.content ?? ""
            return (text.isEmpty ? .failure(.unreadable) : .success(text), used)
        case let reason? where reason.hasPrefix("content_filter"): return (.failure(.refused), used)
        case "length": return (.failure(.cutOff), used)
        default: return (.failure(.unreadable), used)
        }
    }

    func problem(_ refusal: Refusal, about: Asked) -> OnlineProblem {
        switch refusal.code {
        case "credit_balance_exhausted", "insufficient_quota", "payment_required": return .noCredit
        case "organization_spend_limit_exceeded", "project_spend_limit_exceeded", "api_key_spend_limit_exceeded": return .ownLimit
        case "organization_usage_limit_exceeded", "quota_exceeded": return .serviceLimit
        case "context_length_exceeded": return .tooLong
        case "invalid_prompt", "misalignment_policy_violation": return .refused
        case "model_not_found": return .modelGone
        case "authentication": return .wrongKey
        // Both can be about a project without a plan.
        case "permission_denied", "failed_precondition": return refusal.says("key was reported as leaked") ? .wrongKey : .notAllowed
        // Google's older answers have one word for everything that is wrong with a question.
        case "invalid_argument" where refusal.says("API key not valid") || refusal.says("API key expired"): return .wrongKey
        case "invalid_argument" where refusal.says("exceeds the maximum number of tokens"): return .tooLong
        default: break
        }
        if refusal.type == "insufficient_quota" { return .noCredit }
        return refusal.plainly(about: about)
    }
}
