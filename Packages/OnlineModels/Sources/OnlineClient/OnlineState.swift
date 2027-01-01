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
    private let observer = Mutex<(@Sendable () -> Void)?>(nil)

    public init(now: @escaping @Sendable () -> Date = { Date() }) { self.now = now }

    /// Calls back, on any thread, whenever something stops or goes on. One place in the app listens, and tells the others.
    public func observe(_ tell: @escaping @Sendable () -> Void) { observer.withLock { $0 = tell } }

    private func change(_ body: (inout sending [Scope: Halt]) -> Void) {
        let isNew = halts.withLock { halts in
            let before = halts
            body(&halts)
            return halts != before
        }
        if isNew { observer.withLock { $0 }?() }
    }

    /// Why nothing is asked now, or nil.
    public func halt(_ address: ServiceAddress, model: String, book: String) -> Halt? {
        let time = now()
        return halts.withLock { halts in
            [.service(address), .model(address, model), .book(address, book)].compactMap { halts[$0] }.first { $0.until.map { $0 > time } ?? true }
        }
    }

    /// The author did something about it: said yes, pasted a key, added credit, or chose "Go on".
    public func goOn(_ address: ServiceAddress) {
        change { halts in
            halts = halts.filter { scope, _ in
                switch scope {
                case .service(let place), .model(let place, _), .book(let place, _): place != address
                }
            }
        }
    }

    /// - Parameter book: nil if the author asked themselves. Then it says nothing about what stops the reading of the book.
    func answered(_ address: ServiceAddress, model: String, book: String?) {
        change { halts in
            for scope in [Scope.service(address), .model(address, model)] + (book.map { [.book(address, $0)] } ?? []) { halts[scope] = nil }
        }
    }

    /// Something went wrong there, and how long nothing more is asked follows from it.
    /// - Parameter book: as in `answered`.
    public func note(_ problem: OnlineProblem, _ address: ServiceAddress, model: String, book: String?) {
        let scope: Scope
        switch problem {
        // About these words and not about the service, which did answer.
        case .refused, .tooLong, .cutOff, .unreadable: return answered(address, model: model, book: book)
        case .modelGone, .noRoom: scope = .model(address, model)
        case .noYes, .amountReached:
            guard let book else { return }
            scope = .book(address, book)
        case .noKey, .keyNotRead, .keyOfAnotherBuild, .wrongKey, .notAllowed, .noCredit, .ownLimit, .serviceLimit, .offline, .nobodyThere, .busy, .tooSlow,
             .otherAddress, .notNoted, .noHelper, .failed, .notOpen: scope = .service(address)
        }
        let time = now()
        change { halts in
            var halt = Halt(problem: problem)
            if !problem.isStanding {
                // Being offline isn't the service's doing, and it goes on whenever the Mac is back. So does a program once it is open.
                let waits: [OnlineProblem] = [.offline, .notOpen]
                if !waits.contains(problem), let before = halts[scope], before.until != nil, !waits.contains(before.problem) { halt.times = before.times + 1 }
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
