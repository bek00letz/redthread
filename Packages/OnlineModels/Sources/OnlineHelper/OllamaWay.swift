import Foundation
import OnlineModels

/// https://docs.ollama.com/api/tags, /api/chat and /api/errors, read on 1 January 2027, and for what those leave out the shapes in
/// Ollama's own code (api/types.go). Its own way, because only there the app can say how much text has to fit.
struct OllamaWay: Talking {
    /// How much a question and its answer may take together. Ollama would take 4,096 on a smaller Mac, and cut what is longer
    /// without a word. It is the same for every question, or the model would be loaded again each time.
    private let room: Int
    /// Some can't be told not to think, and it counts as part of the answer.
    private static let thinking = 2_000

    init(memory: UInt64 = ProcessInfo.processInfo.physicalMemory) { room = Room.tokens(memory: memory) }

    private struct Listing: Decodable {
        struct Model: Decodable {
            struct Details: Decodable { var context_length: Number? }
            var name: String
            var remote_model: String?
            var remote_host: String?
            var size: Number?
            var details: Details?
            var capabilities: [String]?
        }
        var models: [Model]
    }

    private struct Asking: Encodable {
        struct Message: Encodable { var role: String, content: String }
        struct Options: Encodable { var num_ctx: Int?, num_predict: Int }
        var model: String
        var messages: [Message]
        var stream = false
        var think: Bool?
        /// A text that is too long is an error, and nothing is left out in silence.
        var truncate = false
        var shift = false
        var options: Options
    }

    private struct Answer: Decodable {
        struct Message: Decodable { var content: String? }
        var message: Message?
        var done: Bool?
        var done_reason: String?
        var prompt_eval_count: Number?
        var eval_count: Number?
    }

    func listing(after: String?) -> Letter { Letter(path: "api/tags") }

    func models(in data: Data) throws(OnlineProblem) -> (models: [OnlineCard], next: String?) {
        // Whatever this is, it isn't Ollama.
        guard let listing = try? JSONDecoder().decode(Listing.self, from: data) else { throw .nobodyThere }
        return (listing.models.filter(writes).map(card), nil)
    }

    private func writes(_ model: Listing.Model) -> Bool { model.capabilities.map { $0.contains("completion") } ?? !model.name.lowercased().contains("embed") }

    private func card(_ model: Listing.Model) -> OnlineCard {
        // Only one that says nothing of another computer, in any of the ways Ollama has for it, is taken for one that runs here.
        let isOnline = model.remote_host != nil || model.remote_model != nil || model.name.hasSuffix("cloud")
        let holds = model.details?.context_length?.value.flatMap { $0 > 0 ? $0 : nil }
        return OnlineCard(
            id: model.name, name: model.name.hasSuffix(":latest") ? String(model.name.dropLast(7)) : model.name,
            holds: isOnline ? holds : min(holds ?? room, room), place: isOnline ? .online : .thisMac, bytes: isOnline ? nil : model.size?.value,
            thinks: model.capabilities?.contains("thinking")
        )
    }

    func asking(_ question: OnlineQuestion, _ model: OnlineCard) -> Letter {
        let asking = Asking(
            model: model.id, messages: [.init(role: "system", content: question.instructions), .init(role: "user", content: question.text)],
            think: model.thinks == true ? false : nil,
            options: .init(num_ctx: model.place == .thisMac ? model.holds ?? room : nil, num_predict: question.mostTokens + (model.thinks == true ? Self.thinking : 0))
        )
        return Letter(path: "api/chat", body: try? JSONEncoder().encode(asking))
    }

    func answer(in data: Data, to letter: Letter) -> (Result<String, OnlineProblem>, Used) {
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { return (.failure(.unreadable), Used()) }
        let used = Used(read: answer.prompt_eval_count?.value, written: answer.eval_count?.value)
        switch answer.done_reason {
        case "stop" where answer.done == true:
            let text = answer.message?.content ?? ""
            return (text.isEmpty ? .failure(.unreadable) : .success(text), used)
        case "length": return (.failure(.cutOff), used)
        default: return (.failure(.unreadable), used)
        }
    }

    func problem(_ refusal: Refusal, about: Asked) -> OnlineProblem {
        switch refusal.status {
        case 400 where refusal.says("context length"): .tooLong
        case 401, 403: .notAllowed
        case 429 where refusal.says("usage limit"): .serviceLimit
        case 500 where refusal.says("system memory"): .noRoom
        // Ollama is there, and who should answer for it online isn't.
        case 502: .busy(wait: refusal.wait)
        default: refusal.plainly(about: about)
        }
    }
}
