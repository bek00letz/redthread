import EngineTransport
import Foundation
import Synchronization

@testable import EngineClient

/// An engine that does as it is told: one step for each request it gets.
final class ScriptedConnection: EngineConnection {
    enum Step: Sendable {
        case answer(@Sendable (Request) -> Data)
        case fail(EngineConnectionError)
        /// Answers only when cancelled, as the real engine does.
        case waitForCancel
        /// Never answers.
        case ignore
    }

    struct Request: Sendable, Decodable {
        var `protocol`: Int
        var id: String
        var operation: String
        var payload: Payload?

        struct Payload: Decodable {
            var snapshot: Snapshot
            var decisions: Decisions
        }
    }

    private struct State {
        var steps: [Step]
        var requests: [Request] = []
        var cancelled: [String] = []
        var waiting: [String: Outcome<Data>] = [:]
    }

    private let state: Mutex<State>

    init(_ steps: Step...) {
        state = Mutex(State(steps: steps))
    }

    var requests: [Request] { state.withLock { $0.requests } }
    var cancelled: [String] { state.withLock { $0.cancelled } }

    func send(_ request: Data, id: String) async throws -> Data {
        let decoded = try JSONDecoder().decode(Request.self, from: request)
        let outcome = Outcome<Data>()
        let step = state.withLock { state -> Step in
            state.requests.append(decoded)
            state.waiting[id] = outcome
            return state.steps.isEmpty ? .ignore : state.steps.removeFirst()
        }
        switch step {
        case .answer(let make): return make(decoded)
        case .fail(let error): throw error
        case .waitForCancel: return try await outcome.value()
        case .ignore:
            try await Task.sleep(for: .seconds(600))
            throw EngineConnectionError.unavailable
        }
    }

    func cancel(_ id: String) {
        let outcome = state.withLock { state in
            state.cancelled.append(id)
            return state.waiting[id]
        }
        outcome?.finish(.success(Self.error("cancelled", id: id)))
    }

    func status() async throws -> ServiceStatus {
        ServiceStatus(processID: 1, footprintBytes: 0, peakFootprintBytes: 0)
    }

    /// Returns once the engine has been asked `count` things.
    func hasReceived(_ count: Int) async throws {
        while requests.count < count { try await Task.sleep(for: .milliseconds(2)) }
    }

    /// Returns once `count` cancellations have arrived.
    func hasCancelled(_ count: Int) async throws {
        while cancelled.count < count { try await Task.sleep(for: .milliseconds(2)) }
    }

    static func error(_ code: String, id: String) -> Data {
        Data(#"{"protocol":1,"id":"\#(id)","error":{"code":"\#(code)","message":""}}"#.utf8)
    }

    static func info(for request: Request) -> Data {
        Data(
            #"{"protocol":1,"id":"\#(request.id)","result":{"engine":"scripted","engineRevision":"r","protocol":1,"operations":[],"languages":["en"]}}"#
                .utf8)
    }

    /// Answers with one person, mentioned wherever `spans` says.
    static func analysis(revision: Int64? = nil, mentions spans: [Span] = []) -> Step {
        .answer { request in
            guard let snapshot = request.payload?.snapshot else { return Data() }
            let person = Analysis.Entity(
                id: "e", kind: "person", name: "Ruth", aliases: [], titles: [], status: "accepted", confidence: 1,
                mentions: spans)
            let analysis = Analysis(
                projectID: snapshot.projectID, scopeID: snapshot.scopeID, revision: revision ?? snapshot.revision,
                people: spans.isEmpty ? [] : [person], places: [], others: [], unresolved: [], facts: [], dialogue: [], events: [],
                eventsTruncated: false, warnings: [], skipped: [])
            guard let result = try? JSONEncoder().encode(analysis) else { return Data() }
            return Data(#"{"protocol":1,"id":"\#(request.id)","result":"#.utf8) + result + Data("}".utf8)
        }
    }
}

func snapshot(revision: Int64 = 1, scope: String = "scope", _ texts: String...) -> Snapshot {
    let blocks = texts.enumerated().map { Snapshot.Block(id: "b\($0.offset)", kind: "paragraph", text: $0.element) }
    return Snapshot(
        projectID: "project", scopeID: scope, revision: revision, language: "en",
        sections: [.init(id: "section", role: .story, blocks: blocks)])
}

func span(_ block: String, _ start: Int, _ quote: String) -> Span {
    Span(sectionID: "section", blockID: block, start16: start, length16: quote.utf16.count, quote: quote)
}
