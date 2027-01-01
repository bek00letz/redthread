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
            case .sayYes(let book, let service, let words, let only):
                try noting { try memory.allow(book, service.address, words: words, only: only, at: now()) }
                return .done
            case .readOn(let book, let address, let words):
                let hasYes = try noting { try memory.goOn(book, address, words: words) }
                return hasYes ? .done : .problem(.noYes)
            case .alsoThese(let book, let address, let words):
                let hasYes = try noting { try memory.allowMore(book, address, words: words) }
                return hasYes ? .done : .problem(.noYes)
            case .takeBack(let book, let address):
                try noting { try memory.forbid(book, address) }
                return .done
            case .yeses(let book):
                return try noting { .yeses(try memory.yeses().filter { book == nil || $0.book == book }, isWhole: try memory.areYesesWhole()) }
            case .sent(let book):
                return try noting { .sent(try memory.sent().filter { book == nil || $0.errand.book == book }, isWhole: try memory.isSentWhole()) }
            }
        } catch let none as NoAnswer {
            return .problem(none.problem)
        } catch {
            return .problem(error as? OnlineProblem ?? .failed)
        }
    }

    /// Words of a book. This is the only way they can leave.
    private func ask(
        _ question: OnlineQuestion, _ service: Service, _ key: ServiceKey?, _ model: OnlineCard, for errand: Errand
    ) async throws(OnlineProblem) -> OnlineReply {
        if try await staysHere(service, model) {
            if Task.isCancelled { throw .failed }
            do {
                let (answer, used) = try await ask(question, service, nil, model)
                return .answer(try answer.get(), used)
            } catch { throw (error as? NoAnswer)?.problem ?? error as? OnlineProblem ?? .failed }
        }
        let known = try noting { try memory.yes(errand.book, service.address) }
        guard let yes = known, yes.holds(for: errand.job) else { throw .noYes }
        guard key == nil || key?.address == service.address else { throw .otherAddress }
        let line = Sent(errand, to: service, model: model.id, at: now()), words = OnlineQuestion.words(in: question.text)
        // Whoever asks may have lost count, or ask the same for ever. Here it ends.
        guard words <= yes.left else { throw .amountReached }
        // Whoever asked has hung up: the reading was paused, the book was closed, or another model reads it now.
        if Task.isCancelled { throw .failed }
        // Before it goes, it may go. If this Mac goes off in the next moment, that is what stands there.
        try noting {
            try memory.spend(words, of: yes)
            try memory.note(line) { $0.maybeQuestions += 1; $0.maybeWords += words }
        }

        let answer: Result<String, OnlineProblem>, used: Used
        do { (answer, used) = try await ask(question, service, key, model) } catch {
            switch error.fate {
            case .stayed:
                try? memory.giveBack(words, to: yes)
                try? memory.note(line) { $0.maybeQuestions -= 1; $0.maybeWords -= words }
            case .unknown: break
            case .went: try? memory.note(line) { $0.wentFor(words) }
            }
            throw error.problem
        }
        // It is paid for, also when the answer is of no use. If this can't be written, the line above still stands.
        try? memory.note(line) { $0.wentFor(words); $0.used = $0.used + used }
        return .answer(try answer.get(), used)
    }

    /// Whether the words of a book stay on this Mac, and so need no yes and aren't noted as sent. Whoever asks says so for the
    /// model they know, and a program can have another one under the same name by now. So the program is asked before every question.
    private func staysHere(_ service: Service, _ model: OnlineCard) async throws(OnlineProblem) -> Bool {
        guard service.way.isForThisMac, model.place == .thisMac else { return false }
        guard try await models(service, nil).first(where: { $0.id == model.id })?.place == .thisMac else { throw .modelGone }
        return true
    }

    private func ask(
        _ question: OnlineQuestion, _ service: Service, _ key: ServiceKey?, _ model: OnlineCard
    ) async throws(NoAnswer) -> (Result<String, OnlineProblem>, Used) {
        let way = service.way.talking
        let letter = way.asking(question, model), (answer, used) = way.answer(in: try await send(letter, to: service, key, about: .question), to: letter)
        return (answer.flatMap { $0.utf8.count > Self.longestAnswer ? .failure(.unreadable) : .success($0) }, used)
    }

    /// In bytes. No job needs a tenth of it, and somebody has to read it.
    static let longestAnswer = 200_000
    static let mostModels = 2_000, longestName = 200

    private func models(_ service: Service, _ key: ServiceKey?) async throws(OnlineProblem) -> [OnlineCard] {
        let way = service.way.talking
        var found: [OnlineCard] = [], next: String?
        // A service that never ends its list isn't followed for ever.
        for _ in 0..<20 {
            let data: Data
            do { data = try await send(way.listing(after: next), to: service, key, about: .list) } catch { throw error.problem }
            let page = try way.models(in: data)
            found += page.models.filter { !$0.id.isEmpty && $0.id.count <= Self.longestName }.map { model in
                var model = model
                model.name = String(model.name.prefix(Self.longestName))
                return model
            }
            guard found.count < Self.mostModels, let after = page.next, after != next else { break }
            next = after
        }
        return Array(found.prefix(Self.mostModels))
    }

    /// The only place where a key is added to anything, and where anything is sent.
    private func send(_ letter: Letter, to service: Service, _ key: ServiceKey?, about: Asked) async throws(NoAnswer) -> Data {
        // What is made for this Mac goes nowhere else, and nothing else goes to a program here. macOS can't see to that.
        guard service.way.isForThisMac == service.address.isOnThisMac, key == nil || key?.address == service.address else {
            throw NoAnswer(problem: .otherAddress, fate: .stayed)
        }
        guard key != nil || service.way.isForThisMac else { throw NoAnswer(problem: .noKey, fate: .stayed) }
        var request = URLRequest(url: letter.url(at: service.address))
        request.httpMethod = letter.body == nil ? "GET" : "POST"
        request.httpBody = letter.body
        for (name, value) in letter.headers { request.setValue(value, forHTTPHeaderField: name) }
        if letter.body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        // Without this macOS would add the app's name and version, and the system's.
        request.setValue("Mac", forHTTPHeaderField: "User-Agent")
        if let key { request.setValue("Bearer " + key.secret, forHTTPHeaderField: "Authorization") }

        let data: Data, response: HTTPURLResponse
        do { (data, response) = try await transport.send(request) } catch {
            var none = NoAnswer(reaching: error)
            if service.way.isForThisMac, [.nobodyThere, .offline].contains(none.problem) { none.problem = .notOpen }
            throw none
        }
        switch response.statusCode {
        case 200..<300: return data
        case 300..<400: throw NoAnswer(problem: .otherAddress, fate: .went)
        default: throw NoAnswer(problem: service.way.talking.problem(Refusal(response, data, now: now()), about: about), fate: .went)
        }
    }

    private func noting<Result>(_ work: () throws -> Result) throws(OnlineProblem) -> Result {
        do { return try work() } catch { throw .notNoted }
    }
}

