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

    public init() {}

    /// Waits for its turn, and gives it on when the work ends in any way. Any limit of time belongs inside, so that waiting
    /// doesn't count. Being cancelled while waiting throws `CancellationError` at once.
    public func turn<Answer>(
        _ place: Place, isolation: isolated (any Actor)? = #isolation, _ work: () async throws -> Answer
    ) async throws -> Answer {
        try await enter(place)
        defer { leave() }
        return try await work()
    }

    private func enter(_ place: Place, isolation: isolated (any Actor)? = #isolation) async throws {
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
