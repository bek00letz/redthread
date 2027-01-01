import Foundation
import OnlineModels

/// https://lmstudio.ai/docs/developer/rest/list and /rest/chat, read on 1 January 2027. Its own way, because the one it copied from
/// OpenAI doesn't say how big a model is, and can't be told how much text has to fit.
struct LMStudioWay: Talking {
    /// The same for every question, or the model would be loaded again each time.
    private let room: Int
    /// Some can't be told not to think, and it counts as part of the answer.
    private static let thinking = 2_000

    init(memory: UInt64 = ProcessInfo.processInfo.physicalMemory) { room = Room.tokens(memory: memory) }

    private struct Listing: Decodable {
        struct Model: Decodable {
            struct Capabilities: Decodable {
                struct Reasoning: Decodable { var allowed_options: [String]? }
                var reasoning: Reasoning?
            }
            var type: String
            var key: String
            var display_name: String?
            var size_bytes: Number?
            var max_context_length: Number?
            var capabilities: Capabilities?
        }
        var models: [Model]
    }

    private struct Asking: Codable {
        var model: String
        var input: String
        var system_prompt: String
        var context_length: Int
        var max_output_tokens: Int
        /// LM Studio keeps no chat of it.
        var store = false
        var reasoning: String?
    }

    private struct Answer: Decodable {
        struct Item: Decodable { var type: String, content: String? }
        struct Stats: Decodable { var input_tokens: Number?, total_output_tokens: Number? }
        var output: [Item]
        var stats: Stats?
    }

    func listing(after: String?) -> Letter { Letter(path: "api/v1/models") }

    func models(in data: Data) throws(OnlineProblem) -> (models: [OnlineCard], next: String?) {
        // An older LM Studio answers with an error here, and calls it a success.
        guard let listing = try? JSONDecoder().decode(Listing.self, from: data) else { throw .nobodyThere }
        return (listing.models.filter { $0.type == "llm" }.map { model in
            let holds = model.max_context_length?.value.flatMap { $0 > 0 ? $0 : nil }
            return OnlineCard(
                id: model.key, name: model.display_name, holds: min(holds ?? room, room), place: .thisMacOrAnother, bytes: model.size_bytes?.value,
                thinks: model.capabilities?.reasoning.map { $0.allowed_options?.contains("off") == true }
            )
        }, nil)
    }

    /// - `thinks` is true if it can be told not to, and false if it always does.
    func asking(_ question: OnlineQuestion, _ model: OnlineCard) -> Letter {
        let asking = Asking(
            model: model.id, input: question.text, system_prompt: question.instructions, context_length: model.holds ?? room,
            max_output_tokens: question.mostTokens + (model.thinks == nil ? 0 : Self.thinking), reasoning: model.thinks == true ? "off" : nil
        )
        return Letter(path: "api/v1/chat", body: try? JSONEncoder().encode(asking))
    }

    func answer(in data: Data, to letter: Letter) -> (Result<String, OnlineProblem>, Used) {
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { return (.failure(.unreadable), Used()) }
        let used = Used(read: answer.stats?.input_tokens?.value, written: answer.stats?.total_output_tokens?.value)
        // It doesn't say why an answer ends. One that took all it was given was cut off.
        let most = letter.body.flatMap { try? JSONDecoder().decode(Asking.self, from: $0) }?.max_output_tokens
        if let most, let written = used.written, written >= most { return (.failure(.cutOff), used) }
        let text = answer.output.filter { $0.type == "message" }.compactMap(\.content).joined()
        return (text.isEmpty ? .failure(.unreadable) : .success(text), used)
    }

    /// Its pages don't say what its errors look like. So only what is plain is read, and the rest is tried again.
    func problem(_ refusal: Refusal, about: Asked) -> OnlineProblem {
        if refusal.says("context length") { return .tooLong }
        if refusal.says("insufficient system resources") { return .noRoom }
        return refusal.status == 401 || refusal.status == 403 ? .notAllowed : refusal.plainly(about: about)
    }
}