private extension Sent {
    /// What may have gone did.
    mutating func wentFor(_ words: Int) {
        (maybeQuestions, maybeWords) = (maybeQuestions - 1, maybeWords - words)
        (questions, self.words) = (questions + 1, self.words + words)
    }
}

/// Why there is no answer, and what became of what was to be sent.
struct NoAnswer: Error {
    enum Fate {
        /// It surely never left this Mac.
        case stayed
        /// It was under way. It may have arrived or not.
        case unknown
        case went
    }

    var problem: OnlineProblem
    var fate: Fate

    /// Everything that isn't known for sure counts as if it had gone.
    init(reaching error: any Error) {
        problem = OnlineProblem(reaching: error)
        fate = switch (error as? URLError)?.code {
        // There was no line, or nobody at its end, or somebody who isn't who they should be. Words only follow after that.
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff, .cannotFindHost, .dnsLookupFailed, .cannotConnectToHost,
             .unsupportedURL, .badURL, .appTransportSecurityRequiresSecureConnection,
             .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot: .stayed
        case .dataLengthExceedsMaximum: .went
        default: .unknown
        }
    }

    init(problem: OnlineProblem, fate: Fate) { (self.problem, self.fate) = (problem, fate) }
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
        case .dataLengthExceedsMaximum: .unreadable
        default: .failed
        }
    }
}
