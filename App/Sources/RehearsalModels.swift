#if DEBUG
import Foundation
import ModelPages
import OnlineClient
import OnlineModels
import Synchronization

/// Stands in for the helper, the services and the keychain in a rehearsal that wants models (`-RehearsalModels yes`). It only
/// remembers and answers: nothing here can go online, keep a key, or write a file.
///
/// It isn't in the app people get. All of this file is left out of that one, Tools/PackageChecks/one_place.py makes sure that it
/// is, and app.yml looks for `mark` in what was built.
nonisolated final class RehearsedService: OnlineHelping {
    /// Long, so that it stands in a built app in one piece.
    static let mark = "An invented service answers, for window tests only"
    /// The one key it doesn't take.
    private static let wrongKey = "wrong"

    /// For "kept the lamp" in the first chapter of the invented cast. For anything else these are no versions of it.
    private static let words = "wrong | “Kept” can mean two things here.\nversion | looked after the lamp\nversion | minded the lamp"

    private struct Notes {
        var yeses: [Yes] = [], sent: [Sent] = []
    }

    private let notes = Mutex(Notes())

    func send(_ request: OnlineRequest) async throws(CancellationError) -> OnlineReply {
        switch request {
        // A program on this Mac, with one model that runs here and one that doesn't.
        case .models(let service, nil):
            guard service.program != nil else { return .problem(.noKey) }
            // The other one is there and isn't open.
            guard service == Service.onThisMac[0] else { return .problem(.notOpen) }
            return .models([
                OnlineCard(id: "wick:8b", holds: 8_192, place: .thisMac, bytes: 5_200_000_000), OnlineCard(id: "wick:400b-cloud", holds: 200_000, place: .online),
            ])
        case .models(let service, let key?):
            guard key.address == service.address, key.secret != Self.wrongKey else { return .problem(.wrongKey) }
            return .models([OnlineCard(id: "lamp-2", name: "Lamp 2", holds: 200_000), OnlineCard(id: "lamp-1", name: "Lamp 1", holds: 200_000)])
        case .tryOut:
            return .answer("Corin | brother | Wenna Tarrow | Her brother Corin\nIsolde Pask | wife | Corin | She had married Corin", Used(read: 300, written: 40))
        case .ask(let question, let service, _, let model, let errand):
            if service.program != nil, model.place == .thisMac { return .answer("none", Used(read: 100, written: 1)) }
            return notes.withLock { notes in
                guard notes.yeses.contains(where: { $0.book == errand.book && $0.address == service.address && $0.holds(for: errand.job) }) else { return .problem(.noYes) }
                var line = Sent(errand, to: service, model: model.id, at: Date())
                (line.questions, line.words) = (1, OnlineQuestion.words(in: question.text))
                notes.sent.append(line)
                return .answer(errand.job == Job.wording.rawValue ? Self.words : "none", Used(read: 100, written: 1))
            }
        case .sayYes(let book, let service, let words, let only):
            notes.withLock { notes in
                notes.yeses.removeAll { $0.book == book && $0.address == service.address }
                notes.yeses.append(Yes(book: book, address: service.address, given: Date(), most: Yes.most(shown: words), only: only))
            }
            return .done
        case .readOn(let book, let address, _):
            return notes.withLock { $0.yeses.contains { $0.book == book && $0.address == address && $0.only == nil } } ? .done : .problem(.noYes)
        case .alsoThese(let book, let address, _):
            return notes.withLock { $0.yeses.contains { $0.book == book && $0.address == address } } ? .done : .problem(.noYes)
        case .takeBack(let book, let address):
            notes.withLock { $0.yeses.removeAll { $0.address == address && (book == nil || $0.book == book) } }
            return .done
        case .yeses(let book): return .yeses(notes.withLock { $0.yeses.filter { book == nil || $0.book == book } })
        case .sent(let book): return .sent(notes.withLock { $0.sent.filter { book == nil || $0.errand.book == book } })
        }
    }
}

/// Keys that are forgotten when the app quits.
actor RehearsedKeys: KeyStore {
    private var all: [ServiceAddress: ServiceKey] = [:]
    func key(for address: ServiceAddress) throws(KeyProblem) -> ServiceKey? { all[address] }
    func keep(_ key: ServiceKey) throws(KeyProblem) { all[key.address] = key }
    func forget(_ address: ServiceAddress) throws(KeyProblem) { all[address] = nil }
}
#endif
