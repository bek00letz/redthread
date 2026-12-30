import Foundation
import Testing

@testable import EngineClient

@Suite(.timeLimit(.minutes(1)))
struct EngineClientTests {
    @Test func answersCarryTheRequestsID() async throws {
        let connection = ScriptedConnection(.answer(ScriptedConnection.info))
        let info = try await EngineClient(connection: connection).info()
        #expect(info.engine == "scripted")
        #expect(connection.requests.map(\.operation) == ["info"])
        #expect(connection.requests.first?.protocol == engineProtocolVersion)
    }

    @Test func aCrashIsRetriedOnce() async throws {
        let connection = ScriptedConnection(.fail(.interrupted), .answer(ScriptedConnection.info))
        _ = try await EngineClient(connection: connection).info()
        #expect(connection.requests.count == 2)
        #expect(Set(connection.requests.map(\.id)).count == 2)
    }

    @Test func aSecondCrashIsReported() async throws {
        let connection = ScriptedConnection(
            .fail(.interrupted), .fail(.interrupted), .answer(ScriptedConnection.info))
        let client = EngineClient(connection: connection)
        await #expect(throws: EngineError.crashed) { try await client.info() }
        #expect(connection.requests.count == 2)
        // The client is not left broken.
        _ = try await client.info()
    }

    @Test func aServiceThatCannotStartIsNotRetried() async throws {
        let connection = ScriptedConnection(.fail(.unavailable))
        await #expect(throws: EngineError.unavailable) { try await EngineClient(connection: connection).info() }
        #expect(connection.requests.count == 1)
    }

    @Test func aSlowAnswerTimesOutAndIsCancelled() async throws {
        let connection = ScriptedConnection(.ignore)
        let client = EngineClient(connection: connection, limits: .init(small: .milliseconds(50)))
        await #expect(throws: EngineError.timedOut) { try await client.info() }
        try await connection.hasCancelled(1)
        #expect(connection.cancelled == connection.requests.map(\.id))
    }

    @Test func theRetrySharesTheTimeLimit() async throws {
        let connection = ScriptedConnection(.fail(.interrupted), .ignore)
        let client = EngineClient(connection: connection, limits: .init(small: .milliseconds(100)))
        await #expect(throws: EngineError.timedOut) { try await client.info() }
    }

    @Test func cancellingTheTaskCancelsTheRequest() async throws {
        let connection = ScriptedConnection(.waitForCancel)
        let client = EngineClient(connection: connection)
        let task = Task { try await client.analyze(snapshot("Ruth.")) }
        try await connection.hasReceived(1)
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        try await connection.hasCancelled(1)
        #expect(connection.cancelled == connection.requests.map(\.id))
    }

    @Test func newerTextReplacesTheOlderRequest() async throws {
        let connection = ScriptedConnection(.waitForCancel, ScriptedConnection.analysis())
        let client = EngineClient(connection: connection)
        let older = Task { try await client.analyze(snapshot(revision: 1, "Ruth.")) }
        try await connection.hasReceived(1)
        let newer = try await client.analyze(snapshot(revision: 2, "Ruth waited."))
        #expect(newer.revision == 2)
        await #expect(throws: EngineError.superseded) { try await older.value }
        #expect(connection.cancelled == [connection.requests[0].id])
    }

    @Test func olderTextIsNotSentAfterNewer() async throws {
        let connection = ScriptedConnection(ScriptedConnection.analysis())
        let client = EngineClient(connection: connection)
        _ = try await client.analyze(snapshot(revision: 2, "Ruth."))
        await #expect(throws: EngineError.superseded) { try await client.analyze(snapshot(revision: 1, "Ruth.")) }
        #expect(connection.requests.count == 1)
    }

    @Test func separateWorldsDoNotReplaceEachOther() async throws {
        let connection = ScriptedConnection(.waitForCancel, ScriptedConnection.analysis())
        let client = EngineClient(connection: connection)
        let first = Task { try await client.analyze(snapshot(revision: 1, scope: "one", "Ruth.")) }
        try await connection.hasReceived(1)
        _ = try await client.analyze(snapshot(revision: 2, scope: "two", "Ruth."))
        #expect(connection.cancelled.isEmpty)
        first.cancel()
        _ = await first.result
    }

    @Test func anAnswerAboutAnotherRevisionIsRefused() async throws {
        let connection = ScriptedConnection(ScriptedConnection.analysis(revision: 1))
        let client = EngineClient(connection: connection)
        await #expect(throws: EngineError.unreadableResponse) {
            try await client.analyze(snapshot(revision: 2, "Ruth."))
        }
    }

    @Test func placesThatDoNotMatchTheTextAreDropped() async throws {
        let connection = ScriptedConnection(
            ScriptedConnection.analysis(mentions: [span("b0", 0, "Ruth"), span("b0", 1, "Ruth"), span("b9", 0, "Ruth")]))
        let analysis = try await EngineClient(connection: connection).analyze(snapshot("Ruth waited."))
        #expect(analysis.people.first?.mentions == [span("b0", 0, "Ruth")])
    }

    @Test(arguments: [
        ("notSupportedYet", EngineError.notSupportedYet),
        ("invalidPayload", EngineError.refused(code: "invalidPayload")),
    ])
    func errorsKeepTheirMeaning(code: String, expected: EngineError) async throws {
        let connection = ScriptedConnection(.answer { ScriptedConnection.error(code, id: $0.id) })
        await #expect(throws: expected) { try await EngineClient(connection: connection).info() }
    }

    @Test(arguments: ["", "{}", "null", #"{"protocol":2,"id":"x"}"#, #"{"protocol":1,"id":"someone else's"}"#])
    func nonsenseIsRefused(response: String) async throws {
        let connection = ScriptedConnection(.answer { _ in Data(response.utf8) })
        await #expect(throws: EngineError.unreadableResponse) {
            try await EngineClient(connection: connection).info()
        }
    }
}
