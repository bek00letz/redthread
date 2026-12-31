import Foundation
import OnlineModels

/// The only part of the app that can go online. It does one thing at a time when told to, and never anything by itself.
///
/// "Nothing leaves without a yes" is checked here and nowhere else. The yes is kept here as well, so whoever asks can't
/// claim to have one.
public actor Helper {
    private let transport: any Transport
    private let memory: Memory
    private let now: @Sendable () -> Date

    public init(_ transport: any Transport, _ notebook: any Notebook, now: @escaping @Sendable () -> Date = { Date() }) {
        (self.transport, self.memory, self.now) = (transport, Memory(notebook: notebook), now)
    }

    public func reply(to request: OnlineRequest) async -> OnlineReply {
        do {
            switch request {
            case .models(let service, let key):
                return .models(try await models(service, key))
            case .tryOut(let service, let key, let model):
                let (answer, used) = try await ask(TryOut.question, service, key, model)
                return .answer(try answer.get(), used)
            case .ask(let question, let service, let key, let model, let errand):
                return try await ask(question, service, key, model, for: errand)
            case .sayYes(let book, let service, let words):
                try noting { try memory.allow(book, service.address, words: words, at: now()) }
                return .done
            case .readOn(let book, let address, let words):
                let hasYes = try noting { try memory.goOn(book, address, words: words) }
                return hasYes ? .done : .problem(.noYes)
            case .takeBack(let book, let address):
                try noting { try memory.forbid(book, address) }
                return .done
            case .yeses(let book):
                return .yeses(try noting { try memory.yeses().filter { book == nil || $0.book == book } })
            case .sent(let book):
                return .sent(try noting { try memory.sent().filter { book == nil || $0.errand.book == book } })
            }
        } catch {
            return .problem(error)
        }
    }

    /// Words of a book. This is the only way they can leave.
    private func ask(
        _ question: OnlineQuestion, _ service: Service, _ key: ServiceKey, _ model: OnlineCard, for errand: Errand
    ) async throws(OnlineProblem) -> OnlineReply {
        let known = try noting { try memory.yes(errand.book, service.address) }
        guard let yes = known else { throw .noYes }
        guard key.address == service.address else { throw .otherAddress }
        var line = Sent(errand, to: service, model: model.id, at: now())
        line.questions = 1
        line.words = OnlineQuestion.words(in: question.text)
        // Whoever asks may have lost count, or ask the same for ever. Here it ends.
        guard line.words <= yes.left else { throw .amountReached }
        try noting {
            try memory.spend(line.words, of: yes)
            try memory.note(line)
        }

        let (answer, used) = try await ask(question, service, key, model)
        // It is paid for, also when the answer is of no use. If this can't be written, the line above still stands.
        (line.questions, line.words, line.used) = (0, 0, used)
        try? memory.note(line)
        return .answer(try answer.get(), used)
    }

    private func ask(
        _ question: OnlineQuestion, _ service: Service, _ key: ServiceKey, _ model: OnlineCard
    ) async throws(OnlineProblem) -> (Result<String, OnlineProblem>, Used) {
        let way = service.way.talking
        return way.answer(in: try await send(way.asking(question, model), to: service, key, about: .question))
    }

    private func models(_ service: Service, _ key: ServiceKey) async throws(OnlineProblem) -> [OnlineCard] {
        let way = service.way.talking
        var found: [OnlineCard] = [], next: String?
        // A service that never ends its list isn't followed for ever.
        for _ in 0..<20 {
            let page = try way.models(in: try await send(way.listing(after: next), to: service, key, about: .list))
            found += page.models
            guard let after = page.next, after != next else { break }
            next = after
        }
        return found
    }

    /// The only place where a key is added to anything, and where anything is sent.
    private func send(_ letter: Letter, to service: Service, _ key: ServiceKey, about: Asked) async throws(OnlineProblem) -> Data {
        guard key.address == service.address else { throw .otherAddress }
        var request = URLRequest(url: letter.url(at: service.address))
        request.httpMethod = letter.body == nil ? "GET" : "POST"
        request.httpBody = letter.body
        for (name, value) in letter.headers { request.setValue(value, forHTTPHeaderField: name) }
        if letter.body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        // Without this macOS would add the app's name and version, and the system's.
        request.setValue("Mac", forHTTPHeaderField: "User-Agent")
        request.setValue("Bearer " + key.secret, forHTTPHeaderField: "Authorization")

        let data: Data, response: HTTPURLResponse
        do { (data, response) = try await transport.send(request) } catch { throw OnlineProblem(reaching: error) }
        switch response.statusCode {
        case 200..<300: return data
        case 300..<400: throw .otherAddress
        default: throw service.way.talking.problem(Refusal(response, data, now: now()), about: about)
        }
    }

    private func noting<Result>(_ work: () throws -> Result) throws(OnlineProblem) -> Result {
        do { return try work() } catch { throw .notNoted }
    }
}

extension OnlineProblem {
    /// Why no answer came at all. Only its number is looked at: the error itself can hold the whole address and more.
    init(reaching error: any Error) {
        self = switch (error as? URLError)?.code {
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff: .offline
        case .cannotFindHost, .dnsLookupFailed, .cannotConnectToHost, .unsupportedURL, .badURL,
             .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateNotYetValid,
             .serverCertificateHasUnknownRoot, .appTransportSecurityRequiresSecureConnection: .nobodyThere
        case .timedOut: .tooSlow
        default: .failed
        }
    }
}
