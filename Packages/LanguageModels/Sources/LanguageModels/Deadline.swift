import Synchronization

/// Waits for the work, but not longer than the limit, even if the work never looks at being cancelled.
/// - Parameters:
///   - limit: nil to wait as long as it takes. Being cancelled ends the waiting at once in any case.
///   - ended: called once the work has really ended, which may be long after nobody waits for it any more, and before anybody
///     hears of its answer.
public func withDeadline<Value: Sendable>(
    _ limit: Duration?, _ work: @escaping @Sendable () async throws -> Value, ended: @escaping @Sendable () -> Void = {}
) async throws -> Value {
    let race = Race<Value>()
    let worker = Task {
        let result: Result<Value, any Error>
        do {
            // Stopped before it began, so it never does.
            try Task.checkCancellation()
            result = .success(try await work())
        } catch { result = .failure(error) }
        ended()
        race.finish(result)
    }
    let clock = limit.map { limit in
        Task {
            try await Task.sleep(for: limit)
            race.finish(.failure(ModelProblem.tooSlow))
        }
    }
    defer {
        worker.cancel()
        clock?.cancel()
    }
    return try await withTaskCancellationHandler {
        try await race.value()
    } onCancel: {
        race.finish(.failure(CancellationError()))
    }
}

/// A result that several parties race to set. The first one wins.
private final class Race<Value: Sendable>: Sendable {
    private enum State {
        case waiting(CheckedContinuation<Value, any Error>?)
        case finished(Result<Value, any Error>)
    }

    private let state = Mutex<State>(.waiting(nil))

    func finish(_ result: Result<Value, any Error>) {
        let waiter = state.withLock { state -> CheckedContinuation<Value, any Error>? in
            guard case .waiting(let waiter) = state else { return nil }
            state = .finished(result)
            return waiter
        }
        waiter?.resume(with: result)
    }

    /// Call once.
    func value() async throws -> Value {
        try await withCheckedThrowingContinuation { continuation in
            let result = state.withLock { state -> Result<Value, any Error>? in
                if case .finished(let result) = state { return result }
                state = .waiting(continuation)
                return nil
            }
            if let result { continuation.resume(with: result) }
        }
    }
}
