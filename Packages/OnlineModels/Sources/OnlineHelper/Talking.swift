import Foundation
import OnlineModels

/// One request, before the address and the key are added.
struct Letter {
    var path: String
    var query: [URLQueryItem] = []
    var headers: [String: String] = [:]
    /// Nil only asks for something.
    var body: Data?

    func url(at address: ServiceAddress) -> URL {
        let url = address.url.appending(path: path)
        return query.isEmpty ? url : url.appending(queryItems: query)
    }
}

enum Asked { case list, question }

/// A number as a service writes it. One that is no whole number, or is beyond everything, doesn't spoil the answer around it.
struct Number: Decodable {
    let value: Int?

    init(from decoder: any Decoder) throws {
        let one = try decoder.singleValueContainer()
        value = (try? one.decode(Int.self)).map(Count.limited)
            ?? (try? one.decode(Double.self)).flatMap { $0.isFinite ? Int(min(max($0, 0), Double(Count.most))) : nil }
    }
}

/// A way of talking to a service. Another way is another value of this type.
protocol Talking: Sendable {
    func listing(after: String?) -> Letter
    func models(in data: Data) throws(OnlineProblem) -> (models: [OnlineCard], next: String?)
    func asking(_ question: OnlineQuestion, _ model: OnlineCard) -> Letter
    /// What was used counts also when the answer is of no use.
    /// - Parameter letter: what was sent. Some don't say that an answer was cut off, and only what was asked for shows it.
    func answer(in data: Data, to letter: Letter) -> (Result<String, OnlineProblem>, Used)
    /// Reads the reason and not only the number: "too fast" and "no credit" can have the same one.
    func problem(_ refusal: Refusal, about: Asked) -> OnlineProblem
}

/// How much a question and its answer may take together where the app decides it, in tokens. More of it takes more memory.
enum Room { static func tokens(memory: UInt64) -> Int { memory < 24 << 30 ? 8_192 : 16_384 } }

extension Way {
    var talking: any Talking {
        switch self {
        case .anthropic: AnthropicWay()
        case .openAI, .likeOpenAI, .google: OpenAIWay(way: self)
        case .ollama: OllamaWay()
        case .lmStudio: LMStudioWay()
        }
    }
}

/// A service said no. Its own words are only looked at here. They go nowhere, because some repeat what was sent.
struct Refusal {
    private struct Body: Decodable {
        struct Reason: Decodable {
            struct Details: Decodable { var error_code: String? }
            var type: String?
            var message: String?
            var code: String?
            var status: String?
            var details: Details?

            enum CodingKeys: CodingKey { case type, message, code, status, details }
            /// Each by itself: some write a number where others write a word.
            init(from decoder: any Decoder) throws {
                let parts = try decoder.container(keyedBy: CodingKeys.self)
                type = try? parts.decode(String.self, forKey: .type)
                message = try? parts.decode(String.self, forKey: .message)
                code = try? parts.decode(String.self, forKey: .code)
                status = try? parts.decode(String.self, forKey: .status)
                details = try? parts.decode(Details.self, forKey: .details)
            }
        }
        var error: Reason
    }
    /// Ollama's has a sentence and nothing else.
    private struct Plain: Decodable { var error: String }

    var status: Int
    var type: String?
    var code: String?
    var message = ""
    /// Seconds.
    var wait: Double?

    init(_ response: HTTPURLResponse, _ data: Data, now: Date) {
        status = response.statusCode
        // Google wrote it into a list for a while, with a number for the code and the word beside it in capitals.
        let body = (try? JSONDecoder().decode(Body.self, from: data)) ?? (try? JSONDecoder().decode([Body].self, from: data))?.first
        if let reason = body?.error {
            (type, code, message) = (reason.type, reason.details?.error_code ?? reason.code ?? reason.status?.lowercased(), reason.message ?? "")
        } else if let plain = try? JSONDecoder().decode(Plain.self, from: data) { message = plain.error }
        func number(_ name: String) -> Double? { response.value(forHTTPHeaderField: name).flatMap(Double.init) }
        let named = number("Retry-After-Ms").map { $0 / 1000 } ?? number("Retry-After")
            ?? response.value(forHTTPHeaderField: "Retry-After").flatMap(Self.date).map { $0.timeIntervalSince(now) }
        wait = named.flatMap { $0.isFinite ? min(max($0, 0), OnlineProblem.longestWait) : nil }
    }

    private static func date(_ text: String) -> Date? {
        let form = DateFormatter()
        (form.locale, form.timeZone) = (Locale(identifier: "en_US_POSIX"), TimeZone(identifier: "GMT"))
        form.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        return form.date(from: text)
    }

    func says(_ words: String) -> Bool { message.range(of: words, options: .caseInsensitive) != nil }

    /// What the number alone means, where a service gives no better reason.
    func plainly(about: Asked) -> OnlineProblem {
        switch status {
        case 401: .wrongKey
        case 402: .noCredit
        case 403: .notAllowed
        case 404: about == .list ? .nobodyThere : .modelGone
        case 408, 504: .tooSlow
        case 413: .tooLong
        case 429, 503, 529: .busy(wait: wait)
        default: .failed
        }
    }
}
