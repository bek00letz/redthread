import Foundation
import OnlineModels
import Synchronization
import XPC

/// Whoever hands a request to the helper. Tests have an invented one.
public protocol OnlineHelping: Sendable {
    /// Throws only `CancellationError`. Everything else that goes wrong is an answer.
    func send(_ request: OnlineRequest) async throws(CancellationError) -> OnlineReply
}

/// The line to the helper inside the app. macOS starts it when it is called, and ends it when nobody needs it.
public struct HelperConnection: OnlineHelping {
    private let open: @Sendable () throws -> XPCSession

    /// - Parameter service: the helper's identifier.
    public init(to service: String) { open = { try XPCSession(xpcService: service) } }

    /// To a helper in the same process, for tests.
    init(to endpoint: XPCEndpoint) { open = { try XPCSession(endpoint: endpoint) } }

    public func send(_ request: OnlineRequest) async throws(CancellationError) -> OnlineReply {
        guard !Task.isCancelled else { throw CancellationError() }
        // One line for one request, so that hanging up stops this one and no other.
        guard let session = try? open() else { return .problem(.noHelper) }
        let once = Once()
        let reply = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                once.wait(continuation)
                do {
                    try session.send(Wire(request)) { (result: Result<OnlineReply, any Error>) in
                        once.go((try? result.get()) ?? .problem(.noHelper))
                        session.cancel(reason: "Done")
                    }
                } catch {
                    once.go(.problem(.noHelper))
                    session.cancel(reason: "Not sent")
                }
            }
        } onCancel: {
            try? session.send(Wire.stop)
            once.go(.problem(.noHelper))
        }
        guard !Task.isCancelled else { throw CancellationError() }
        return reply
    }

    /// The first answer counts. Being stopped and being answered can happen at the same moment.
    private final class Once: Sendable {
        private struct State {
            var waiter: CheckedContinuation<OnlineReply, Never>?
            var reply: OnlineReply?
        }

        private let state = Mutex(State())

        func wait(_ waiter: CheckedContinuation<OnlineReply, Never>) {
            let early = state.withLock { state in
                if state.reply == nil { state.waiter = waiter }
                return state.reply
            }
            if let early { waiter.resume(returning: early) }
        }

        func go(_ reply: OnlineReply) {
            let waiter = state.withLock { state in
                guard state.reply == nil else { return CheckedContinuation<OnlineReply, Never>?.none }
                state.reply = reply
                defer { state.waiter = nil }
                return state.waiter
            }
            waiter?.resume(returning: reply)
        }
    }
}
