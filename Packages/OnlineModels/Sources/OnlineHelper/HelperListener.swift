import Foundation
import OnlineModels
import Synchronization
import XPC

/// The helper's end of the line to the app. It understands `OnlineRequest` and nothing else.
public enum HelperListener {
    /// Answers whoever calls, and stops asking a service when the caller hangs up.
    public static func answer(_ call: XPCListener.IncomingSessionRequest, with helper: Helper) -> XPCListener.IncomingSessionRequest.Decision {
        let work = Work()
        return call.accept(
            incomingMessageHandler: { (message: XPCReceivedMessage) -> (any Encodable)? in
                let wire = try? message.decode(as: Wire.self)
                if wire?.isStop == true {
                    work.stop()
                    return nil
                }
                guard let request = wire?.request else { return OnlineReply.problem(.failed) }
                let caller = Caller(message: message)
                return message.handoffReply(to: .global(qos: .utility)) {
                    work.add(Task { caller.message.reply(await helper.reply(to: request)) })
                }
            },
            cancellationHandler: { _ in work.stop() }
        )
    }

    /// Handed over once, and answered once from there. XPC allows that and doesn't say so to the compiler.
    private struct Caller: @unchecked Sendable { let message: XPCReceivedMessage }

    /// What was begun for one caller.
    private final class Work: Sendable {
        private let state = Mutex((tasks: [Task<Void, Never>](), isOver: false))

        func add(_ task: Task<Void, Never>) {
            let isOver = state.withLock { state in
                state.tasks.append(task)
                return state.isOver
            }
            if isOver { task.cancel() }
        }

        func stop() {
            state.withLock { state in
                state.isOver = true
                return state.tasks
            }.forEach { $0.cancel() }
        }
    }
}
