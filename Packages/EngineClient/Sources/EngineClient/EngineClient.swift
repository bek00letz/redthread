import EngineTransport
import Foundation

/// Asks the engine to read the book.
///
/// The engine runs in a process of its own, so the worst it can do is fail to
/// answer. This type turns every way of not answering into one plain error,
/// promptly, and makes sure an answer about old text is never mistaken for one
/// about new text.
public actor EngineClient {
    public struct Limits: Sendable {
        /// The longest the engine may take over a whole book.
        public var analysis: Duration
        /// The longest a small request may take, including starting the service.
        public var small: Duration

        public init(analysis: Duration = .seconds(180), small: Duration = .seconds(20)) {
            self.analysis = analysis
            self.small = small
        }
    }

    /// One story world in one project. Only its newest text matters.
    private struct Scope: Hashable {
        var projectID: String
        var scopeID: String
    }

    /// What a request is for, so that an older one never displaces a newer one.
    private struct Subject {
        var scope: Scope
        var revision: Int64
    }

    private struct Running {
        var requestID: String
        var outcome: Outcome<Data>
    }

    private let connection: any EngineConnection
    private let limits: Limits
    private var newest: [Scope: Int64] = [:]
    private var running: [Scope: Running] = [:]

    public init(connection: any EngineConnection, limits: Limits = Limits()) {
        self.connection = connection
        self.limits = limits
    }

    public func info() async throws -> EngineInfo {
        try await perform("info", payload: Nothing?.none, limit: limits.small, subject: nil)
    }

    public func status() async throws -> ServiceStatus {
        try await connection.status()
    }

    /// Reads one story world.
    ///
    /// Sending a newer revision of the same world stops the older request,
    /// which then throws ``EngineError/superseded``. To use the answer after
    /// the author has typed some more, pass it through
    /// ``Analysis/current(in:)`` with the text as it is now.
    public func analyze(_ snapshot: Snapshot, decisions: Decisions = Decisions()) async throws -> Analysis {
        let scope = Scope(projectID: snapshot.projectID, scopeID: snapshot.scopeID)
        if let known = newest[scope], snapshot.revision < known { throw EngineError.superseded }
        newest[scope] = snapshot.revision

        let payload = AnalyzeRequest(snapshot: snapshot, decisions: decisions)
        let analysis: Analysis = try await perform(
            "analyze", payload: payload, limit: limits.analysis,
            subject: Subject(scope: scope, revision: snapshot.revision))

        guard newest[scope] == snapshot.revision else { throw EngineError.superseded }
        guard analysis.projectID == snapshot.projectID, analysis.scopeID == snapshot.scopeID,
            analysis.revision == snapshot.revision
        else { throw EngineError.unreadableResponse }
        // The engine is not taken at its word, even about the text it was sent.
        return analysis.current(in: snapshot)
    }

    /// Sends any operation. For tests that need one the client has no method for.
    @_spi(Testing)
    public func perform<Payload: Encodable & Sendable, Result: Decodable & Sendable>(
        _ operation: String, payload: Payload, limit: Duration
    ) async throws -> Result {
        try await perform(operation, payload: Optional(payload), limit: limit, subject: nil)
    }

    private struct Nothing: Codable, Sendable {}

    private func perform<Payload: Encodable, Result: Decodable>(
        _ operation: String, payload: Payload?, limit: Duration, subject: Subject?
    ) async throws -> Result {
        let deadline = ContinuousClock.now + limit
        do {
            return try await attempt(operation, payload: payload, deadline: deadline, subject: subject)
        } catch EngineConnectionError.interrupted {
            // Requests change nothing, so asking again is safe. Once: text that
            // crashes the engine would crash it every time.
        }
        do {
            return try await attempt(operation, payload: payload, deadline: deadline, subject: subject)
        } catch EngineConnectionError.interrupted {
            throw EngineError.crashed
        }
    }

    private func attempt<Payload: Encodable, Result: Decodable>(
        _ operation: String, payload: Payload?, deadline: ContinuousClock.Instant, subject: Subject?
    ) async throws -> Result {
        try Task.checkCancellation()
        if let subject, newest[subject.scope] != subject.revision { throw EngineError.superseded }
        let id = UUID().uuidString
        let request = try JSONEncoder().encode(RequestEnvelope(id: id, operation: operation, payload: payload))
        let outcome = Outcome<Data>()
        let scope = subject?.scope
        if let scope {
            stop(running[scope], because: .superseded)
            running[scope] = Running(requestID: id, outcome: outcome)
        }
        defer {
            if let scope, running[scope]?.requestID == id { running[scope] = nil }
        }

        let connection = connection
        Task {
            do {
                outcome.finish(.success(try await connection.send(request, id: id)))
            } catch {
                outcome.finish(.failure(error))
            }
        }
        let timer = Task {
            try await Task.sleep(until: deadline, clock: .continuous)
            if outcome.finish(.failure(EngineError.timedOut)) { connection.cancel(id) }
        }
        defer { timer.cancel() }

        let response: Data
        do {
            response = try await withTaskCancellationHandler {
                try await outcome.value()
            } onCancel: {
                if outcome.finish(.failure(CancellationError())) { connection.cancel(id) }
            }
        } catch EngineConnectionError.unavailable {
            throw EngineError.unavailable
        }
        return try Self.read(response, id: id)
    }

    private func stop(_ request: Running?, because reason: EngineError) {
        guard let request else { return }
        if request.outcome.finish(.failure(reason)) { connection.cancel(request.requestID) }
    }

    private static func read<Result: Decodable>(_ data: Data, id: String) throws -> Result {
        guard let response = try? JSONDecoder().decode(ResponseEnvelope<Result>.self, from: data),
            response.protocol == engineProtocolVersion, response.id == id
        else { throw EngineError.unreadableResponse }
        if let error = response.error {
            switch error.code {
            case "notSupportedYet": throw EngineError.notSupportedYet
            default: throw EngineError.refused(code: error.code)
            }
        }
        guard let result = response.result else { throw EngineError.unreadableResponse }
        return result
    }
}
