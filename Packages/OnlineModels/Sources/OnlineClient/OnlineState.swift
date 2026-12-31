import Foundation
import OnlineModels
import Synchronization

/// How it stands with the online services, for the whole app. A job looks here before it asks, and what a person reads
/// where the job is comes from here.
public final class OnlineState: Sendable {
    /// What a problem is about. A wrong key stops all books, a missing yes only one.
    private enum Scope: Hashable {
        case service(ServiceAddress)
        case model(ServiceAddress, String)
        case book(ServiceAddress, String)
    }

    public struct Halt: Hashable, Sendable {
        public var problem: OnlineProblem
        /// When it goes on by itself. Nil if it waits for the author.
        public var until: Date?
        var times = 1
    }

    /// So many times in a row it tries again by itself.
    static let tries = 3

    private let halts = Mutex([Scope: Halt]())
    private let now: @Sendable () -> Date

    public init(now: @escaping @Sendable () -> Date = { Date() }) { self.now = now }

    /// Why nothing is asked now, or nil.
    public func halt(_ address: ServiceAddress, model: String, book: String) -> Halt? {
        let time = now()
        return halts.withLock { halts in
            [.service(address), .model(address, model), .book(address, book)].compactMap { halts[$0] }.first { $0.until.map { $0 > time } ?? true }
        }
    }

    /// The author did something about it: said yes, pasted a key, added credit, or chose "Go on".
    public func goOn(_ address: ServiceAddress) {
        halts.withLock { halts in
            halts = halts.filter { scope, _ in
                switch scope {
                case .service(let place), .model(let place, _), .book(let place, _): place != address
                }
            }
        }
    }

    func answered(_ address: ServiceAddress, model: String, book: String) {
        halts.withLock { halts in
            for scope in [Scope.service(address), .model(address, model), .book(address, book)] { halts[scope] = nil }
        }
    }

    /// Something went wrong there, and how long nothing more is asked follows from it.
    public func note(_ problem: OnlineProblem, _ address: ServiceAddress, model: String, book: String) {
        let scope: Scope
        switch problem {
        // About these words and not about the service, which did answer.
        case .refused, .tooLong, .cutOff, .unreadable: return answered(address, model: model, book: book)
        case .modelGone: scope = .model(address, model)
        case .noYes, .amountReached: scope = .book(address, book)
        case .noKey, .keyNotRead, .wrongKey, .notAllowed, .noCredit, .ownLimit, .serviceLimit, .offline, .nobodyThere, .busy, .tooSlow,
             .otherAddress, .notNoted, .noHelper, .failed: scope = .service(address)
        }
        let time = now()
        halts.withLock { halts in
            var halt = Halt(problem: problem)
            if !problem.isStanding {
                // Being offline isn't the service's doing, and it goes on whenever the Mac is back.
                if problem != .offline, let before = halts[scope], before.until != nil, before.problem != .offline { halt.times = before.times + 1 }
                if halt.times <= Self.tries { halt.until = time + problem.wait }
            }
            halts[scope] = halt
        }
    }
}

extension OnlineProblem {
    /// At least a minute, and longer if the service asks for it.
    var wait: TimeInterval { if case .busy(let wait?) = self { max(wait, 60) } else { 60 } }
}
