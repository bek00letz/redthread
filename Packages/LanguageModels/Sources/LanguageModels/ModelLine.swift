import Synchronization

/// A model, and the line before it. Whoever asks the same model shares this value, or two would ask at once.
public struct SharedModel: Sendable {
    public let model: any LanguageModel
    public let line: ModelLine

    /// - Parameter line: of the same model, if it is already asked for something else.
    public init(_ model: any LanguageModel, line: ModelLine = ModelLine()) { (self.model, self.line) = (model, line) }
}

/// One at a time. What the author asks for themselves comes before any reading in the background, and otherwise whoever
/// came first is first.
public final class ModelLine: Sendable {
    public enum Place: Sendable { case author, reading }

    private struct Waiter {
        var id: UInt64
        var place: Place
        var go: CheckedContinuation<Void, any Error>
    }

    private struct State {
        var isTaken = false
        var waiting: [Waiter] = []
        var count: UInt64 = 0
    }

    private let state = Mutex(State())
    private let patience: Duration

    /// - Parameter patience: how long a question that nobody waits for any more keeps its place, if the model doesn't stop when it
    ///   is told to. After that it counts as lost, or nobody could ask anything again.
    public init(patience: Duration = .seconds(10)) { self.patience = patience }

    /// Waits for its turn, and gives it on when the work has really ended. Whoever asked hears at once when the time is up or they
    /// are cancelled, but the model may still be busy with it, and the next one would be a second at the same time.
    /// - Parameter limit: how long the work may take. Waiting for the turn doesn't count. Then it throws `ModelProblem.tooSlow`.
    public func turn<Answer: Sendable>(
        _ place: Place, within limit: Duration? = nil, _ work: @escaping @Sendable () async throws -> Answer
    ) async throws -> Answer {
        try await enter(place)
        let leave = Leaving { [self] in self.leave() }
        do {
            return try await withDeadline(limit, work, ended: leave.now)
        } catch {
            // Without effect if the work has ended.
            leave.after(patience)
            throw error
        }
    }

    /// Gives the turn on once, whoever is first to say so.
    private final class Leaving: Sendable {
        private let hasLeft = Atomic(false)
        private let leave: @Sendable () -> Void
        init(_ leave: @escaping @Sendable () -> Void) { self.leave = leave }

        func now() { if !hasLeft.exchange(true, ordering: .acquiringAndReleasing) { leave() } }

        func after(_ patience: Duration) {
            if hasLeft.load(ordering: .acquiring) { return }
            Task {
                try? await Task.sleep(for: patience)
                now()
            }
        }
    }

    private func enter(_ place: Place) async throws {
        let id = state.withLock { state in
            state.count += 1
            return state.count
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (go: CheckedContinuation<Void, any Error>) in
                let result: Result<Void, any Error>? = state.withLock { state in
                    // Cancelled before it stood in line, when there was nobody to call yet.
                    if Task.isCancelled { return .failure(CancellationError()) }
                    guard state.isTaken else {
                        state.isTaken = true
                        return .success(())
                    }
                    state.waiting.append(Waiter(id: id, place: place, go: go))
                    return nil
                }
                if let result { go.resume(with: result) }
            }
        } onCancel: {
            let waiter = state.withLock { state in
                state.waiting.firstIndex { $0.id == id }.map { state.waiting.remove(at: $0) }
            }
            waiter?.go.resume(throwing: CancellationError())
        }
    }

    private func leave() {
        let next = state.withLock { state -> Waiter? in
            guard let index = state.waiting.firstIndex(where: { $0.place == .author }) ?? state.waiting.indices.first else {
                state.isTaken = false
                return nil
            }
            return state.waiting.remove(at: index)
        }
        next?.go.resume()
    }

    /// How many wait. For tests.
    public var waiting: Int { state.withLock { $0.waiting.count } }
}
